package main

import (
	"fmt"
	"math"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type preset struct {
	key, name, c0, c6, gpu, ddr, llcc, tripC, tripS, zones string
}

func loadPreset(key string) preset {
	b, err := os.ReadFile(filepath.Join(PMDir, "presets.txt"))
	if err != nil {
		return preset{}
	}
	for _, ln := range strings.Split(string(b), "\n") {
		if ln == "" || strings.HasPrefix(ln, "#") {
			continue
		}
		f := strings.Split(ln, "\t")
		if len(f) >= 10 && f[0] == key {
			return preset{f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9]}
		}
	}
	return preset{}
}

func snapClosest(freqsRaw, wantStr string) string {
	want, ok := parseInt(wantStr)
	if !ok {
		return wantStr
	}
	best := wantStr
	bestD := int64(math.MaxInt64)
	for _, fs := range strings.Fields(freqsRaw) {
		if !isDigits(fs) {
			continue
		}
		fv, _ := parseInt(fs)
		d := fv - want
		if d < 0 {
			d = -d
		}
		if d < bestD {
			bestD = d
			best = fs
		}
	}
	return best
}

func snapCPU(pol, want string) string {
	cache := filepath.Join(PMDir, ".ladder-"+pol)
	hw, _ := readTrim(CFG + "/" + pol + "/cpuinfo_max_freq")
	ladder := readTrimSpace(cache)
	if ladder == "" || !strings.Contains(" "+ladder+" ", " "+hw+" ") {
		ladder, _ = readTrim(CFG + "/" + pol + "/scaling_available_frequencies")
		if hw != "" && strings.Contains(" "+ladder+" ", " "+hw+" ") {
			_ = os.WriteFile(cache, []byte(ladder+"\n"), 0o644)
		}
	}
	return snapClosest(ladder, want)
}

func snapBus(dom, want string) string {
	freqs, _ := readTrim(BUS + "/" + dom + "/available_frequencies")
	return snapClosest(freqs, want)
}

func saveProfileFiles(p preset, c0, c6, ddr, llcc string) error {
	pending := filepath.Join(PMDir, ".config_pending")
	if err := os.WriteFile(pending, nil, 0o600); err != nil {
		return err
	}
	if err := writeAtomic(PMTarget, c0+" "+c6); err != nil {
		return err
	}
	if err := writeAtomic(PMTrip, p.tripC+" "+p.tripS); err != nil {
		return err
	}
	if err := writeAtomic(PMGPU, p.gpu); err != nil {
		return err
	}
	if err := writeAtomic(PMBus, ddr+" "+llcc); err != nil {
		return err
	}
	if err := writeAtomic(PMZones, p.zones); err != nil {
		return err
	}
	if err := writeAtomic(PMProfile, p.name); err != nil {
		return err
	}
	_ = os.Remove(pending)
	return nil
}

func isCPUVote(p string) bool {
	switch filepath.Dir(p) {
	case "/sys/module/migt/parameters":
		return filepath.Base(p) == "migt_freq" || filepath.Base(p) == "migt_ceiling_freq"
	case "/sys/kernel/msm_performance/parameters", "/sys/module/msm_performance/parameters":
		return filepath.Base(p) == "cpu_min_freq" || filepath.Base(p) == "cpu_max_freq"
	}
	return false
}

func unlimitedVote(v string) bool {
	return v == "2147483647" || v == "4294967295"
}

// The getter ends the list with a space which the setter rejects. Validate all
// eight pairs before writing. Never reassert a transient floor or replace a
// newer HAL vote. Use the same idle thresholds as pmRemember.
func cpuVoteTarget(node, saved, live string) (string, bool) {
	parse := func(s string) ([]string, bool) {
		fields := strings.Fields(s)
		if len(fields) != 8 || strings.ContainsAny(s, "\r\n") {
			return nil, false
		}
		for i, pair := range fields {
			cpu, v, ok := strings.Cut(pair, ":")
			if !ok || cpu != strconv.Itoa(i) || !isDigits(v) || len(v) > 10 {
				return nil, false
			}
			n, err := strconv.ParseUint(v, 10, 32)
			if err != nil || strconv.FormatUint(n, 10) != v || (node == "cpu_min_freq" && n > 10000000) {
				return nil, false
			}
		}
		return fields, true
	}
	want, ok := parse(saved)
	now, valid := parse(live)
	if !ok || !valid {
		return "", false
	}
	for i, pair := range want {
		switch node {
		case "cpu_min_freq":
			n, _ := strconv.Atoi(pair[2:])
			if now[i][2:] != "0" || (i < 6 && n > 1152000) || (i >= 6 && n > 1401600) {
				want[i] = now[i]
			}
		case "cpu_max_freq":
			if !unlimitedVote(now[i][2:]) || unlimitedVote(pair[2:]) {
				want[i] = now[i]
			}
		case "migt_freq", "migt_ceiling_freq":
			// The module writes zero to both MIGT knobs, not UINT_MAX.
			if now[i][2:] != "0" {
				want[i] = now[i]
			}
		default:
			return "", false
		}
	}
	return strings.Join(want, " "), true
}

func snapMatches(vote bool, live, want string) bool {
	if vote {
		live = strings.Join(strings.Fields(live), " ")
	}
	return live == want
}

func restoreOneSnap(p string) bool {
	saved := PMSaved + p
	if !fileExists(saved) {
		return true
	}
	val, ok := readTrim(saved)
	if !ok {
		return false
	}
	if strings.HasSuffix(p, "/max_freq") {
		minP := strings.TrimSuffix(p, "max_freq") + "min_freq"
		if fileExists(minP) {
			if lminS, ok1 := readTrim(minP); ok1 {
				if lmin, ok2 := parseInt(lminS); ok2 {
					if v, ok3 := parseInt(val); ok3 && lmin > v {
						_ = pmWriteNode(minP, val)
					}
				}
			}
		}
	}
	mf := PMSaved + "/modes" + p
	valueOK := true
	vote := isCPUVote(p)
	cur, readable := readTrim(p)
	if vote {
		target, valid := cpuVoteTarget(filepath.Base(p), val, cur)
		if !valid {
			pmLogE("snap_restore_invalid: " + p)
			return false
		}
		if target != strings.TrimSpace(val) {
			pmLogN("cpu_vote_adjusted: " + p + " target=" + target)
		}
		val = target
	}
	if !readable || !snapMatches(vote, cur, val) {
		if p == "/proc/sys/walt/sched_upmigrate" || p == "/proc/sys/walt/sched_group_upmigrate" {
			dnPath := strings.Replace(p, "upmigrate", "downmigrate", 1)
			uFields := strings.Fields(val)
			dFields := strings.Fields(readTrimSpace(dnPath))
			if len(uFields) > 0 && len(dFields) > 0 {
				u1, okU := parseInt(uFields[0])
				d1, okD := parseInt(dFields[0])
				if okU && okD && d1 > u1 {
					tmp := strconv.FormatInt(u1, 10)
					if len(dFields) >= 2 {
						tmp = fmt.Sprintf("%d %d", u1, u1)
					}
					_ = pmWriteNode(dnPath, tmp)
				}
			}
		}
		if !strings.HasPrefix(p, "/proc/sys/") && fileNonEmpty(mf) {
			_ = os.Chmod(p, 0o644)
		}
		if !pmWriteNode(p, val) {
			pmLogE(fmt.Sprintf("snap_restore_fail: %s want=%s", p, val))
			valueOK = false
		} else if cur2, ok2 := readTrim(p); !ok2 || !snapMatches(vote, cur2, val) {
			if strings.HasPrefix(p, "/proc/sys/walt/sched_") && strings.Contains(p, "migrate") {
				pmLogW(fmt.Sprintf("snap_restore_dynamic: %s want=%s got=%s", p, val, cur2))
			} else if strings.HasSuffix(p, "/scaling_min_freq") || strings.HasSuffix(p, "/scaling_max_freq") {
				// SM8750P freq_qos / input_boost / mi_thermald reload may briefly hold or delay the readback.
				resolved := false
				for i := 1; i <= 12; i++ {
					time.Sleep(25 * time.Millisecond)
					if c, okC := readTrim(p); okC && c == val {
						pmLogN(fmt.Sprintf("snap_restore_settled: %s want=%s retry=%d", p, val, i))
						resolved = true
						break
					}
					_ = pmWriteNode(p, val)
					if c, okC := readTrim(p); okC && c == val {
						pmLogN(fmt.Sprintf("snap_restore_retry_ok: %s want=%s retry=%d", p, val, i))
						resolved = true
						break
					}
				}
				if !resolved {
					cur2, _ = readTrim(p)
					// A transient touch boost may raise scaling_min_freq up to hw max while not on performance governor.
					hw, _ := parseInt(readTrimSpace(filepath.Dir(p) + "/cpuinfo_max_freq"))
					gov := readTrimSpace(filepath.Dir(p) + "/scaling_governor")
					wantMin, _ := parseInt(val)
					gotMin, _ := parseInt(cur2)
					if strings.HasSuffix(p, "/scaling_min_freq") && gov != "performance" && wantMin > 0 && gotMin >= wantMin && gotMin <= hw {
						pmLogW(fmt.Sprintf("snap_restore_boosted: %s want=%s got=%s (touch boost)", p, val, cur2))
					} else {
						pmLogE(fmt.Sprintf("snap_restore_fail: %s want=%s got=%s", p, val, cur2))
						valueOK = false
					}
				}
			} else {
				pmLogE(fmt.Sprintf("snap_restore_fail: %s want=%s got=%s", p, val, cur2))
				valueOK = false
			}
		}
	}
	if fileExists(mf) {
		om := readTrimSpace(mf)
		mv, err := strconv.ParseUint(om, 8, 32)
		if err != nil || om == "" {
			pmLogE("snap_mode_fail: " + p)
			return false
		}
		if curM, ok := statModeOctal(p); !ok || curM != om {
			if os.Chmod(p, os.FileMode(mv)) != nil {
				pmLogE("snap_mode_fail: " + p)
				return false
			}
			if curM2, ok2 := statModeOctal(p); !ok2 || curM2 != om {
				pmLogE("snap_mode_fail: " + p)
				return false
			}
		}
	}
	if !valueOK && strings.HasSuffix(p, "/core_ctl/min_cpus") {
		enPath := filepath.Join(filepath.Dir(p), "enable")
		if curEn, okEn := readTrim(enPath); okEn && curEn == "0" {
			_ = pmWriteNode(enPath, "1")
			if pmWriteNode(p, val) {
				if c3, ok3 := readTrim(p); ok3 && c3 == val {
					pmLogN(fmt.Sprintf("snap_restore_core_ctl_ok: %s want=%s", p, val))
					valueOK = true
				}
			}
			_ = pmWriteNode(enPath, curEn)
		}
	}
	if !valueOK {
		return false
	}
	for _, file := range []string{mf, saved} {
		if err := os.Remove(file); err != nil && !os.IsNotExist(err) {
			pmLogE(fmt.Sprintf("snap_cleanup_fail: %s err=%v", file, err))
			return false
		}
	}
	return true
}

