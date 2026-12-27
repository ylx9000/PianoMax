package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var reChmod444 = regexp.MustCompile(`chmod[^a-zA-Z0-9]*444`)

func presetField(key string, col int) string {
	b, err := os.ReadFile(filepath.Join(PMDir, "presets.txt"))
	if err != nil {
		return ""
	}
	for _, ln := range strings.Split(string(b), "\n") {
		if ln == "" || strings.HasPrefix(ln, "#") {
			continue
		}
		f := strings.Split(ln, "\t")
		if len(f) >= 10 && f[0] == key {
			if col >= 0 && col < len(f) {
				return f[col]
			}
		}
	}
	return ""
}

func profileNameToKey(name string) string {
	switch name {
	case "省电":
		return "powersave"
	case "性能":
		return "performance"
	case "极限":
		return "extreme"
	case "狂暴":
		return "overdrive"
	default:
		return "balanced"
	}
}

func validTrips(tc, ts string) bool {
	if tc == "" || ts == "" || tc[0] == '0' || ts[0] == '0' {
		return false
	}
	return inRange(tc, 85000, 120000) && inRange(ts, 45000, 90000)
}

func readTripPair() (int64, int64) {
	raw := readTrimSpace(PMTrip)
	f := strings.Fields(raw)
	if len(f) >= 2 && validTrips(f[0], f[1]) {
		a, _ := parseInt(f[0])
		b, _ := parseInt(f[1])
		return a, b
	}
	return 105000, 60000
}

func ufsHealth() (life, eol string) {
	life, eol = "-", "-"
	hdir := "/sys/devices/platform/soc/1d84000.ufshc/health_descriptor"
	dump := "/sys/devices/virtual/mi_memory/mi_memory_device/ufshcd0/dump_health_desc"
	est := ""
	eolRaw := ""
	if v, ok := readTrim(hdir + "/life_time_estimation_a"); ok {
		if f := strings.Fields(v); len(f) > 0 {
			est = f[0]
		}
	}
	if v, ok := readTrim(hdir + "/eol_info"); ok {
		if f := strings.Fields(v); len(f) > 0 {
			eolRaw = f[0]
		}
	}
	if (est == "" || eolRaw == "") && fileExists(dump) {
		if b, err := os.ReadFile(dump); err == nil {
			for _, ln := range strings.Split(string(b), "\n") {
				if est == "" && strings.Contains(ln, "bDeviceLifeTimeEstA") {
					if idx := strings.IndexByte(ln, '='); idx >= 0 {
						est = strings.TrimSpace(ln[idx+1:])
					}
				}
				if eolRaw == "" && strings.Contains(ln, "bPreEOLInfo") {
					if idx := strings.IndexByte(ln, '='); idx >= 0 {
						eolRaw = strings.TrimSpace(ln[idx+1:])
					}
				}
			}
		}
	}
	switch strings.ToLower(est) {
	case "0x01", "0x1":
		life = "0%-10%"
	case "0x02", "0x2":
		life = "10%-20%"
	case "0x03", "0x3":
		life = "20%-30%"
	case "0x04", "0x4":
		life = "30%-40%"
	case "0x05", "0x5":
		life = "40%-50%"
	case "0x06", "0x6":
		life = "50%-60%"
	case "0x07", "0x7":
		life = "60%-70%"
	case "0x08", "0x8":
		life = "70%-80%"
	case "0x09", "0x9":
		life = "80%-90%"
	case "0x0a", "0xa":
		life = "90%-100%"
	case "0x0b", "0xb":
		life = ">100%"
	}
	switch strings.ToLower(eolRaw) {
	case "0x01", "0x1":
		eol = "<80%"
	case "0x02", "0x2":
		eol = "~80%"
	case "0x03", "0x3":
		eol = ">90%"
	}
	return life, eol
}