func odSealMode(p string) {
	if !fileExists(p) {
		return
	}
	sf := PMSaved + "/od_modes" + p
	if !fileNonEmpty(sf) {
		if m, ok := statModeOctal(p); ok && isDigits(m) {
			if os.MkdirAll(filepath.Dir(sf), 0o700) == nil {
				_ = writeAtomic(sf, m)
			}
		}
	}
	_ = os.Chmod(p, 0o444)
}

func odSealThermal() {
	for _, sp := range []string{
		TM + "/cpu_limits",
		GPU + "/thermal_pwrlevel",
		TM + "/sconfig",
		TM + "/temp_state",
		TM + "/market_download_limit",
	} {
		odSealMode(sp)
	}
}

func odUnsealAll() bool {
	root := PMSaved + "/od_modes"
	if !dirExists(root) {
		return true
	}
	okAll := true
	var walk func(string)
	walk = func(d string) {
		ents, err := os.ReadDir(d)
		if err != nil {
			return
		}
		for _, e := range ents {
			fp := filepath.Join(d, e.Name())
			if e.IsDir() {
				walk(fp)
				continue
			}
			rel := strings.TrimPrefix(fp, root)
			om := readTrimSpace(fp)
			mv, err := strconv.ParseUint(om, 8, 32)
			if err != nil || !fileExists(rel) {
				pmLogE("od_unseal_fail: " + rel)
				okAll = false
				continue
			}
			if os.Chmod(rel, os.FileMode(mv)) != nil {
				pmLogE("od_unseal_fail: " + rel)
				okAll = false
				continue
			}
			if curM, ok := statModeOctal(rel); !ok || curM != om {
				pmLogE("od_unseal_fail: " + rel)
				okAll = false
				continue
			}
			_ = os.Remove(fp)
		}
	}
	walk(root)
	if okAll {
		_ = os.RemoveAll(root)
	}
	return okAll
}

func odReleaseExtras() bool {
	ok := odUnsealAll()
	for _, key := range []string{"force_no_nap", "force_clk_on", "force_bus_on", "force_rail_on"} {
		node := GPU + "/" + key
		snap := PMSaved + node
		if !fileExists(snap) {
			continue
		}
		oldVal, ok1 := readTrim(snap)
		live, ok2 := readTrim(node)
		if !ok1 || !ok2 {
			ok = false
			continue
		}
		if live != oldVal {
			if os.WriteFile(node, []byte(oldVal+"\n"), 0o644) != nil {
				ok = false
				continue
			}
		}
		_ = os.Remove(snap)
	}
	return ok
}

func applyTempSpoof(zc *zoneCache, p preset, nolimit bool) bool {
	want := readTrimSpace(PMSpoof)
	tier := "off"
	switch want {
	case "on", "max":
		tier = "max"
	case "normal":
		tier = "normal"
	case "lock":
		tier = "lock"
	}
	var targets []string
	switch tier {
	case "max":
		if p.zones != "module" {
			pmLogW("spoof: rejected tier=max under kernel thermal policy")
			return false
		}
		targets = append(targets, zc.spoofable...)
		if nolimit {
			targets = append(targets, zc.odSpoofable...)
		}
	case "normal":
		if p.zones != "module" {
			pmLogW("spoof: rejected tier=normal under kernel thermal policy")
			return false
		}
		targets = append(targets, zc.spoofCore...)
	}
	if (tier == "max" || tier == "normal") && len(targets) == 0 {
		pmLogE("spoof: zone set empty tier=" + tier)
		return false
	}
	if (tier == "max" || tier == "normal") && !nolimit {
		smp := sampleThermals(zc, p.zones)
		if !smp.valid {
			pmLogE("spoof: cannot enable tier=" + tier + " sensors invalid")
			return false
		}
	}

	// Fast idempotent paths: avoid resetting thermalservice and rewriting 22-32 zones unchanged.
	emDir := PMSaved + "/emulated"
	emEnts, _ := os.ReadDir(emDir)
	emCount := 0
	for _, e := range emEnts {
		if !e.IsDir() {
			emCount++
		}
	}
	hasOv := fileExists(PMSaved + "/override")
	if tier == "off" && emCount == 0 && !hasOv {
		_ = os.Remove(filepath.Join(PMDir, ".override"))
		pmLogN("spoof: tier=off")
		return true
	}
	if tier == "lock" && emCount == 0 && hasOv {
		pmLogN("spoof: tier=lock (kept)")
		return true
	}
	if (tier == "normal" || tier == "max") && hasOv && emCount == len(targets) {
		matched := true
		for _, sz := range targets {
			oldT, ok1 := readTrim(filepath.Join(emDir, sz))
			liveT, ok2 := readTrim("/sys/class/thermal/thermal_zone" + sz + "/type")
			if !ok1 || !ok2 || oldT != liveT {
				matched = false
				break
			}
		}
		if matched {
			pmLogN("spoof: tier=" + tier + " (kept)")
			return true
		}
	}

	if !clearSpoofSync() {
		pmLogE("spoof: failed to clear previous spoof state")
		return false
	}
	if tier == "off" {
		pmLogN("spoof: tier=off")
		return true
	}
	if len(targets) > 0 {
		if err := os.MkdirAll(emDir, 0o700); err != nil {
			return false
		}
		for _, sz := range targets {
			zone := "/sys/class/thermal/thermal_zone" + sz
			typ, ok := readTrim(zone + "/type")
			if !ok {
				continue
			}
			allowed := zoneSpoofable(sz, typ) || (nolimit && zoneIsOdExtra(sz, typ) && typ != "ddr" && !strings.HasPrefix(typ, "ddr-") && typ != "socd")
			if !allowed {
				pmLogE("spoof: refused zone=" + sz)
				_ = clearSpoofSync()
				return false
			}
			if os.WriteFile(filepath.Join(emDir, sz), []byte(typ+"\n"), 0o600) != nil ||
				os.WriteFile(zone+"/emul_temp", []byte("25000\n"), 0o644) != nil {
				pmLogE(fmt.Sprintf("spoof: write emul_temp failed zone=%s type=%s", sz, typ))
				_ = clearSpoofSync()
				return false
			}
		}
	}
	if _, err := runCmd(3*time.Second, "cmd", "thermalservice", "override-status", "0"); err != nil {
		pmLogE("spoof: thermalservice override-status failed tier=" + tier)
		_ = clearSpoofSync()
		return false
	}
	_ = os.MkdirAll(PMSaved, 0o700)
	_ = os.WriteFile(PMSaved+"/override", nil, 0o600)
	pmLogN("spoof: tier=" + tier)
	return true
}

func clearSpoofSync() bool {
	ok := true
	emDir := PMSaved + "/emulated"
	if ents, err := os.ReadDir(emDir); err == nil {
		for _, e := range ents {
			if e.IsDir() {
				continue
			}
			sz := e.Name()
			fp := filepath.Join(emDir, sz)
			zone := "/sys/class/thermal/thermal_zone" + sz
			oldT, ok1 := readTrim(fp)
			newT, ok2 := readTrim(zone + "/type")
			if !ok1 || !ok2 || oldT != newT || os.WriteFile(zone+"/emul_temp", []byte("0\n"), 0o644) != nil {
				pmLogE("spoof_clear_fail: zone=" + sz)
				ok = false
				continue
			}
			_ = os.Remove(fp)
		}
	}
	if fileExists(PMSaved + "/override") {
		if _, err := runCmd(3*time.Second, "cmd", "thermalservice", "reset"); err == nil {
			_ = os.Remove(PMSaved + "/override")
		} else {
			pmLogE("spoof_clear_fail: thermalservice reset failed")
			ok = false
		}
	}
	_ = os.Remove(filepath.Join(PMDir, ".override"))
	return ok
}

func waltBoostOn() {
	if !fileExists("/proc/sys/walt/sched_boost") || fileExists(PMSaved+"/walt_sched_boost_voted") {
		return
	}
	_ = os.MkdirAll(PMSaved, 0o700)
	if os.WriteFile("/proc/sys/walt/sched_boost", []byte("1\n"), 0o644) == nil {
		_ = os.WriteFile(PMSaved+"/walt_sched_boost_voted", nil, 0o600)
	}
}

func waltBoostOff() bool {
	flag := PMSaved + "/walt_sched_boost_voted"
	if !fileExists(flag) {
		return true
	}
	if !fileExists("/proc/sys/walt/sched_boost") || os.WriteFile("/proc/sys/walt/sched_boost", []byte("-1\n"), 0o644) == nil {
		_ = os.Remove(flag)
		return true
	}
	return false
}

func waltMigratePair(upNode, dnNode, upVal, dnVal string) {
	uf := strings.Fields(upVal)
	curDnRaw, _ := readTrim(dnNode)
	df := strings.Fields(curDnRaw)
	if len(uf) > 0 && len(df) > 0 {
		u1, ok1 := parseInt(uf[0])
		cd, ok2 := parseInt(df[0])
		if ok1 && ok2 && u1 <= cd {
			pmWrOpt(dnNode, dnVal)
			pmWrOpt(upNode, upVal)
			return
		}
	}
	pmWrOpt(upNode, upVal)
	pmWrOpt(dnNode, dnVal)
}

func tuneWaltPolicies(key string) {
	hi := "50"
	downUs := "25000"
	switch key {
	case "overdrive":
		hi = "40"
		downUs = "40000"
	case "extreme":
		hi = "50"
		downUs = "25000"
	case "performance":
		hi = "60"
		downUs = "20000"
	}
	for _, pol := range []string{"policy0", "policy6"} {
		pw := CFG + "/" + pol + "/walt"
		for i := 0; i < 10 && !dirExists(pw); i++ {
			time.Sleep(25 * time.Millisecond)
		}
		if !dirExists(pw) {
			continue
		}
		pmWrOpt(pw+"/adaptive_high_freq", "0")
		pmWrOpt(pw+"/adaptive_low_freq", "0")
		pmWrOpt(pw+"/up_rate_limit_us", "0")
		pmWrOpt(pw+"/down_rate_limit_us", downUs)
		pmWrOpt(pw+"/hispeed_load", hi)
		pmWrOpt(pw+"/pl", "1")
	}
}

func clearCPUIDLE() {
	for _, pat := range []string{
		PMSaved + "/sys/devices/system/cpu/cpu*/cpuidle/state*/disable",
		PMSaved + "/sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled",
	} {
		matches, _ := filepath.Glob(pat)
		for _, sf := range matches {
			node := strings.TrimPrefix(sf, PMSaved)
			if ov, ok := readTrim(sf); ok {
				if os.WriteFile(node, []byte(ov+"\n"), 0o644) == nil {
					_ = os.Remove(sf)
				}
			}
		}
	}
}