func zramStats() (algo, diskMB, origMB, comprMB, wb string) {
	wb = "0"
	if !dirExists("/sys/block/zram0") {
		return
	}
	if ca, ok := readTrim("/sys/block/zram0/comp_algorithm"); ok {
		if i := strings.IndexByte(ca, '['); i >= 0 {
			if j := strings.IndexByte(ca[i+1:], ']'); j >= 0 {
				algo = ca[i+1 : i+1+j]
			}
		}
	}
	if ds, ok := readTrim("/sys/block/zram0/disksize"); ok {
		if d, dok := parseInt(ds); dok {
			diskMB = strconv.FormatInt(d/1048576, 10)
		}
	}
	if mm, ok := readTrim("/sys/block/zram0/mm_stat"); ok {
		f := strings.Fields(mm)
		if len(f) >= 2 {
			if o, ok1 := parseInt(f[0]); ok1 {
				origMB = strconv.FormatInt(o/1048576, 10)
			}
			if c, ok2 := parseInt(f[1]); ok2 {
				comprMB = strconv.FormatInt(c/1048576, 10)
			}
		}
	}
	bd := readTrimSpace("/sys/block/zram0/backing_dev")
	if fileExists("/sys/block/zram0/writeback") && bd != "" && bd != "none" && bd != "chp" {
		wb = "1"
	}
	return
}

func hasMatchInDir(root string, depth int) string {
	if depth > 6 {
		return ""
	}
	ents, err := os.ReadDir(root)
	if err != nil {
		return ""
	}
	for _, e := range ents {
		p := filepath.Join(root, e.Name())
		if e.IsDir() {
			if hit := hasMatchInDir(p, depth+1); hit != "" {
				return hit
			}
			continue
		}
		n := e.Name()
		if n == "perfboostsconfig.xml" {
			return "perfboostsconfig.xml"
		}
		if strings.Contains(n, "thermal") {
			return "thermal override"
		}
	}
	return ""
}

func scanConflicts() (int, string) {
	cache := filepath.Join(PMSaved, ".conflicts_static")
	var staticLines []string
	useCache := false
	if st, err := os.Stat(cache); err == nil && time.Since(st.ModTime()) < 60*time.Second {
		if b, err := os.ReadFile(cache); err == nil {
			useCache = true
			for _, ln := range strings.Split(string(b), "\n") {
				ln = strings.TrimSpace(ln)
				if ln != "" {
					staticLines = append(staticLines, ln)
				}
			}
		}
	}
	if !useCache {
		if ents, err := os.ReadDir(ModRoot); err == nil {
			var out strings.Builder
			for _, e := range ents {
				if !e.IsDir() {
					continue
				}
				mid := e.Name()
				if mid == "pianomax" {
					continue
				}
				md := filepath.Join(ModRoot, mid)
				if fileExists(filepath.Join(md, "disable")) || fileExists(filepath.Join(md, "remove")) {
					continue
				}
				reason := ""
				for _, sub := range []string{"system", "vendor", "odm"} {
					sp := filepath.Join(md, sub)
					if dirExists(sp) {
						if r := hasMatchInDir(sp, 0); r != "" {
							reason = r
							break
						}
					}
				}
				if reason == "" {
					checkScript := func(p string) bool {
						b, err := os.ReadFile(p)
						if err != nil {
							return false
						}
						s := string(b)
						return strings.Contains(s, "mi_thermald") ||
							strings.Contains(s, "scaling_max_freq") ||
							strings.Contains(s, "scaling_min_freq") ||
							strings.Contains(s, "max_pwrlevel") ||
							strings.Contains(s, "core_ctl") ||
							reChmod444.MatchString(s)
					}
					for _, sh := range []string{"service.sh", "post-fs-data.sh", "boot-completed.sh"} {
						if checkScript(filepath.Join(md, sh)) {
							reason = "tuning script"
							break
						}
					}
					if reason == "" {
						if rootSh, err := filepath.Glob(filepath.Join(md, "*.sh")); err == nil {
							for _, sp := range rootSh {
								base := filepath.Base(sp)
								if base == "uninstall.sh" || base == "customize.sh" || base == "action.sh" {
									continue
								}
								if checkScript(sp) {
									reason = "tuning script"
									break
								}
							}
						}
					}
					if reason == "" {
						if sd, err := filepath.Glob(filepath.Join(md, "service.d", "*.sh")); err == nil {
							for _, sp := range sd {
								if checkScript(sp) {
									reason = "tuning script"
									break
								}
							}
						}
					}
				}
				if reason == "" {
					lc := strings.ToLower(mid)
					if strings.HasPrefix(lc, "removethermal") || strings.HasPrefix(lc, "uperf") ||
						strings.HasPrefix(lc, "fas") || strings.HasPrefix(lc, "yc_") || strings.HasPrefix(lc, "cu_") {
						reason = "known tuning/thermal module"
					}
				}
				if reason != "" {
					line := mid + "|" + reason
					staticLines = append(staticLines, line)
					out.WriteString(line + "\n")
				}
			}
			_ = writeAtomic(cache, strings.TrimSuffix(out.String(), "\n"))
		}
	}
	var ids []string
	for _, ln := range staticLines {
		if idx := strings.IndexByte(ln, '|'); idx > 0 {
			ids = append(ids, ln[:idx])
		}
	}
	sceneMod := filepath.Join(ModRoot, "scene_swap_controller")
	if firstPidByComm("scene-daemon") != "" ||
		(dirExists(sceneMod) && !fileExists(filepath.Join(sceneMod, "disable")) && !fileExists(filepath.Join(sceneMod, "remove"))) {
		ids = append(ids, "scene-daemon")
	}
	return len(ids), strings.Join(ids, ",")
}