func downgradeTier(from, to string) bool {
	ok := true
	if from == "overdrive" {
		if !odReleaseExtras() {
			ok = false
		}
		// Re-enable overdrive-only peripheral thermal zones (ddr/camera/video/socd/nsp).
		zc := buildZoneCache()
		for _, z := range zc.odExtra {
			node := "/sys/class/thermal/thermal_zone" + z + "/mode"
			if !restoreOneSnap(node) {
				ok = false
			}
			em := filepath.Join(PMSaved, "emulated", z)
			if fileExists(em) {
				if os.WriteFile("/sys/class/thermal/thermal_zone"+z+"/emul_temp", []byte("0\n"), 0o644) == nil {
					_ = os.Remove(em)
				} else {
					ok = false
				}
			}
		}
		nodes := []string{
			GPU + "/default_pwrlevel", GPU + "/throttling", GPU + "/bus_split", GPU + "/devfreq/min_freq",
			TM + "/dynamic_tj", TM + "/cpu_nolimit_temp",
			"/dev/cpuset/top-app/cpus", "/dev/cpuset/background/cpus", "/dev/cpuset/system-background/cpus",
			"/proc/sys/walt/sched_disable_mvp_thres",
		}
		for _, p := range nodes {
			if !restoreOneSnap(p) {
				ok = false
			}
		}
		for _, pat := range []string{PMSaved + "/sys/class/devfreq/*/min_freq", PMSaved + "/sys/class/devfreq/*/max_freq"} {
			matches, _ := filepath.Glob(pat)
			for _, m := range matches {
				if !restoreOneSnap(strings.TrimPrefix(m, PMSaved)) {
					ok = false
				}
			}
		}
	}
	if to == "performance" {
		if !restoreOneSnap(GPU + "/devfreq/mod_percent") {
			ok = false
		}
		bm, _ := filepath.Glob(PMSaved + "/sys/devices/system/cpu/bus_dcvs/*/*/max_freq")
		for _, m := range bm {
			if !restoreOneSnap(strings.TrimPrefix(m, PMSaved)) {
				ok = false
			}
		}
		nodes := []string{
			"/dev/cpuctl/foreground/cpu.uclamp.min",
			"/proc/sys/walt/walt_low_latency_task_threshold",
			"/proc/sys/walt/sched_pipeline_util_thres",
			"/sys/module/lpm_levels/parameters/lpm_ipi_prediction",
			"/sys/module/lpm_levels/parameters/lpm_prediction",
			"/sys/module/lpm_levels/parameters/bias_hyst",
		}
		for _, p := range nodes {
			if !restoreOneSnap(p) {
				ok = false
			}
		}
	}
	if ok {
		pmLogN(fmt.Sprintf("downgrade_tier: from=%s to=%s", from, to))
	}
	return ok
}

func gpuClearLatch() {
	if !dirExists(GPU) {
		return
	}
	cdev := readTrimSpace(filepath.Join(PMDir, ".gpu_cdev"))
	ct := ""
	if cdev != "" {
		ct, _ = readTrim(cdev + "/type")
	}
	if cdev != "" && ct == "gpu" {
		_ = os.WriteFile(cdev+"/cur_state", []byte("0\n"), 0o644)
	} else {
		matches, _ := filepath.Glob("/sys/class/thermal/cooling_device*")
		for _, c := range matches {
			t, _ := readTrim(c + "/type")
			if t == "gpu" {
				_ = os.WriteFile(filepath.Join(PMDir, ".gpu_cdev"), []byte(c+"\n"), 0o644)
				_ = os.WriteFile(c+"/cur_state", []byte("0\n"), 0o644)
				break
			}
		}
	}
	tpPath := GPU + "/thermal_pwrlevel"
	if fileExists(tpPath) {
		sealed := fileExists(PMSaved + "/od_modes" + tpPath)
		if sealed {
			_ = os.Chmod(tpPath, 0o644)
		}
		_ = os.WriteFile(tpPath, []byte("0\n"), 0o644)
		if sealed {
			_ = os.Chmod(tpPath, 0o444)
		}
	}
}

func tierRank(k string) int {
	switch k {
	case "powersave":
		return 1
	case "balanced":
		return 2
	case "performance":
		return 3
	case "extreme":
		return 4
	case "overdrive":
		return 5
	default:
		return 0
	}
}

func gpuAllowed(lvl int64) bool {
	tpS, ok := readTrim(GPU + "/thermal_pwrlevel")
	if !ok || !inRange(tpS, 0, 13) {
		return false
	}
	tp, _ := parseInt(tpS)
	maxAllowed := int64(13)
	if minS, ok2 := readTrim(GPU + "/min_pwrlevel"); ok2 && inRange(minS, 0, 13) {
		if mv, ok3 := parseInt(minS); ok3 {
			maxAllowed = mv
		}
	}
	return lvl >= tp && lvl <= maxAllowed
}

func scheduleDeferredGPU(gen string, lvl int64, lvlS, minpS string) {
	go func() {
		deadline := time.Now().Add(1500 * time.Millisecond)
		for time.Now().Before(deadline) {
			if currentSwitchGen() != gen {
				return
			}
			if gpuAllowed(lvl) {
				// Serialize against HTTP daemon goroutines BEFORE acquiring PID-based pmLock().
				daemonOpMu.Lock()
				if currentSwitchGen() == gen && pmLockWait(500*time.Millisecond) {
					if currentSwitchGen() == gen && fileExists(PMSaved+"/gpu_deferred") && gpuAllowed(lvl) {
						pmPolicyBatchBegin()
						if pmRemember(GPU+"/min_pwrlevel") && pmRemember(GPU+"/max_pwrlevel") {
							curMin, _ := parseInt(readTrimSpace(GPU + "/min_pwrlevel"))
							if curMin < lvl {
								pmWr(GPU+"/min_pwrlevel", minpS)
								pmWr(GPU+"/max_pwrlevel", lvlS)
							} else {
								pmWr(GPU+"/max_pwrlevel", lvlS)
								pmWr(GPU+"/min_pwrlevel", minpS)
							}
							_ = os.Remove(PMSaved + "/gpu_deferred")
							pmLogWithComp("daemon", "N", "gpu_deferred: applied lvl="+lvlS)
						}
						pmPolicyBatchEnd()
					}
					pmUnlock()
				}
				daemonOpMu.Unlock()
				return
			}
			time.Sleep(30 * time.Millisecond)
		}
	}()
}

func cpuLimitsWr(a, b string) {
	clPath := TM + "/cpu_limits"
	if !fileExists(clPath) {
		return
	}
	origMode, ok := statModeOctal(clPath)
	relock := false
	if ok && !isOwnerWritable(clPath) {
		if os.Chmod(clPath, 0o664) != nil {
			recordSkip("unlock", clPath, 1)
			if pmClNote != origMode {
				pmLogD(fmt.Sprintf("cpu_limits: unlock failed mode=%s; checking cpufreq caps", origMode))
				pmClNote = origMode
			}
			return
		}
		relock = true
	}
	errs := 0
	for i := 0; i < 8; i++ {
		v := a
		if i >= 6 {
			v = b
		}
		if os.WriteFile(clPath, []byte(fmt.Sprintf("cpu%d %s\n", i, v)), 0o644) != nil {
			errs++
		}
	}
	if relock {
		if mv, err := strconv.ParseUint(origMode, 8, 32); err == nil {
			_ = os.Chmod(clPath, os.FileMode(mv))
		}
	}
	if errs > 0 {
		recordSkip("write", clPath, errs)
		pmLogD(fmt.Sprintf("cpu_limits: skipped=%d/8 mode=%s", errs, origMode))
	}
}

func quietVendorSched() {
	pairs := [][2]string{
		{"/sys/module/metis/parameters/cluaff_control", "0"},
		{"/sys/module/metis/parameters/mi_fboost_enable", "0"},
		{"/sys/module/metis/parameters/mi_freq_enable", "0"},
		{"/sys/module/metis/parameters/mi_link_enable", "0"},
		{"/sys/module/metis/parameters/mi_switch_enable", "0"},
		{"/sys/module/metis/parameters/mi_viptask", "0"},
		{"/sys/module/metis/parameters/mpc_fboost_enable", "0"},
		{"/sys/module/metis/parameters/vip_link_enable", "0"},
		{"/sys/module/migt/parameters/glk_disable", "1"},
		{"/sys/module/migt/parameters/mi_freq_enable", "0"},
		{"/sys/module/migt/parameters/glk_freq_limit_start", "0"},
		{"/sys/module/migt/parameters/glk_freq_limit_walt", "0"},
		{"/sys/module/migt/parameters/glk_maxfreq", "0 0 0"},
		{"/sys/module/migt/parameters/migt_ceiling_freq", "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"},
		{"/sys/module/migt/parameters/migt_freq", "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"},
		{"/sys/module/migt/parameters/glk_fbreak_enable", "0"},
		{"/sys/module/migt/parameters/thermal_break_enable", "0"},
		{"/sys/module/migt/parameters/is_break_enable", "0"},
		{"/sys/module/migt/parameters/force_cluster_sched_enable", "0"},
		{"/sys/module/migt/parameters/force_stask_to_big", "0"},
		{"/sys/module/migt/parameters/render_prefer_cluster", "-1"},
		{"/sys/module/migt/parameters/vip_prefer_cluster", "-1"},
		{"/sys/module/migt/parameters/force_reset_runtime", "0"},
		{"/sys/module/mi_game/parameters/mi_freq_enable", "0"},
		{"/sys/module/migt/parameters/flw_enable", "0"},
		{"/sys/module/migt/parameters/flw_freq_enable", "0"},
		{"/sys/module/migt/parameters/frame_boost_enable", "0"},
		{"/sys/module/migt/parameters/flt_cal_freq_enable", "0"},
		{"/sys/module/mist/parameters/mist_memlat_vote_enable", "0"},
	}
	for _, kv := range pairs {
		pmPinOpt(kv[0], kv[1])
	}
	pmWrOpt("/sys/module/perfmgr/parameters/load_scaling_y", "1")
	pmPinOpt("/proc/sys/glk/glk_disable", "1")
	pmPinOpt("/proc/sys/glk/freq_break_enable", "0")
	pmPinOpt("/proc/sys/glk/game_maxfreq_limit", "0 0 0")
	pmPinOpt("/proc/sys/migt/enable_pkg_monitor", "0")
	pmPinOpt("/proc/sys/migt/boost_pid", "0")
	pmWrOpt("/sys/class/thermal/power_save/powersave_mode", "0")
}