func collectStatus(mode string) string {
	var b strings.Builder
	kv := func(k, v string) {
		b.WriteString(k)
		b.WriteByte('=')
		b.WriteString(v)
		b.WriteByte('\n')
	}

	ver, id := "", ""
	if propB, err := os.ReadFile(filepath.Join(PMDir, "module.prop")); err == nil {
		for _, ln := range strings.Split(string(propB), "\n") {
			if strings.HasPrefix(ln, "version=") {
				ver = strings.TrimSpace(ln[len("version="):])
			} else if strings.HasPrefix(ln, "id=") {
				id = strings.TrimSpace(ln[len("id="):])
			}
		}
	}
	kv("version", ver)
	kv("id", id)

	if fileExists(filepath.Join(PMDir, "disable")) || fileExists(filepath.Join(PMDir, "remove")) {
		kv("state", "disabled")
	} else if fileExists(PMOff) {
		kv("state", "off")
	} else {
		kv("state", "on")
	}

	holdRaw := readTrimSpace(PMState)
	if holdRaw == "" && PMRunDir != PMDir {
		holdRaw = readTrimSpace(filepath.Join(PMDir, ".state"))
	}
	if holdRaw == "" {
		kv("hold", "starting")
	} else if idx := strings.IndexByte(holdRaw, '|'); idx >= 0 {
		kv("hold", holdRaw[:idx])
	} else {
		kv("hold", holdRaw)
	}

	g := pmGuardPid()
	if g == "" || !pmHeartbeatFresh() {
		g = "down"
	}
	kv("failures", readTrimSpace(filepath.Join(PMDir, ".failures")))
	kv("skipped", readTrimSpace(filepath.Join(PMDir, ".skips")))
	table := readTrimSpace(TStamp)
	kv("table", table)
	if fileExists(filepath.Join(PMDir, ".restore_pending")) {
		kv("restore_pending", "1")
	} else {
		kv("restore_pending", "0")
	}

	pn := readTrimSpace(PMProfile)
	if pn == "" {
		pn = "均衡"
	}
	pk := profileNameToKey(pn)
	zRaw := readTrimSpace(PMZones)
	zonesKernel := "yes"
	zMode := "kernel"
	if zRaw == "module" && romSupported() {
		zonesKernel = "no"
		zMode = "module"
	}
	nl := "0"
	if readTrimSpace(PMNolimit) == "1" && pn == "狂暴" && zRaw == "module" && romSupported() {
		nl = "1"
	}
	kv("nolimit", nl)
	cl := "0"
	if coolerLockOn() {
		cl = "1"
	}
	kv("cooler_lock", cl)
	if fileExists(filepath.Join(PMDir, ".cooler_optout")) {
		kv("cooler_optout", "1")
	} else {
		kv("cooler_optout", "0")
	}
	kv("ext_lock_444", strconv.Itoa(countRecentExtLock444(PMLog, time.Now())))
	if readTrimSpace(PMCPUIDLE) == "1" {
		kv("cpuidle", "1")
	} else {
		kv("cpuidle", "0")
	}
	if readTrimSpace(PMJoyose) == "1" {
		kv("joyose", "1")
	} else {
		kv("joyose", "0")
	}
	sc, ok := readTrim(TM + "/sconfig")
	if !ok || sc == "" {
		sc = "-"
	}
	kv("sconfig", sc)
	upm := readTrimSpace(PMUpmig)
	if !isDigits(upm) {
		switch pk {
		case "overdrive":
			upm = "25"
		case "extreme":
			upm = "35"
		default:
			upm = "45"
		}
	}
	kv("upmigrate", upm)

	scn := 0
	if table != "" {
		scenes := resolveScenes()
		for _, s := range scenes {
			p := filepath.Join(TDir, s)
			if !isSymlink(p) && fileExists(p) {
				scn++
			}
		}
	}
	kv("scenes_count", strconv.Itoa(scn))
	kv("guard", g)
	kv("profile", pn)
	kv("zones", zMode)

	bgState := readTrimSpace(filepath.Join(PMDir, ".bgsync_state"))
	kv("bgsync", bgState)
	if firstPidByComm("mi_thermald") != "" {
		kv("thermald", "running")
	} else {
		svcSt := getProp("init.svc.mi_thermald")
		if svcSt == "restarting" || svcSt == "starting" || svcSt == "running" || strings.HasPrefix(bgState, "pending:") {
			kv("thermald", "restarting")
		} else {
			kv("thermald", "stopped")
		}
	}
	gov6, _ := readTrim(CFG + "/policy6/scaling_governor")
	kv("gov6", gov6)
	ddrF, _ := readTrim(BUS + "/DDR/soc:qcom,memlat:ddr:prime/min_freq")
	llccF, _ := readTrim(BUS + "/LLCC/soc:qcom,memlat:llcc:prime/min_freq")
	gpuFloorLive, _ := readTrim(GPU + "/min_pwrlevel")
	kv("ddr_cap", readTrimSpace(BUS+"/DDR/soc:qcom,memlat:ddr:prime/max_freq"))
	kv("llcc_cap", readTrimSpace(BUS+"/LLCC/soc:qcom,memlat:llcc:prime/max_freq"))
	kv("ddr_floor", ddrF)
	kv("llcc_floor", llccF)
	kv("gpu_floor_live", gpuFloorLive)
	kv("live_ifpc", readTrimSpace(GPU+"/ifpc"))
	kv("live_sleep", readTrimSpace("/sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled"))

	busRaw := readTrimSpace(PMBus)
	bf := strings.Fields(busRaw)
	pDdr, pLlcc := presetField(pk, 5), presetField(pk, 6)
	if len(bf) == 2 && isDigits(bf[0]) && isDigits(bf[1]) {
		pDdr, pLlcc = bf[0], bf[1]
	}
	kv("p_ddr_target", pDdr)
	kv("p_llcc_target", pLlcc)

	// live clocks
	cur0, _ := readTrim(CFG + "/policy0/scaling_cur_freq")
	cur6, _ := readTrim(CFG + "/policy6/scaling_cur_freq")
	max0, _ := readTrim(CFG + "/policy0/scaling_max_freq")
	max6, _ := readTrim(CFG + "/policy6/scaling_max_freq")
	min0, _ := readTrim(CFG + "/policy0/scaling_min_freq")
	min6, _ := readTrim(CFG + "/policy6/scaling_min_freq")
	gov, _ := readTrim(CFG + "/policy0/scaling_governor")
	hw0, _ := readTrim(CFG + "/policy0/cpuinfo_max_freq")
	hw6, _ := readTrim(CFG + "/policy6/cpuinfo_max_freq")
	gpuClk, _ := readTrim(GPU + "/clock_mhz")
	tp, _ := readTrim(GPU + "/thermal_pwrlevel")
	gl, _ := readTrim(GPU + "/max_pwrlevel")
	gpuHW, _ := readTrim(GPU + "/max_gpuclk")
	kv("cur0", cur0)
	kv("cur6", cur6)
	kv("max0", max0)
	kv("max6", max6)
	kv("min0", min0)
	kv("min6", min6)
	kv("gov", gov)
	kv("hw0", hw0)
	kv("hw6", hw6)
	kv("gpu", gpuClk)
	kv("tp", tp)
	kv("gpu_lvl", gl)
	kv("gpu_hw", gpuHW)
	if gl != "" {
		gcap := "0"
		if inRange(gl, 0, 13) {
			idx, _ := strconv.Atoi(gl)
			if freqs, ok := readTrim(GPU + "/gpu_available_frequencies"); ok {
				ff := strings.Fields(freqs)
				if idx < len(ff) && isDigits(ff[idx]) {
					gcap = ff[idx]
				}
			}
		}
		kv("gpu_cap", gcap)
	}
	ddrCur, _ := readTrim(BUS + "/DDR/cur_freq")
	llccCur, _ := readTrim(BUS + "/LLCC/cur_freq")
	kv("ddr", ddrCur)
	kv("llcc", llccCur)

	// temperatures & spoof
	spoofRaw := readTrimSpace(PMSpoof)
	spoofTier := "off"
	switch spoofRaw {
	case "on", "max":
		spoofTier = "max"
	case "normal":
		spoofTier = "normal"
	case "lock":
		spoofTier = "lock"
	}
	if (spoofTier == "normal" || spoofTier == "max") && zonesKernel == "yes" {
		spoofTier = "lock"
	}
	zc := buildZoneCache()
	spoofCap := 0
	if spoofTier == "normal" {
		spoofCap = len(zc.spoofCore)
	} else if spoofTier == "max" {
		spoofCap = len(zc.spoofable)
		if nl == "1" {
			spoofCap += len(zc.odSpoofable)
		}
	}
	smp := sampleThermals(zc, zMode)
	validStr := "0"
	if smp.valid {
		validStr = "1"
	}
	tHotZone := "-"
	if smp.tMaxZone != "" {
		if tz, ok := readTrim("/sys/class/thermal/thermal_zone" + smp.tMaxZone + "/type"); ok && tz != "" {
			tHotZone = tz
		} else {
			tHotZone = "zone" + smp.tMaxZone
		}
	}
	ddrValid := "0"
	if smp.ddrOK {
		ddrValid = "1"
	}
	tripC, tripS := readTripPair()
	kv("ddr_valid", ddrValid)
	kv("sensors_valid", validStr)
	kv("trip_ddr", "90")
	if smp.ddrPeak > 0 {
		kv("t_ddr", strconv.FormatInt(smp.ddrPeak/1000, 10))
	} else {
		kv("t_ddr", "-")
	}
	kv("skin_source", smp.skinSource)
	kv("effective_trip_s", strconv.FormatInt(tripS/1000, 10))
	if smp.tSkin > 0 {
		kv("t_skin", strconv.FormatInt(smp.tSkin/1000, 10))
	} else {
		kv("t_skin", "-")
	}
	if smp.tMax > 0 {
		kv("t_hot", strconv.FormatInt(smp.tMax/1000, 10))
	} else {
		kv("t_hot", "-")
	}
	kv("t_hot_zone", tHotZone)
	kv("trip_c", strconv.FormatInt(tripC/1000, 10))
	kv("trip_s", strconv.FormatInt(tripS/1000, 10))
	if zc.spoofCount > 0 || smp.cpuPeak == 0 {
		kv("t_cpu", "-1")
	} else {
		kv("t_cpu", strconv.FormatInt(smp.cpuPeak/1000, 10))
	}
	if zc.spoofCount > 0 || smp.gpuPeak == 0 {
		kv("t_gpu", "-1")
	} else {
		kv("t_gpu", strconv.FormatInt(smp.gpuPeak/1000, 10))
	}
	if bt, ok := readTrim("/sys/class/power_supply/battery/temp"); ok && isDigits(bt) {
		bv, _ := parseInt(bt)
		kv("t_batt", strconv.FormatInt(bv/10, 10))
	} else {
		kv("t_batt", "-")
	}
	// Live power, battery, PMIC, SOCD & GPU busy telemetry
	batPctS := readTrimSpace("/sys/class/power_supply/battery/capacity")
	batPct, batPctOK := parseInt(batPctS)
	if batPctOK {
		kv("bat_pct", strconv.FormatInt(batPct, 10))
	} else {
		kv("bat_pct", "-")
	}
	batStatus := readTrimSpace("/sys/class/power_supply/battery/status")
	if batStatus == "" {
		batStatus = "-"
	}
	kv("bat_status", batStatus)
	batUV, batUVOK := parseInt(readTrimSpace("/sys/class/power_supply/battery/voltage_now"))
	batUA, batUAOK := parseInt(readTrimSpace("/sys/class/power_supply/battery/current_now"))
	batMV := int64(0)
	if batUVOK && batUV > 0 {
		batMV = batUV / 1000
		kv("bat_mv", strconv.FormatInt(batMV, 10))
	} else {
		kv("bat_mv", "-")
	}
	if batUAOK {
		kv("bat_ma", strconv.FormatInt(batUA/1000, 10))
	} else {
		kv("bat_ma", "-")
	}
	if batUVOK && batUAOK && batUV > 0 {
		absUA := batUA
		if absUA < 0 {
			absUA = -absUA
		}
		watts := float64(batUV) * float64(absUA) / 1e12
		kv("pwr_w", fmt.Sprintf("%.1f", watts))
	} else {
		kv("pwr_w", "-")
	}
	gpuBusyRaw := readTrimSpace(GPU + "/gpu_busy_percentage")
	gpuBusy := strings.TrimSpace(strings.TrimSuffix(gpuBusyRaw, "%"))
	if isDigits(gpuBusy) {
		kv("gpu_busy", gpuBusy)
	} else {
		kv("gpu_busy", "0")
	}
	tPmic := int64(-1)
	socdVal := int64(-1)
	pmicID := zc.pmicZone
	if pmicID == "" {
		pmicID = zc.pmicFallback
	}
	if pmicID != "" {
		if v, okV := parseInt(readTrimSpace("/sys/class/thermal/thermal_zone" + pmicID + "/temp")); okV && v > 0 {
			tPmic = v / 1000
		}
	}
	if zc.socdZone != "" {
		if v, okV := parseInt(readTrimSpace("/sys/class/thermal/thermal_zone" + zc.socdZone + "/temp")); okV && v >= 0 && v <= 100 {
			socdVal = v
		}
	}
	if tPmic >= 0 {
		kv("t_pmic", strconv.FormatInt(tPmic, 10))
	} else {
		kv("t_pmic", "-")
	}
	if socdVal >= 0 {
		kv("socd_val", strconv.FormatInt(socdVal, 10))
	} else {
		kv("socd_val", "-")
	}
	hwWarn := "ok"
	if smp.tMax >= 98000 {
		hwWarn = "thermal_wall"
	} else if batMV > 0 && batMV < 3600 {
		hwWarn = "vbat_sag"
	} else if batPctOK && batPct < 20 && strings.EqualFold(batStatus, "Charging") {
		hwWarn = "low_bat_chg"
	} else if socdVal >= 85 {
		hwWarn = "socd_high"
	}
	kv("hw_warn", hwWarn)
	if brt, ok := readTrim(TM + "/board_sensor_temp"); ok && inRange(brt, 1000, 200000) {
		brv, _ := parseInt(brt)
		kv("t_board", strconv.FormatInt(brv/1000, 10))
	} else {
		kv("t_board", "-")
	}
	if spoofTier == "lock" && fileExists(PMSaved+"/override") {
		kv("spoof", "lock")
	} else if spoofTier != "off" && zc.spoofCount > 0 {
		kv("spoof", spoofTier)
	} else {
		kv("spoof", "off")
	}
	kv("spoof_n", strconv.Itoa(zc.spoofCount))
	kv("spoof_cap", strconv.Itoa(spoofCap))
	kv("trip", fmt.Sprintf("%d %d", tripC, tripS))

	ovCache := readTrimSpace(filepath.Join(PMDir, ".override"))
	if !fileExists(PMSaved + "/override") {
		kv("override", "inactive")
	} else if ovCache != "" {
		kv("override", ovCache)
	} else {
		ov, _ := runCmd(2*time.Second, "dumpsys", "thermalservice")
		line := ""
		for _, ln := range strings.Split(ov, "\n") {
			if strings.Contains(ln, "IsStatusOverride") {
				line = strings.ReplaceAll(ln, " ", "")
				break
			}
		}
		kv("override", line)
	}

	// memory
	memFree, memAvail, cmaFree := "", "", ""
	if mb, err := os.ReadFile("/proc/meminfo"); err == nil {
		for _, ln := range strings.Split(string(mb), "\n") {
			if strings.HasPrefix(ln, "MemFree:") {
				if f := strings.Fields(ln); len(f) >= 2 {
					memFree = f[1]
				}
			} else if strings.HasPrefix(ln, "MemAvailable:") {
				if f := strings.Fields(ln); len(f) >= 2 {
					memAvail = f[1]
				}
			} else if strings.HasPrefix(ln, "CmaFree:") {
				if f := strings.Fields(ln); len(f) >= 2 {
					cmaFree = f[1]
				}
			}
		}
	}
	kv("memfree", memFree)
	kv("memavail", memAvail)
	kv("cmafree", cmaFree)

	kv("zone_off", strconv.Itoa(zc.zoneOff))
	kv("zone_owned", strconv.Itoa(zc.zoneOwned))
	kv("zone_on", strconv.Itoa(zc.zoneTotal-zc.zoneOff))
	kv("zone_total", strconv.Itoa(zc.zoneTotal))

	// target / stage / gpu / gov / trip / spoof
	tgF := strings.Fields(readTrimSpace(PMTarget))
	b0, b6 := presetField(pk, 2), presetField(pk, 3)
	if len(tgF) >= 2 && isDigits(tgF[0]) && isDigits(tgF[1]) {
		b0, b6 = tgF[0], tgF[1]
	}
	kv("p_target", b0+" "+b6)

	mtRaw := readTrimSpace(PMMinTarget)
	if mtRaw == "" {
		kv("p_min_target", "-")
	} else {
		kv("p_min_target", mtRaw)
	}
	mtF := strings.Fields(mtRaw)
	if len(mtF) >= 2 && isDigits(mtF[0]) && isDigits(mtF[1]) {
		kv("p_cpu_min0", mtF[0])
		kv("p_cpu_min6", mtF[1])
	} else if mtRaw == "" && zMode == "kernel" {
		kv("p_cpu_min0", "")
		kv("p_cpu_min6", "")
	} else {
		m0, m6 := "", ""
		if zonesKernel == "no" {
			switch pk {
			case "overdrive":
				if coolerLockOn() {
					m0, m6 = b0, b6
				} else {
					m0, m6 = "1152000", "1401600"
				}
			case "extreme":
				m0, m6 = "1152000", "1401600"
			case "performance":
				m0, m6 = "748800", "1017600"
			}
		}
		kv("p_cpu_min0", m0)
		kv("p_cpu_min6", m6)
	}
	stRaw := readTrimSpace(PMStage)
	if stRaw == "" {
		kv("p_stage", "-")
	} else {
		kv("p_stage", stRaw)
	}
	pg := readTrimSpace(PMGPU)
	if pg == "" {
		kv("p_gpu", "-")
	} else {
		kv("p_gpu", pg)
	}
	fl := readTrimSpace(PMGPUMinp)
	if inRange(fl, 0, 13) {
		kv("p_gpu_minp", fl)
	} else if fl == "" && (pn == "均衡" || pn == "省电") {
		kv("p_gpu_minp", "12")
	} else {
		switch pk {
		case "overdrive":
			if coolerLockOn() {
				kv("p_gpu_minp", "0")
			} else {
				kv("p_gpu_minp", "12")
			}
		case "extreme":
			kv("p_gpu_minp", "12")
		case "performance":
			kv("p_gpu_minp", "12")
		default:
			kv("p_gpu_minp", "12")
		}
	}
	dGov := readTrimSpace(PMGov)
	if dGov == "" {
		dGov = "-"
	}
	kv("d_gov", dGov)
	dTrip := readTrimSpace(PMTrip)
	if dTrip == "" {
		dTrip = "-"
	}
	kv("d_trip", dTrip)
	dSp := spoofRaw
	if dSp == "" {
		dSp = "-"
	}
	kv("d_spoof_tier", dSp)

	rfrCache := filepath.Join(PMDir, ".refresh_cache")
	rfr := readTrimSpace(rfrCache)
	rfrFresh := false
	if rfr != "" {
		if mode == "snapshot" {
			rfrFresh = true
		} else if st, err := os.Stat(rfrCache); err == nil && time.Since(st.ModTime()) < 30*time.Second {
			rfrFresh = true
		}
	}
	if !rfrFresh {
		if v, ok := pmSettingsGet("secure", "user_refresh_rate"); ok {
			if v == "null" || isDigits(v) {
				rfr = v
				_ = writeAtomic(rfrCache, v)
			}
		} else if mode != "snapshot" {
			rfr = ""
			_ = os.Remove(rfrCache)
		}
	}
	kv("p_refresh", rfr)

	if mode != "snapshot" {
		if romSupported() {
			kv("rom_supported", "1")
		} else {
			kv("rom_supported", "0")
		}
		rd := func(k, p string) {
			v, _ := readTrim(p)
			kv(k, v)
		}
		rd("p_min_free", "/proc/sys/vm/min_free_kbytes")
		rd("p_extfrag", "/proc/sys/vm/extfrag_threshold")
		rd("p_proact", "/proc/sys/vm/compaction_proactiveness")
		rd("p_min_ttl", "/sys/kernel/mm/lru_gen/min_ttl_ms")
		rd("p_slice", "/sys/kernel/debug/sched/base_slice_ns")
		rd("p_mig", "/sys/kernel/debug/sched/migration_cost_ns")
		rd("p_uclamp_min", "/dev/cpuctl/top-app/cpu.uclamp.min")
		rd("p_bg_max", "/dev/cpuctl/background/cpu.uclamp.max")
		rd("p_rtdef", "/proc/sys/kernel/sched_util_clamp_min_rt_default")
		rd("p_boost_ms", "/proc/sys/walt/input_boost/input_boost_ms")
		rd("p_edboost", "/proc/sys/walt/sched_ed_boost")
		rd("p_gpu_idle", GPU+"/idle_timer")
		rd("p_gpu_ifpc", GPU+"/ifpc")
		rd("p_ddr", BUS+"/DDR/soc:qcom,memlat:ddr:prime/min_freq")
		rd("p_llcc", BUS+"/LLCC/soc:qcom,memlat:llcc:prime/min_freq")

		wdCache := filepath.Join(PMSaved, ".watchdog_cache")
		wd := ""
		if st, err := os.Stat(wdCache); err == nil && time.Since(st.ModTime()) < 30*time.Second {
			wd = readTrimSpace(wdCache)
		} else {
			if v, ok := pmSettingsGet("global", "watchdog_timeout_millis"); ok {
				wd = v
				_ = writeAtomic(wdCache, v)
			}
		}
		kv("p_watchdog", wd)

		algo, diskMB, origMB, comprMB, wb := zramStats()
		life, eol := ufsHealth()
		kv("zram_algo", algo)
		kv("zram_orig_mb", origMB)
		kv("zram_compr_mb", comprMB)
		kv("zram_disk_mb", diskMB)
		kv("zram_wb", wb)
		kv("ufs_life", life)
		kv("ufs_eol", eol)

		cfn, cfl := scanConflicts()
		kv("conflict_n", strconv.Itoa(cfn))
		kv("conflicts", cfl)
	}
	return b.String()
}

func countRecentExtLock444(logPath string, now time.Time) int {
	f, err := os.Open(logPath)
	if err != nil {
		return 0
	}
	defer f.Close()
	const maxTail = 65536
	st, err := f.Stat()
	if err != nil {
		return 0
	}
	start := int64(0)
	if st.Size() > maxTail {
		start = st.Size() - maxTail
	}
	buf := make([]byte, st.Size()-start)
	n, err := f.ReadAt(buf, start)
	if err != nil && n == 0 {
		return 0
	}
	s := string(buf[:n])
	if start > 0 {
		if idx := strings.IndexByte(s, '\n'); idx >= 0 {
			s = s[idx+1:]
		}
	}
	cutoff := now.Add(-5 * time.Minute)
	count := 0
	for _, ln := range strings.Split(s, "\n") {
		if !strings.Contains(ln, "policy_retry") || !strings.Contains(ln, "restored_mode=444") {
			continue
		}
		if len(ln) >= 14 {
			if ts, err := time.ParseInLocation("2006-01-02 15:04:05", fmt.Sprintf("%04d-%s", now.Year(), ln[:14]), now.Location()); err == nil {
				if ts.After(now.Add(24 * time.Hour)) {
					ts = ts.AddDate(-1, 0, 0)
				}
				if ts.Before(cutoff) {
					continue
				}
			}
		}
		count++
	}
	return count
}