func pinCPU(p preset, c0, c6 string, nolimit bool) (string, bool) {
	if !pmRemember(CFG+"/policy0/scaling_max_freq") || !pmRemember(CFG+"/policy6/scaling_max_freq") {
		return "", false
	}
	fullLock := p.key == "overdrive" && coolerLockOn()
	gov := "performance"
	if !fullLock {
		curGov, _ := readTrim(CFG + "/policy0/scaling_governor")
		gov = curGov
		if gov == "performance" || gov == "" {
			avail, _ := readTrim(CFG + "/policy0/scaling_available_governors")
			if strings.Contains(avail, "walt") {
				gov = "walt"
			} else if strings.Contains(avail, "schedutil") {
				gov = "schedutil"
			}
		}
	}
	switch readTrimSpace(PMGov) {
	case "performance", "walt", "schedutil", "powersave":
		gov = readTrimSpace(PMGov)
	}
	pmWr(CFG+"/policy0/scaling_governor", gov)
	pmWr(CFG+"/policy6/scaling_governor", gov)

	if p.zones == "module" {
		for i := 0; i < 8; i++ {
			pmWrOpt(fmt.Sprintf("/sys/devices/system/cpu/cpu%d/online", i), "1")
		}
		for _, md := range []string{"/sys/kernel/msm_performance/parameters", "/sys/module/msm_performance/parameters"} {
			if dirExists(md) {
				pmWrOpt(md+"/cpu_max_freq", "0:4294967295 1:4294967295 2:4294967295 3:4294967295 4:4294967295 5:4294967295 6:4294967295 7:4294967295")
				pmWrOpt(md+"/cpu_min_freq", "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0")
			}
		}
		cdevs, _ := filepath.Glob("/sys/class/thermal/cooling_device*")
		for _, pc := range cdevs {
			if t, ok := readTrim(pc + "/type"); ok && strings.HasPrefix(t, "pause-cpu") {
				_ = os.WriteFile(pc+"/cur_state", []byte("0\n"), 0o644)
			}
		}
		cpuLimitsWr(c0, c6)
		if fileExists(TM + "/sconfig") {
			pmWrOpt(TM+"/sconfig", "-1")
		}
		if fileExists(TM + "/temp_state") {
			pmWrOpt(TM+"/temp_state", "0")
		}
		if fileExists(TM + "/market_download_limit") {
			pmWrOpt(TM+"/market_download_limit", "0")
		}
		if p.key == "overdrive" || nolimit {
			if fileExists(TM + "/dynamic_tj") {
				pmWrOpt(TM+"/dynamic_tj", "1105105")
			}
			if fileExists(TM + "/cpu_nolimit_temp") {
				pmWrOpt(TM+"/cpu_nolimit_temp", "55000")
			}
		}
	}

	aI, _ := parseInt(c0)
	bI, _ := parseInt(c6)
	if cm0S, ok := readTrim(CFG + "/policy0/scaling_min_freq"); ok {
		if cm0, ok2 := parseInt(cm0S); ok2 && cm0 > aI {
			targetMin := cleanBootMinFreq("policy0")
			if tmv, ok3 := parseInt(targetMin); ok3 && tmv > aI {
				targetMin = c0
			}
			pmWrOpt(CFG+"/policy0/scaling_min_freq", targetMin)
		}
	}
	if cm6S, ok := readTrim(CFG + "/policy6/scaling_min_freq"); ok {
		if cm6, ok2 := parseInt(cm6S); ok2 && cm6 > bI {
			targetMin := cleanBootMinFreq("policy6")
			if tmv, ok3 := parseInt(targetMin); ok3 && tmv > bI {
				targetMin = c6
			}
			pmWrOpt(CFG+"/policy6/scaling_min_freq", targetMin)
		}
	}
	exactCap := p.zones == "module"
	if !pmWriteCapExact(CFG+"/policy0/scaling_max_freq", c0, exactCap) || !pmWriteCapExact(CFG+"/policy6/scaling_max_freq", c6, exactCap) {
		return gov, false
	}
	p0S, ok0 := readTrim(CFG + "/policy0/scaling_max_freq")
	p6S, ok6 := readTrim(CFG + "/policy6/scaling_max_freq")
	if !ok0 || !ok6 || !inRange(p0S, 1, 10000000) || !inRange(p6S, 1, 10000000) {
		return gov, false
	}
	p0I, _ := parseInt(p0S)
	p6I, _ := parseInt(p6S)
	if exactCap {
		if p0I != aI || p6I != bI {
			pmLogE(fmt.Sprintf("apply_cpu: mismatch c0=%d/%d c6=%d/%d", p0I, aI, p6I, bI))
			return gov, false
		}
	} else if p0I > aI || p6I > bI {
		pmLogE(fmt.Sprintf("apply_cpu: ceiling_exceeded c0=%d/%d c6=%d/%d", p0I, aI, p6I, bI))
		return gov, false
	}

	m0, m6 := "", ""
	switch p.key {
	case "overdrive":
		if fullLock {
			m0, m6 = c0, c6
		} else {
			m0, m6 = "1152000", "1401600"
		}
	case "extreme":
		m0, m6 = "1152000", "1401600"
	case "performance":
		m0, m6 = "748800", "1017600"
	}
	if m0 != "" {
		if mv, _ := parseInt(m0); mv > aI {
			m0 = c0
		}
		pmWrOpt(CFG+"/policy0/scaling_min_freq", m0)
	} else if ov, ok := readTrim(PMSaved + CFG + "/policy0/scaling_min_freq"); ok && inRange(ov, 1, p0I) {
		pmWrOpt(CFG+"/policy0/scaling_min_freq", ov)
	}
	if m6 != "" {
		if mv, _ := parseInt(m6); mv > bI {
			m6 = c6
		}
		pmWrOpt(CFG+"/policy6/scaling_min_freq", m6)
	} else if ov, ok := readTrim(PMSaved + CFG + "/policy6/scaling_min_freq"); ok && inRange(ov, 1, p6I) {
		pmWrOpt(CFG+"/policy6/scaling_min_freq", ov)
	}
	if m0 == "" {
		m0 = "auto"
	}
	if m6 == "" {
		m6 = "auto"
	}
	pmLogN(fmt.Sprintf("apply_cpu: c0=%s c6=%s min=%s/%s", p0S, p6S, m0, m6))
	return gov, true
}

func pinGPU(p preset, nolimit bool, gen string) {
	if !dirExists(GPU) {
		return
	}
	fullLock := p.key == "overdrive" && coolerLockOn()
	lvl, _ := parseInt(p.gpu)
	minp := int64(12)
	if fullLock {
		minp = 0
	}
	if minp < lvl {
		minp = lvl
	}
	lvlS := strconv.FormatInt(lvl, 10)
	minpS := strconv.FormatInt(minp, 10)
	if p.zones == "module" {
		gpuClearLatch()
	} else if !gpuAllowed(lvl) {
		_ = os.MkdirAll(PMSaved, 0o700)
		_ = os.WriteFile(PMSaved+"/gpu_deferred", nil, 0o600)
		pmLogN("gpu_deferred: launcher boost active, retry async lvl=" + lvlS)
		scheduleDeferredGPU(gen, lvl, lvlS, minpS)
		return
	}
	if pmRemember(GPU+"/min_pwrlevel") && pmRemember(GPU+"/max_pwrlevel") {
		curMin, _ := parseInt(readTrimSpace(GPU + "/min_pwrlevel"))
		if curMin < lvl {
			pmWr(GPU+"/min_pwrlevel", minpS)
			pmWr(GPU+"/max_pwrlevel", lvlS)
		} else {
			pmWr(GPU+"/max_pwrlevel", lvlS)
			pmWr(GPU+"/min_pwrlevel", minpS)
		}
		_ = os.Remove(PMSaved + "/gpu_deferred")
	}
	if p.zones == "module" {
		if fullLock {
			pmWr(GPU+"/idle_timer", "10000000")
			pmWr(GPU+"/ifpc", "0")
		} else {
			pmWr(GPU+"/idle_timer", "500")
			pmWr(GPU+"/ifpc", "1")
		}
		pmWr(GPU+"/wake_nice", "-20")
		pmWr(GPU+"/wake_timeout", "300")
		if p.key == "overdrive" || p.key == "extreme" || nolimit {
			pmWrOpt(GPU+"/devfreq/mod_percent", "100")
		}
		if p.key == "overdrive" || nolimit {
			pmPinOpt(GPU+"/throttling", "0")
			if fullLock {
				pmWrOpt(GPU+"/default_pwrlevel", "0")
				pmPinOpt(GPU+"/bus_split", "0")
				if gtop, ok := readTrim(GPU + "/max_gpuclk"); ok && isDigits(gtop) {
					pmWrOpt(GPU+"/devfreq/min_freq", gtop)
				}
			} else {
				_ = restoreOneSnap(GPU + "/default_pwrlevel")
				_ = restoreOneSnap(GPU + "/devfreq/min_freq")
			}
		}
	}
	cm, _ := readTrim(GPU + "/clock_mhz")
	tp, _ := readTrim(GPU + "/thermal_pwrlevel")
	gm, _ := readTrim(GPU + "/max_gpuclk")
	pmLogN(fmt.Sprintf("apply_gpu: cur_mhz=%s tp=%s max_lvl=%s min_lvl=%s max_hz=%s lock=%d", cm, tp, lvlS, minpS, gm, boolInt(fullLock)))
}

// A bus has independent memlat/bwmon voters. The min vote alone does
// not impose a cap. Raise ceilings before floors and lower them afterwards.
func setBusCaps(domain, cap string, raising bool) {
	target, valid := parseInt(cap)
	if !valid || target <= 0 {
		return
	}
	for _, pattern := range []string{"*memlat*", "*bwmon*"} {
		nodes, _ := filepath.Glob(filepath.Join(BUS, domain, pattern, "max_freq"))
		for _, node := range nodes {
			current, ok := parseInt(readTrimSpace(node))
			if !ok || current == target || (current < target) != raising {
				continue
			}
			if pmWr(node, cap) && readTrimSpace(node) != cap {
				pmFails++
				pmLogW("bus_cap: mismatch " + node + " target=" + cap)
			}
		}
	}
}

func pinBus(p preset, ddr, llcc string, nolimit bool) {
	setBusCaps("DDR", ddr, true)
	setBusCaps("LLCC", llcc, true)
	fullLock := p.key == "overdrive" && coolerLockOn()
	// Avoid pinning idle DDR/LLCC to high clocks in kernel mode or non-cooler-lock module modes.
	floorDDR, floorLLCC := "547000", "350000"
	switch p.key {
	case "overdrive":
		if fullLock {
			floorDDR, floorLLCC = ddr, llcc
		} else {
			floorDDR, floorLLCC = "2092000", "806000"
		}
	case "extreme":
		floorDDR, floorLLCC = "1708000", "600000"
	case "performance":
		floorDDR, floorLLCC = "1555000", "600000"
	}
	ddrI, _ := parseInt(floorDDR)
	llccI, _ := parseInt(floorLLCC)
	for _, v := range []string{"prime", "prime-latfloor", "gold", "gold-compute"} {
		pmWr(BUS+"/DDR/soc:qcom,memlat:ddr:"+v+"/min_freq", floorDDR)
		d := BUS + "/LLCC/soc:qcom,memlat:llcc:" + v + "/min_freq"
		if fileExists(d) {
			pmWr(d, floorLLCC)
		}
	}
	applyVoter := func(minPath, target string, targetI int64) {
		if !fileExists(minPath) {
			return
		}
		maxPath := strings.TrimSuffix(minPath, "min_freq") + "max_freq"
		bmax, _ := parseInt(readTrimSpace(maxPath))
		if bmax > 0 && bmax < targetI {
			pmWrOpt(maxPath, target)
			bmax, _ = parseInt(readTrimSpace(maxPath))
		}
		if bmax > 0 && bmax < targetI {
			pmWrOpt(minPath, strconv.FormatInt(bmax, 10))
		} else {
			pmWrOpt(minPath, target)
		}
	}
	for _, b := range []string{"240b3400.qcom,bwmon-llcc-gold", "240b7400.qcom,bwmon-llcc-prime"} {
		applyVoter(BUS+"/LLCC/"+b+"/min_freq", floorLLCC, llccI)
	}
	for _, pat := range []string{BUS + "/DDR/*bwmon*/min_freq", BUS + "/DDR/*memlat*/min_freq"} {
		ms, _ := filepath.Glob(pat)
		for _, m := range ms {
			applyVoter(m, floorDDR, ddrI)
		}
	}
	for _, pat := range []string{BUS + "/LLCC/*bwmon*/min_freq", BUS + "/LLCC/*memlat*/min_freq"} {
		ms, _ := filepath.Glob(pat)
		for _, m := range ms {
			applyVoter(m, floorLLCC, llccI)
		}
	}
	pmWrOpt(BUS+"/DDR/boost_freq", floorDDR)
	pmWrOpt(BUS+"/LLCC/boost_freq", floorLLCC)

	// DDRQOS & L3 (if present)
	for _, dom := range []string{"L3", "DDRQOS"} {
		af := BUS + "/" + dom + "/available_frequencies"
		if !fileNonEmpty(af) {
			continue
		}
		raw, _ := readTrim(af)
		var top, prev int64
		for _, fs := range strings.Fields(raw) {
			if !isDigits(fs) {
				continue
			}
			v, _ := parseInt(fs)
			if v > top {
				prev = top
				top = v
			} else if v < top && v > prev {
				prev = v
			}
		}
		want := int64(0)
		if p.key == "overdrive" || p.key == "extreme" {
			want = top
		} else if p.key == "performance" {
			want = prev
			if want == 0 {
				want = top
			}
		}
		if want > 0 {
			ws := strconv.FormatInt(want, 10)
			ms, _ := filepath.Glob(BUS + "/" + dom + "/*/min_freq")
			for _, m := range ms {
				pmWrOpt(m, ws)
			}
			pmWrOpt(BUS+"/"+dom+"/boost_freq", ws)
		}
	}

	if p.zones == "module" && (p.key == "overdrive" || p.key == "extreme" || nolimit) {
		doms, _ := os.ReadDir(BUS)
		for _, d := range doms {
			bd := filepath.Join(BUS, d.Name())
			hwTop, ok := readTrim(bd + "/hw_max_freq")
			if !ok || !isDigits(hwTop) {
				continue
			}
			subs, _ := os.ReadDir(bd)
			for _, s := range subs {
				mf := filepath.Join(bd, s.Name(), "max_freq")
				if fileExists(mf) {
					pmPinOpt(mf, hwTop)
				}
			}
		}
	}
	if p.key == "overdrive" || nolimit {
		seen := make(map[string]bool)
		var dfDirs []string
		for _, pat := range []string{
			"*cpubw*", "*gpubw*", "*llccbw*", "*ddr*", "*llcc*", "*l3*",
			"*lat", "*latfloor", "*qoslat", "*snoc_cnoc_keepalive",
		} {
			matches, _ := filepath.Glob(filepath.Join("/sys/class/devfreq", pat))
			for _, df := range matches {
				if seen[df] || !dirExists(df) {
					continue
				}
				seen[df] = true
				dfDirs = append(dfDirs, df)
				if fileExists(df + "/max_freq") {
					pmPinOpt(df+"/max_freq", "9999000000")
				}
			}
		}
		if p.key == "overdrive" && fullLock {
			for _, df := range dfDirs {
				if dmax, ok := readTrim(df + "/max_freq"); ok && isDigits(dmax) {
					pmWrOpt(df+"/min_freq", dmax)
				}
			}
		}
	}
	setBusCaps("DDR", ddr, false)
	setBusCaps("LLCC", llcc, false)
	dc, _ := readTrim(BUS + "/DDR/cur_freq")
	lc, _ := readTrim(BUS + "/LLCC/cur_freq")
	l3c, _ := readTrim(BUS + "/L3/cur_freq")
	dqc, _ := readTrim(BUS + "/DDRQOS/cur_freq")
	pmLogN(fmt.Sprintf("apply_bus: ddr=%s/%s llcc=%s/%s l3=%s ddrqos=%s", dc, ddr, lc, llcc, l3c, dqc))
}

func tuneModuleTweaks(p preset, nolimit bool, zc *zoneCache) {
	// Disable compute thermal zones (CPU + GPU = 28 zones)
	for _, z := range zc.compute {
		node := "/sys/class/thermal/thermal_zone" + z + "/mode"
		if m, ok := readTrim(node); ok && m == "enabled" {
			pmWr(node, "disabled")
		}
	}
	// Overdrive absolute mode additionally disables peripheral compute/DDR/NSP zones (only when nolimit=1).
	if nolimit {
		for _, z := range zc.odExtra {
			node := "/sys/class/thermal/thermal_zone" + z + "/mode"
			if m, ok := readTrim(node); ok && m == "enabled" {
				pmWrOpt(node, "disabled")
			}
		}
	}
	pmWr("/sys/module/perfmgr/parameters/perfmgr_enable", "0")
	// core_ctl unlock & disable
	for _, pair := range [][2]string{{"cpu0", "6"}, {"cpu6", "2"}} {
		d := "/sys/devices/system/cpu/" + pair[0] + "/core_ctl"
		if fileExists(d+"/max_cpus") && fileExists(d+"/min_cpus") {
			a, _ := readTrim(d + "/max_cpus")
			b, _ := readTrim(d + "/min_cpus")
			if a != pair[1] || b != pair[1] {
				pmWrOpt(d+"/enable", "1")
				pmWrOpt(d+"/max_cpus", pair[1])
				pmWrOpt(d+"/min_cpus", pair[1])
			}
		}
		en := d + "/enable"
		if cur, ok := readTrim(en); ok && cur != "0" {
			pmWr(en, "0")
		}
	}
	quietVendorSched()

	// tune_mem: keep stock min_free_kbytes (>=32768) and never touch MGLRU or
	// compaction_proactiveness on 6.6 kernels to avoid unreclaimable file-cache OOM storms.
	if curMF, ok := readTrim("/proc/sys/vm/min_free_kbytes"); ok {
		if mfVal, ok2 := parseInt(curMF); ok2 && mfVal < 32768 {
			pmWr("/proc/sys/vm/min_free_kbytes", "32768")
		}
	}
	pmWr("/proc/sys/vm/extfrag_threshold", "500")

	// tune_sched
	if p.key == "overdrive" || nolimit {
		pmWrOpt("/sys/kernel/debug/sched/base_slice_ns", "1000000")
		pmWrOpt("/sys/kernel/debug/sched/migration_cost_ns", "500000")
		pmWr("/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive", "1")
		pmWr("/dev/cpuctl/top-app/cpu.uclamp.min", "100")
		pmWrOpt("/dev/cpuctl/foreground/cpu.uclamp.min", "60")
		pmWr("/dev/cpuctl/background/cpu.uclamp.max", "10")
		pmWr("/proc/sys/kernel/sched_util_clamp_min_rt_default", "1024")
		pmWrOpt("/dev/cpuset/top-app/cpus", "0-7")
		pmWrOpt("/dev/cpuset/background/cpus", "0-1")
		pmWrOpt("/dev/cpuset/system-background/cpus", "0-3")
	} else if p.key == "extreme" {
		pmWrOpt("/sys/kernel/debug/sched/base_slice_ns", "1200000")
		pmWrOpt("/sys/kernel/debug/sched/migration_cost_ns", "350000")
		pmWr("/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive", "1")
		pmWr("/dev/cpuctl/top-app/cpu.uclamp.min", "80")
		pmWrOpt("/dev/cpuctl/foreground/cpu.uclamp.min", "40")
		pmWr("/dev/cpuctl/background/cpu.uclamp.max", "12")
		pmWr("/proc/sys/kernel/sched_util_clamp_min_rt_default", "896")
	} else {
		pmWrOpt("/sys/kernel/debug/sched/base_slice_ns", "1500000")
		pmWrOpt("/sys/kernel/debug/sched/migration_cost_ns", "250000")
		pmWr("/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive", "1")
		pmWr("/dev/cpuctl/top-app/cpu.uclamp.min", "60")
		pmWr("/dev/cpuctl/background/cpu.uclamp.max", "16")
		pmWr("/proc/sys/kernel/sched_util_clamp_min_rt_default", "768")
	}

	// tune_walt_core
	if dirExists("/proc/sys/walt") {
		ib := "/proc/sys/walt/input_boost"
		upm, ok := parseInt(readTrimSpace(PMUpmig))
		if !ok {
			switch p.key {
			case "overdrive":
				upm = 25
			case "extreme":
				upm = 35
			default:
				upm = 45
			}
		}
		dnm := upm - 15
		if dnm < 5 {
			dnm = 5
		}
		if p.key == "overdrive" || nolimit {
			pmWrOpt(ib+"/input_boost_freq", "3532800 3532800 3532800 3532800 3532800 3532800 4320000 4320000")
			pmWrOpt(ib+"/input_boost_ms", "1000")
			pmWrOpt("/proc/sys/walt/sched_ed_boost", "100")
			pmWrOpt("/proc/sys/walt/sched_pipeline_busy_boost_pct", "50")
		} else if p.key == "extreme" {
			pmWrOpt(ib+"/input_boost_freq", "3072000 3072000 3072000 3072000 3072000 3072000 4320000 4320000")
			pmWrOpt(ib+"/input_boost_ms", "600")
			pmWrOpt("/proc/sys/walt/sched_ed_boost", "70")
			pmWrOpt("/proc/sys/walt/sched_pipeline_busy_boost_pct", "40")
		} else {
			pmWrOpt(ib+"/input_boost_freq", "2841600 2841600 2841600 2841600 2841600 2841600 4320000 4320000")
			pmWrOpt(ib+"/input_boost_ms", "400")
			pmWrOpt("/proc/sys/walt/sched_ed_boost", "50")
			pmWrOpt("/proc/sys/walt/sched_pipeline_busy_boost_pct", "30")
		}
		pmWrOpt("/proc/sys/walt/sched_high_perf_cluster_freq_cap", "2147483647")
		waltBoostOn()
		pmWrOpt("/proc/sys/walt/sched_ravg_window_nr_ticks", "2")
		if p.key == "overdrive" || nolimit {
			pmWrOpt("/proc/sys/walt/walt_rtg_cfs_boost_prio", "99")
			pmWrOpt("/proc/sys/walt/walt_low_latency_task_threshold", "1")
			pmWrOpt("/proc/sys/walt/sched_pipeline_util_thres", "1")
			pmWrOpt("/proc/sys/walt/sched_disable_mvp_thres", "1")
			pmWrOpt("/proc/sys/walt/cluster0/smart_freq/ipc_freq_levels", "3532800 3532800 3532800 3532800 3532800")
			pmWrOpt("/proc/sys/walt/cluster1/smart_freq/ipc_freq_levels", "4320000 4320000 4320000 4320000 4320000")
		} else if p.key == "extreme" {
			pmWrOpt("/proc/sys/walt/walt_rtg_cfs_boost_prio", "110")
			pmWrOpt("/proc/sys/walt/walt_low_latency_task_threshold", "128")
			pmWrOpt("/proc/sys/walt/sched_pipeline_util_thres", "100")
			pmWrOpt("/proc/sys/walt/cluster0/smart_freq/ipc_freq_levels", "2918400 3072000 3321600 3532800 3532800")
			pmWrOpt("/proc/sys/walt/cluster1/smart_freq/ipc_freq_levels", "3801600 4089600 4320000 4320000 4320000")
		} else {
			pmWrOpt("/proc/sys/walt/walt_rtg_cfs_boost_prio", "110")
			pmWrOpt("/proc/sys/walt/cluster0/smart_freq/ipc_freq_levels", "2400000 2745600 2918400 3072000 3321600")
			pmWrOpt("/proc/sys/walt/cluster1/smart_freq/ipc_freq_levels", "3513600 3801600 3801600 4089600 4089600")
		}
		pmWrOpt("/proc/sys/walt/sched_asymcap_boost", "1")
		curUp, _ := readTrim("/proc/sys/walt/sched_upmigrate")
		if len(strings.Fields(curUp)) < 2 {
			waltMigratePair("/proc/sys/walt/sched_upmigrate", "/proc/sys/walt/sched_downmigrate", strconv.FormatInt(upm, 10), strconv.FormatInt(dnm, 10))
		} else {
			waltMigratePair("/proc/sys/walt/sched_upmigrate", "/proc/sys/walt/sched_downmigrate", fmt.Sprintf("%d %d", upm, upm+10), fmt.Sprintf("%d %d", dnm, dnm+10))
		}
		waltMigratePair("/proc/sys/walt/sched_group_upmigrate", "/proc/sys/walt/sched_group_downmigrate", strconv.FormatInt(upm, 10), strconv.FormatInt(dnm, 10))
		pmWrOpt("/proc/sys/walt/sched_conservative_pl", "0")
		pmWrOpt("/proc/sys/walt/sched_busy_hyst_ns", "10000000")
		pmWrOpt("/proc/sys/walt/sched_busy_hysteresis_enable_cpus", "255")
		pmWrOpt("/proc/sys/walt/sched_force_lb_enable", "0")
		if p.key == "overdrive" || p.key == "extreme" {
			pmPinOpt("/sys/module/lpm_levels/parameters/lpm_ipi_prediction", "0")
			pmPinOpt("/sys/module/lpm_levels/parameters/lpm_prediction", "0")
			pmPinOpt("/sys/module/lpm_levels/parameters/bias_hyst", "2")
		}
	}

	// tune_cpuidle
	if readTrimSpace(PMCPUIDLE) == "1" {
		sts, _ := filepath.Glob("/sys/devices/system/cpu/cpu*/cpuidle/state[1-9]*/disable")
		for _, st := range sts {
			pmWrOpt(st, "1")
		}
		pmWrOpt("/sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled", "Y")
	} else {
		clearCPUIDLE()
	}

	// tune_io
	pmWr("/sys/class/block/sda/queue/read_ahead_kb", "1024")
	pmWr("/sys/class/block/sda/queue/max_sectors_kb", "1024")
	pmWr("/sys/block/sda/queue/add_random", "0")
	qs, _ := filepath.Glob("/sys/block/sd*/queue")
	for _, q := range qs {
		pmWrOpt(q+"/iostats", "0")
		pmWrOpt(q+"/nomerges", "2")
		pmWrOpt(q+"/nr_requests", "256")
	}
	dms, _ := filepath.Glob("/sys/fs/f2fs/dm-*")
	for _, d := range dms {
		pmWr(d+"/cp_interval", "120")
		pmWr(d+"/ram_thresh", "2")
	}
}

func restoreKernelNodes(keepTargets bool, syncServices bool) bool {
	ok := true
	if !odUnsealAll() {
		ok = false
	}
	if !clearSpoofSync() {
		ok = false
	}
	if dirExists(PMSaved) {
		_ = os.Remove(PMSaved + "/gpu_deferred")
		if !waltBoostOff() {
			ok = false
		}
		// Pre-unlock mode-snapshotted sysfs nodes
		var modeFiles []string
		var walkModes func(string)
		walkModes = func(d string) {
			ents, err := os.ReadDir(d)
			if err != nil {
				return
			}
			for _, e := range ents {
				fp := filepath.Join(d, e.Name())
				if e.IsDir() {
					walkModes(fp)
					continue
				}
				target := strings.TrimPrefix(fp, PMSaved+"/modes")
				if strings.HasPrefix(target, "/sys/") || strings.HasPrefix(target, "/dev/cpuctl/") || strings.HasPrefix(target, "/dev/cpuset/") {
					_ = os.Chmod(target, 0o644)
					modeFiles = append(modeFiles, target)
				}
			}
		}
		if dirExists(PMSaved + "/modes") {
			walkModes(PMSaved + "/modes")
		}

		// Collect all snapshot files
		var all []string
		var walkAll func(string)
		walkAll = func(d string) {
			ents, err := os.ReadDir(d)
			if err != nil {
				return
			}
			for _, e := range ents {
				fp := filepath.Join(d, e.Name())
				if d == PMSaved && (e.Name() == "modes" || e.Name() == "od_modes" || e.Name() == "relock" || e.Name() == "emulated" || e.Name() == "services") {
					continue
				}
				if e.IsDir() {
					walkAll(fp)
					continue
				}
				all = append(all, strings.TrimPrefix(fp, PMSaved))
			}
		}
		walkAll(PMSaved)

		// Pass 0: GPU pair (legal order) unless keepTargets
		if !keepTargets {
			gpuFirst, gpuLast := GPU+"/max_pwrlevel", GPU+"/min_pwrlevel"
			if oldCap, ok1 := parseInt(readTrimSpace(PMSaved + GPU + "/max_pwrlevel")); ok1 {
				if nowFloor, ok2 := parseInt(readTrimSpace(GPU + "/min_pwrlevel")); ok2 && oldCap > nowFloor {
					gpuFirst, gpuLast = GPU+"/min_pwrlevel", GPU+"/max_pwrlevel"
				}
			}
			for _, gp := range []string{gpuFirst, gpuLast} {
				if !restoreOneSnap(gp) {
					ok = false
				}
			}
		}
		// WALT migrate pairs in legal order
		for _, pair := range [][2]string{
			{"/proc/sys/walt/sched_upmigrate", "/proc/sys/walt/sched_downmigrate"},
			{"/proc/sys/walt/sched_group_upmigrate", "/proc/sys/walt/sched_group_downmigrate"},
		} {
			upS, dnS := PMSaved+pair[0], PMSaved+pair[1]
			if fileExists(upS) && fileExists(dnS) {
				uF := strings.Fields(readTrimSpace(upS))
				dF := strings.Fields(readTrimSpace(pair[1]))
				if len(uF) > 0 && len(dF) > 0 {
					u1, ok1 := parseInt(uF[0])
					cd, ok2 := parseInt(dF[0])
					if ok1 && ok2 && u1 <= cd {
						if !restoreOneSnap(pair[1]) || !restoreOneSnap(pair[0]) {
							ok = false
						}
						continue
					}
				}
				if !restoreOneSnap(pair[0]) || !restoreOneSnap(pair[1]) {
					ok = false
				}
			} else {
				if !restoreOneSnap(pair[0]) || !restoreOneSnap(pair[1]) {
					ok = false
				}
			}
		}
		// Raise a clamped ceiling first when the saved boot floor exceeds live max_freq.
		for _, pol := range []string{"policy0", "policy6"} {
			base := CFG + "/" + pol
			if origMin, ok1 := parseInt(readTrimSpace(PMSaved + base + "/scaling_min_freq")); ok1 {
				if liveMax, ok2 := parseInt(readTrimSpace(base + "/scaling_max_freq")); ok2 && origMin > liveMax {
					_ = pmRestoreCap(base + "/scaling_max_freq")
				}
			}
		}
		// Scaling governors before policy*/walt/*
		for _, pol := range []string{"policy0", "policy6"} {
			if !restoreOneSnap(CFG + "/" + pol + "/scaling_governor") {
				ok = false
			}
		}
		// Wait briefly for policy*/walt/* sysfs nodes to re-register when returning to walt.
		for _, pol := range []string{"policy0", "policy6"} {
			if g, okG := readTrim(CFG + "/" + pol + "/scaling_governor"); okG && g == "walt" {
				pw := CFG + "/" + pol + "/walt"
				for i := 0; i < 10 && !dirExists(pw); i++ {
					time.Sleep(25 * time.Millisecond)
				}
			}
		}
		// Restore core_ctl in safe order: max_cpus -> min_cpus -> enable
		var inputBoost, minFreqs, coreCtlMax, coreCtlMin, coreCtlEn, busMax []string
		for _, p := range all {
			switch {
			case p == CFG+"/policy0/scaling_max_freq" || p == CFG+"/policy6/scaling_max_freq":
				continue
			case p == CFG+"/policy0/scaling_governor" || p == CFG+"/policy6/scaling_governor":
				continue
			case p == GPU+"/max_pwrlevel" || p == GPU+"/min_pwrlevel":
				continue
			case strings.HasPrefix(p, "/proc/sys/walt/input_boost/"):
				inputBoost = append(inputBoost, p)
				continue
			case p == CFG+"/policy0/scaling_min_freq" || p == CFG+"/policy6/scaling_min_freq":
				minFreqs = append(minFreqs, p)
				continue
			case strings.HasPrefix(p, "/proc/sys/walt/sched_") && strings.Contains(p, "migrate"):
				continue
			case keepTargets && (strings.HasPrefix(p, BUS+"/DDR/") || strings.HasPrefix(p, BUS+"/LLCC/")) && strings.HasSuffix(p, "/min_freq"):
				continue
			case strings.Contains(p, "/core_ctl/max_cpus"):
				coreCtlMax = append(coreCtlMax, p)
				continue
			case strings.Contains(p, "/core_ctl/min_cpus"):
				coreCtlMin = append(coreCtlMin, p)
				continue
			case strings.Contains(p, "/core_ctl/enable"):
				coreCtlEn = append(coreCtlEn, p)
				continue
			case strings.HasPrefix(p, BUS+"/") && strings.HasSuffix(p, "/max_freq"):
				busMax = append(busMax, p)
				continue
			case p == "/proc/sys/walt/sched_boost":
				// Refcounted vote node: never replay stale numeric snapshots directly.
				continue
			case strings.HasPrefix(p, "/sys/") || strings.HasPrefix(p, "/proc/sys/") ||
				strings.HasPrefix(p, "/dev/cpuctl/") || strings.HasPrefix(p, "/dev/cpuset/"):
				if !restoreOneSnap(p) {
					ok = false
				}
			}
		}
		// Restore input_boost before scaling_min_freq so overdrive touch boost stops pushing min_freq up.
		for _, grp := range [][]string{inputBoost, minFreqs, coreCtlMax, coreCtlMin, coreCtlEn, busMax} {
			for _, cp := range grp {
				if !restoreOneSnap(cp) {
					ok = false
				}
			}
		}
		if !keepTargets {
			if !pmRestoreCap(CFG+"/policy0/scaling_max_freq") || !pmRestoreCap(CFG+"/policy6/scaling_max_freq") {
				ok = false
			}
		}
		_ = modeFiles
	}
	if syncServices {
		if !restoreServices(false) {
			ok = false
		}
		if !restoreJoyoseSync() {
			ok = false
		}
		if !pmRestoreSettings() {
			ok = false
		}
		_ = os.Remove(filepath.Join(PMDir, ".refresh_cache"))
	}
	_ = os.Remove(filepath.Join(PMDir, ".override"))
	_ = os.Remove(PMState)
	_ = os.Remove(PMHeartbeat)
	if PMRunDir != PMDir {
		_ = os.Remove(filepath.Join(PMDir, ".state"))
		_ = os.Remove(filepath.Join(PMDir, ".heartbeat"))
	}
	_ = os.Remove(filepath.Join(PMDir, ".failures"))
	_ = os.Remove(filepath.Join(PMDir, ".skips"))
	_ = os.Remove(filepath.Join(PMDir, ".skip_details"))
	_ = os.Remove(filepath.Join(PMDir, ".boot_probe"))
	return ok
}

func isThermalTripReason(r string) bool {
	switch r {
	case "silicon", "gpu", "ddr", "skin", "sensors":
		return true
	}
	return false
}

func configValidGo() bool {
	tg := strings.Fields(readTrimSpace(PMTarget))
	if len(tg) != 2 || !inRange(tg[0], 1, 10000000) || !inRange(tg[1], 1, 10000000) {
		return false
	}
	tp := strings.Fields(readTrimSpace(PMTrip))
	if len(tp) != 2 || !inRange(tp[0], 85000, 120000) || !inRange(tp[1], 45000, 90000) {
		return false
	}
	if !inRange(readTrimSpace(PMGPU), 0, 12) {
		return false
	}
	z := readTrimSpace(PMZones)
	return z == "kernel" || z == "module"
}

func runDaemonOff() (string, int) {
	setPMComp("ui")
	if !deviceMatches() {
		return "err:unsupported_device", 2
	}
	if !pmLockWait(4 * time.Second) {
		return "err:busy", 2
	}
	defer pmUnlock()
	_ = writeAtomic(filepath.Join(PMDir, ".restore_pending"), "")
	if err := os.WriteFile(PMOff, nil, 0o644); err != nil {
		return "err:write_failed", 1
	}
	_ = os.Remove(filepath.Join(PMDir, ".boot_probe"))
	bumpSwitchGen()
	_ = os.Remove(filepath.Join(PMDir, ".bgsync_state"))
	if !pmGuardStop() {
		return "err:guard", 1
	}
	if _, rc := runFullRestore(true, true); rc != 0 {
		return "err:restore_failed", 1
	}
	// Match tune.sh: repair broken profile config after a verified explicit shutdown.
	if fileExists(filepath.Join(PMDir, ".config_pending")) || !configValidGo() {
		_ = os.Remove(PMSpoof)
		_ = os.Remove(PMGov)
		if bp := loadPreset("balanced"); bp.key != "" {
			c0 := snapCPU("policy0", bp.c0)
			c6 := snapCPU("policy6", bp.c6)
			ddr := snapBus("DDR", bp.ddr)
			llcc := snapBus("LLCC", bp.llcc)
			if err := saveProfileFiles(bp, c0, c6, ddr, llcc); err != nil {
				return "err:config", 1
			}
			_ = os.Remove(PMNolimit)
			_ = os.Remove(PMCoolerLock)
			_ = os.Remove(PMCPUIDLE)
			_ = os.Remove(PMJoyose)
			_ = os.Remove(PMMinTarget)
			_ = os.Remove(PMGPUMinp)
			_ = os.Remove(filepath.Join(PMDir, ".config_pending"))
			pmLogN("repair: invalid profile reset to balanced while off")
		}
	}
	_ = os.Remove(filepath.Join(PMDir, ".applying"))
	pmLogN("off_done: restored")
	return "ok:off", 0
}

func runFullRestore(preserveThermalTrip, alreadyLocked bool) (string, int) {
	setPMComp("restore")
	if !deviceMatches() {
		return "err:unsupported_device", 2
	}
	if !alreadyLocked {
		if !pmLockWait(4 * time.Second) {
			return "err:busy", 2
		}
		defer pmUnlock()
	}
	pmPolicyBatchBegin()
	defer pmPolicyBatchEnd()

	pmFails = 0
	pmLogN(fmt.Sprintf("restore_start: pending=%d saved=%d keep_targets=0",
		boolInt(fileExists(filepath.Join(PMDir, ".restore_pending"))), boolInt(dirExists(PMSaved))))

	dec := filepath.Join(TRoot, "decrypt.txt")
	beforeStat := ""
	if st, err := os.Stat(dec); err == nil {
		beforeStat = fmt.Sprintf("%d:%d", st.ModTime().UnixNano(), st.Size())
	}
	beforePID := firstPidByComm("mi_thermald")

	ok := true
	if !odUnsealAll() {
		ok = false
		pmFails++
	}
	if !clearSpoofSync() {
		ok = false
		pmFails++
	}
	noop, restarted, tok := thermalRevertImmediate()
	if !tok {
		pmLogE("restore_failed: thermal_revert")
		ok = false
		pmFails++
	}
	if !restoreKernelNodes(false, true) {
		ok = false
		pmFails++
	}
	if tok && !noop && restarted {
		if waitThermalReload(beforeStat, beforePID, "revert", 6*time.Second, "") {
			thermalRevertCommit()
		} else {
			ok = false
			pmFails++
		}
	} else if tok && noop {
		thermalRevertCommit()
	}
	if !ok || pmFails > 0 {
		_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0o600)
		pmLogE(fmt.Sprintf("restore_failed: failures=%d", pmFails))
		return "err:restore_failed", 1
	}
	_ = os.Remove(PMSaved + "/.conflicts_static")
	_ = os.Remove(filepath.Join(PMDir, ".restore_pending"))
	_ = os.Remove(filepath.Join(PMDir, ".module_tweaks"))
	if !preserveThermalTrip || !isThermalTripReason(readTrimSpace(filepath.Join(PMDir, ".tripped"))) {
		_ = os.Remove(filepath.Join(PMDir, ".tripped"))
		_ = os.Remove(PMStage)
		_ = os.Remove(filepath.Join(PMDir, ".level"))
	}
	_ = os.Remove(filepath.Join(PMDir, ".bgsync_state"))
	pmLogN("restore_done: snapshots restored")
	return "restore done", 0
}

func boolInt(b bool) int {
	if b {
		return 1
	}
	return 0
}

func shouldPrecheckCooling(curKey, targetKey, targetZones string, offMode bool) bool {
	if targetZones != "module" {
		return false
	}
	if offMode {
		return true
	}
	return tierRank(targetKey) >= tierRank(curKey)
}

func runProfileSwitch(key string, withSnap, waitBG bool) (string, int) {
	setPMComp("profile")
	if !deviceMatches() {
		return "err:unsupported_device", 2
	}
	switch key {
	case "powersave", "balanced", "performance", "extreme", "overdrive":
	default:
		return "err:bad_value", 2
	}
	p := loadPreset(key)
	if p.key == "" {
		return "err:config", 1
	}
	c0 := snapCPU("policy0", p.c0)
	c6 := snapCPU("policy6", p.c6)
	ddr := snapBus("DDR", p.ddr)
	llcc := snapBus("LLCC", p.llcc)

	// Let the previous async worker finish restoring services before changing its generation.
	// An exit to kernel control remains available even when the worker stalls.
	if gen := currentSwitchGen(); gen != "" {
		deadline := time.Now().Add(1100 * time.Millisecond)
		for readTrimSpace(filepath.Join(PMDir, ".bgsync_state")) == "pending:"+gen && time.Now().Before(deadline) {
			time.Sleep(15 * time.Millisecond)
		}
	}
	if !pmLockWait(600 * time.Millisecond) {
		pmLogW("lock_busy: caller=profile")
		return "err:busy", 2
	}
	defer pmUnlock()
	if fileExists(filepath.Join(PMDir, "disable")) || fileExists(filepath.Join(PMDir, "remove")) {
		return "err:disabled", 2
	}
	pmPolicyBatchBegin()
	defer pmPolicyBatchEnd()

	restorePending := fileExists(filepath.Join(PMDir, ".restore_pending"))
	keepSelection := readTrimSpace(PMProfile) == p.name && (key == "overdrive" || readTrimSpace(PMZones) != p.zones)
	if keepSelection && !restorePending && !fileExists(PMOff) && configValidGo() && pmGuardHealthy() && !fileExists(PMStage) && !fileExists(filepath.Join(PMDir, ".tripped")) && !fileExists(filepath.Join(PMDir, ".applying")) && !fileExists(filepath.Join(PMDir, ".ota_detected")) {
		// A repeated tap must preserve thermal opt-outs, zones and the independent cooler lock.
		result := "ok:unchanged"
		if withSnap {
			result += "\n__SNAP__\n" + collectStatus("full")
		}
		return result, 0
	}
	if restorePending && p.zones == "kernel" {
		pmLogW("profile: attempting inline recovery for pending restore")
		prevStat, prevPID := snapshotThermalState()
		if _, restarted, tok := thermalRevertImmediate(); tok && restoreKernelNodes(true, true) && (!restarted || waitThermalReload(prevStat, prevPID, "revert", 6*time.Second, "")) {
			thermalRevertCommit()
			_ = os.Remove(filepath.Join(PMDir, ".restore_pending"))
			_ = os.Remove(filepath.Join(PMDir, ".module_tweaks"))
			_ = os.Remove(filepath.Join(PMDir, ".tripped"))
			_ = os.Remove(PMStage)
			_ = os.Remove(filepath.Join(PMDir, ".level"))
			restorePending = false
			pmLogN("profile: inline recovery succeeded")
		}
	}
	if restorePending {
		return "err:restore_failed", 2
	}
	for _, m := range []string{".applying", ".ota_detected"} {
		if fileExists(filepath.Join(PMDir, m)) {
			return "err:restore_failed", 2
		}
	}
	trippedOrStage := fileExists(PMStage) || fileExists(filepath.Join(PMDir, ".tripped"))
	if trippedOrStage && p.zones != "kernel" {
		return "err:cooling", 2
	}
	curName := readTrimSpace(PMProfile)
	if curName == "" {
		curName = "均衡"
	}
	curK := profileNameToKey(curName)
	curZRaw := readTrimSpace(PMZones)
	curZMod := curZRaw == "module" && romSupported()
	offMode := fileExists(PMOff)

	pmFails = 0
	pmSkips = 0
	skipRows = nil
	pmClNote = ""

	bgAction := ""
	needThermalReload := false
	beforeStat, beforePID := "", ""

	if !offMode {
		if shouldPrecheckCooling(curK, key, p.zones, offMode) {
			zc := buildZoneCache()
			tripSI, _ := parseInt(p.tripS)
			tci, _ := parseInt(p.tripC)
			smp := sampleThermals(zc, p.zones)
			unboundedOD := key == "overdrive" && !fileExists(filepath.Join(PMDir, ".nolimit_optout"))
			if !smp.valid || (!unboundedOD && (smp.tMax >= tci || smp.tSkin >= tripSI || smp.ddrPeak >= 90000)) {
				pmLogE(fmt.Sprintf("apply_abort: precheck temp/sensors tc=%d/%d ts=%d/%d ddr=%d/90000 valid=%d", smp.tMax, tci, smp.tSkin, tripSI, smp.ddrPeak, boolInt(smp.valid)))
				return "err:cooling", 2
			}
		}
	}

	// A crash or interrupted write must be distinguishable from an idle device.
	applying := filepath.Join(PMDir, ".applying")
	if !offMode {
		if err := os.WriteFile(applying, nil, 0600); err != nil {
			return "err:config", 1
		}
		defer func() {
			if fileExists(applying) {
				_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0600)
				_ = os.Remove(applying)
			}
		}()
	}
	gen := bumpSwitchGen()
	pmLogN(fmt.Sprintf("switch: from=%s to=%s target=%s/%s gpu=%s zones=%s gen=%s", curK, key, c0, c6, p.gpu, p.zones, gen))

	hasSavedServices := false
	if ents, err := os.ReadDir(PMSaved + "/services"); err == nil && len(ents) > 0 {
		hasSavedServices = true
	}
	if !offMode {
		if p.zones == "kernel" && (curZMod || fileExists(filepath.Join(PMDir, ".module_tweaks")) || trippedOrStage ||
			fileExists(filepath.Join(PMPersist, "joyose_disabled")) || hasSavedServices ||
			fileNonEmpty(filepath.Join(PMPersist, "secure.user_refresh_rate")) || fileNonEmpty(filepath.Join(PMPersist, "system.peak_refresh_rate"))) {
			// Always allow cooling down / returning to kernel thermal control.
			beforeStat, beforePID = snapshotThermalState()
			noop, restarted, tok := thermalRevertImmediate()
			if !tok {
				_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0o600)
				return "err:restore_failed", 1
			}
			if noop {
				thermalRevertCommit()
			}
			needThermalReload = restarted
			if !restoreKernelNodes(true, false) {
				_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0o600)
				return "err:restore_failed", 1
			}
			_ = os.Remove(filepath.Join(PMDir, ".module_tweaks"))
			_ = os.Remove(filepath.Join(PMDir, ".tripped"))
			_ = os.Remove(PMStage)
			_ = os.Remove(filepath.Join(PMDir, ".level"))
			bgAction = "leave-module"
		} else if p.zones == "module" && ((curK == "overdrive" && key != "overdrive") || (curK == "extreme" && key == "performance")) {
			if !downgradeTier(curK, key) {
				pmLogW(fmt.Sprintf("downgrade_fallback: full restore from=%s to=%s", curK, key))
				if !restoreKernelNodes(false, false) {
					return "err:restore_failed", 1
				}
			}
			if curK == "overdrive" && key != "overdrive" {
				bgAction = "leave-overdrive"
			}
		}
		if p.zones == "module" && key != "overdrive" && bgAction == "" &&
			(fileExists(filepath.Join(PMPersist, "joyose_disabled")) || fileExists(filepath.Join(PMSaved, "services", "poweropt-service"))) {
			bgAction = "leave-overdrive"
		}
	}

	cfgFiles := []string{PMProfile, PMTarget, PMTrip, PMGPU, PMBus, PMZones, PMNolimit, PMCoolerLock, PMCPUIDLE, PMJoyose, PMMinTarget, PMGPUMinp, PMGov}
	cfgBackup := make(map[string][]byte, len(cfgFiles))
	cfgExisted := make(map[string]bool, len(cfgFiles))
	for _, cf := range cfgFiles {
		if b, err := os.ReadFile(cf); err == nil {
			cfgBackup[cf] = b
			cfgExisted[cf] = true
		}
	}
	rollbackCfg := func() {
		for _, cf := range cfgFiles {
			if cfgExisted[cf] {
				_ = writeAtomic(cf, strings.TrimRight(string(cfgBackup[cf]), "\r\n"))
			} else {
				_ = os.Remove(cf)
			}
		}
	}

	if err := saveProfileFiles(p, c0, c6, ddr, llcc); err != nil {
		rollbackCfg()
		return "err:config", 1
	}
	switch key {
	case "overdrive":
		thermalMode := "1"
		if fileExists(filepath.Join(PMDir, ".nolimit_optout")) || (curK == "overdrive" && readTrimSpace(PMNolimit) == "0") {
			thermalMode = "0"
		}
		if err := writeAtomic(PMNolimit, thermalMode); err != nil {
			rollbackCfg()
			return "err:config", 1
		}
		if !fileExists(filepath.Join(PMDir, ".cooler_optout")) {
			if err := writeAtomic(PMCoolerLock, "1"); err != nil {
				rollbackCfg()
				return "err:config", 1
			}
			_ = writeAtomic(PMCPUIDLE, "1")
			_ = writeAtomic(PMMinTarget, c0+" "+c6)
			_ = writeAtomic(PMGPUMinp, "0")
		} else {
			_ = os.Remove(PMCoolerLock)
			_ = os.Remove(PMCPUIDLE)
			_ = writeAtomic(PMMinTarget, "1152000 1401600")
			_ = writeAtomic(PMGPUMinp, "12")
		}
		_ = writeAtomic(PMJoyose, "1")
	case "extreme":
		_ = os.Remove(PMNolimit)
		_ = os.Remove(PMCoolerLock)
		_ = os.Remove(PMCPUIDLE)
		_ = os.Remove(PMJoyose)
		_ = writeAtomic(PMMinTarget, "1152000 1401600")
		_ = writeAtomic(PMGPUMinp, "12")
	case "performance":
		_ = os.Remove(PMNolimit)
		_ = os.Remove(PMCoolerLock)
		_ = os.Remove(PMCPUIDLE)
		_ = os.Remove(PMJoyose)
		_ = writeAtomic(PMMinTarget, "748800 1017600")
		_ = writeAtomic(PMGPUMinp, "12")
	default:
		_ = os.Remove(PMNolimit)
		_ = os.Remove(PMCoolerLock)
		_ = os.Remove(PMCPUIDLE)
		_ = os.Remove(PMJoyose)
		_ = os.Remove(PMMinTarget)
		_ = os.Remove(PMGPUMinp)
	}
	_ = os.Remove(PMGov)

	if offMode {
		return "ok:" + p.name + " (switched_off)", 0
	}

	setPMComp("ui")
	nolimit := readTrimSpace(PMNolimit) == "1" && key == "overdrive"
	pmLogN(fmt.Sprintf("apply_start: preset=%s zones=%s nolimit=%d", key, p.zones, boolInt(nolimit)))

	if p.zones == "module" {
		if beforeStat == "" && beforePID == "" {
			beforeStat, beforePID = snapshotThermalState()
		}
		if !curZMod {
			// Entering module mode: snapshot ceilings before pre-boost + deploy shared thermal table + tweaks
			_ = pmRemember(CFG + "/policy0/scaling_max_freq")
			_ = pmRemember(CFG + "/policy6/scaling_max_freq")
			_ = pmWriteNode(CFG+"/policy0/scaling_max_freq", c0)
			_ = pmWriteNode(CFG+"/policy6/scaling_max_freq", c6)
			_, restarted, tok := thermalSwapImmediate(key)
			if !tok {
				rollbackCfg()
				pmLogE("apply_abort: thermal_swap failed")
				return "err:apply_failed", 1
			}
			needThermalReload = restarted
			_ = os.WriteFile(filepath.Join(PMDir, ".module_tweaks"), nil, 0o600)
			bgAction = "enter-module"
		} else {
			// Already in module mode: shared high-tier table fast verify (zero restart).
			_, restarted, tok := thermalSwapImmediate(key)
			if !tok {
				rollbackCfg()
				pmLogE("apply_abort: thermal_swap failed")
				return "err:apply_failed", 1
			}
			if restarted {
				needThermalReload = true
				bgAction = "enter-module"
			} else if key == "overdrive" && curK != "overdrive" {
				bgAction = "enter-overdrive"
			}
		}
		zc := buildZoneCache()
		tuneModuleTweaks(p, nolimit, zc)
		if !applyTempSpoof(zc, p, nolimit) {
			pmLogW("spoof: replay failed during switch")
		}
		gov, ok := pinCPU(p, c0, c6, nolimit)
		if !ok {
			rollbackCfg()
			_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0o600)
			pmLogE("apply_abort: pin_cpu failed")
			return "err:apply_failed", 1
		}
		if gov == "walt" {
			tuneWaltPolicies(key)
		}
		pinBus(p, ddr, llcc, nolimit)
		pinGPU(p, nolimit, gen)
		if nolimit {
			odSealThermal()
		}
	} else {
		switch readTrimSpace(PMSpoof) {
		case "normal", "max", "on":
			_ = os.Remove(PMSpoof)
		}
		_, ok := pinCPU(p, c0, c6, nolimit)
		if !ok {
			if bgAction == "leave-module" {
				_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0o600)
				pmLogE("apply_abort: pin_cpu failed after thermal revert")
				return "err:apply_failed", 1
			}
			rollbackCfg()
			pmLogE("apply_abort: pin_cpu failed")
			return "err:apply_failed", 1
		}
		pinBus(p, ddr, llcc, nolimit)
		pinGPU(p, nolimit, gen)
	}

	_ = os.Remove(filepath.Join(PMDir, ".refresh_cache"))
	if !pmGuardStart() {
		return "err:guard", 1
	}
	if err := os.Remove(applying); err != nil {
		return "err:restore_failed", 1
	}
	pmLogN(fmt.Sprintf("apply_done: failures=%d skipped=%d nolimit=%d", pmFails, pmSkips, boolInt(nolimit)))
	details := filepath.Join(PMDir, ".skip_details")
	if pmSkips == 0 || writeAtomic(details, strings.Join(skipRows, "\n")) != nil {
		_ = os.Remove(details)
	}
	_ = writeAtomic(filepath.Join(PMDir, ".skips"), strconv.Itoa(pmSkips))
	_ = writeAtomic(filepath.Join(PMDir, ".failures"), strconv.Itoa(pmFails))

	pmPolicyBatchEnd()
	pmUnlock()

	if bgAction != "" {
		if waitBG {
			runBgSync(gen, bgAction, beforeStat, beforePID)
		} else if needThermalReload || bgAction != "" {
			spawnBgSync(gen, bgAction, beforeStat, beforePID)
		}
	} else {
		setBgsyncState("confirmed:" + gen)
	}

	res := "ok:on"
	if pmFails > 0 {
		res = fmt.Sprintf("warn:partial:%d", pmFails)
	}
	if withSnap {
		return res + "\n__SNAP__\n" + collectStatus("full"), 0
	}
	return res, 0
}
