package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

const (
	fsIOCGetFlags = 0x80086601
	fsIOCSetFlags = 0x40086602
	fsImmutableFL = 0x00000010
)

var (
	tScenesLegacy = []string{
		"thermal-normal.conf", "thermal-cgame.conf", "thermal-mgame.conf", "thermal-tgame.conf",
		"thermal-yuanshen.conf", "thermal-xingtie.conf", "thermal-highfps.conf", "thermal-wgame.conf",
		"thermal-wnormal.conf", "thermal-per-normal.conf", "thermal-hp-normal.conf", "thermal-hp-mgame.conf",
		"thermal-nolimits.conf", "thermal-winplay.conf", "thermal-jkchess.conf", "thermal-video.conf",
		"thermal-4k.conf", "thermal-class0.conf", "thermal-huanji.conf", "thermal-camera.conf",
		"thermal-navigation.conf", "thermal-videochat.conf", "thermal-cclassvideo.conf", "thermal-cvideo.conf",
		"thermal-wclass0.conf", "thermal-wvideo.conf", "thermal-chg-only.conf", "thermal-recharge.conf",
	}
	tScenesBase = []string{
		"thermal-normal.conf", "thermal-boost.conf", "thermal-cgame.conf", "thermal-mgame.conf",
		"thermal-tgame.conf", "thermal-yuanshen.conf", "thermal-wgame.conf", "thermal-wnormal.conf",
		"thermal-nolimits.conf", "thermal-winplay.conf", "thermal-jkchess.conf", "thermal-video.conf",
		"thermal-4k.conf", "thermal-class0.conf", "thermal-huanji.conf", "thermal-camera.conf",
		"thermal-navigation.conf", "thermal-videochat.conf", "thermal-cclassvideo.conf", "thermal-cvideo.conf",
		"thermal-wclass0.conf", "thermal-wvideo.conf", "thermal-chg-only.conf", "thermal-recharge.conf",
	}
	pmSkinZones = map[string]bool{
		"57": true, "58": true, "59": true, "60": true, "63": true,
		"64": true, "65": true, "66": true, "67": true, "68": true,
	}
	pmCPUZoneFallback = map[string]bool{
		"1": true, "2": true, "3": true, "4": true, "5": true, "6": true, "7": true,
		"8": true, "9": true, "10": true, "11": true, "12": true, "13": true, "14": true,
	}
	pmGPUZoneFallback = map[string]bool{
		"23": true, "24": true, "25": true, "26": true, "27": true, "28": true, "29": true, "30": true,
	}
)

// High-control presets share one module thermal table ("overdrive").
func thermalTableKey(presetKey string) string {
	switch presetKey {
	case "performance", "extreme", "overdrive":
		return "overdrive"
	default:
		return presetKey
	}
}

func zoneIsCPU(typ string) bool {
	if strings.HasPrefix(typ, "cpu-") || strings.HasPrefix(typ, "cpuss-") {
		return true
	}
	if len(typ) >= 4 && typ[:3] == "cpu" && typ[3] >= '0' && typ[3] <= '9' {
		if len(typ) == 4 || typ[4] == '-' {
			return true
		}
	}
	return false
}

func zoneIsGPU(typ string) bool {
	if strings.HasPrefix(typ, "gpuss-") || strings.HasPrefix(typ, "fgpuss-") ||
		typ == "gpu" || strings.HasPrefix(typ, "gpu-") || typ == "gpu-usr" {
		return true
	}
	if len(typ) == 4 && typ[:3] == "gpu" && typ[3] >= '0' && typ[3] <= '9' {
		return true
	}
	return false
}

func zoneIsSkin(typ string) bool {
	if typ == "" || strings.Contains(typ, "batt") || typ == "flash_therm" || strings.Contains(typ, "bcl") ||
		strings.Contains(typ, "pm8550") || strings.Contains(typ, "pmih010x") ||
		strings.Contains(typ, "pm8010") || strings.Contains(typ, "pmd802x") || strings.Contains(typ, "pmr735d") {
		return false
	}
	switch typ {
	case "quiet_therm", "wifi_therm", "display_therm", "backlight_therm",
		"charger_therm", "charger1_therm", "conn_therm", "conn_therm2", "xo-therm",
		"shell_front", "shell_back", "shell_frame":
		return true
	}
	return strings.HasPrefix(typ, "skin") || strings.HasPrefix(typ, "board")
}

func zoneIsProtectedHW(typ string) bool {
	return typ == "" || strings.Contains(typ, "batt") || strings.Contains(typ, "charg") ||
		strings.Contains(typ, "usb") || strings.Contains(typ, "bcl") || strings.Contains(typ, "ibat") ||
		strings.Contains(typ, "vbat") || strings.Contains(typ, "wireless") || strings.Contains(typ, "unknown") ||
		strings.Contains(typ, "pm8550") || strings.Contains(typ, "pmih010x") ||
		strings.Contains(typ, "pm8010") || strings.Contains(typ, "pmd802x") || strings.Contains(typ, "pmr735d")
}

func zoneIsOdExtra(id, typ string) bool {
	if pmSkinZones[id] || zoneIsSkin(typ) || zoneIsProtectedHW(typ) {
		return false
	}
	if typ == "ddr" || strings.HasPrefix(typ, "ddr-") ||
		typ == "camera-0" || typ == "camera-1" || typ == "video" ||
		typ == "socd" || typ == "cdsp" || typ == "adsp" ||
		strings.HasPrefix(typ, "nsphvx-") || strings.HasPrefix(typ, "nsphmx-") {
		return true
	}
	return false
}

func zoneSpoofable(id, typ string) bool {
	if typ == "ddr" || strings.HasPrefix(typ, "ddr-") {
		return false
	}
	if pmSkinZones[id] || zoneIsSkin(typ) {
		return false
	}
	return zoneIsCPU(typ) || zoneIsGPU(typ)
}

type zoneCache struct {
	silicon     []string
	allCPU      []string
	allGPU      []string
	ddr         []string
	compute     []string
	odExtra     []string
	odSpoofable []string
	spoofCore   []string
	spoofable   []string
	primaryCPU   []string
	primaryGPU   []string
	skinRead     []string
	pmicZone     string
	pmicFallback string
	socdZone     string
	zoneTotal    int
	zoneOff     int
	zoneOwned   int
	spoofCount  int
}

func buildZoneCache() *zoneCache {
	zc := &zoneCache{}
	ents, err := os.ReadDir("/sys/class/thermal")
	if err != nil {
		return zc
	}
	var ids []int
	idStr := make(map[int]string)
	for _, e := range ents {
		n := e.Name()
		if !strings.HasPrefix(n, "thermal_zone") {
			continue
		}
		s := n[len("thermal_zone"):]
		if !isDigits(s) {
			continue
		}
		v, err := strconv.Atoi(s)
		if err != nil {
			continue
		}
		ids = append(ids, v)
		idStr[v] = s
	}
	sort.Ints(ids)
	var siliconNamed, siliconFallback, skinNamed, skinFallback []string
	pc0, pc1, pcs, pco, pgpu := 0, 0, 0, 0, 0
	for _, iv := range ids {
		id := idStr[iv]
		zd := "/sys/class/thermal/thermal_zone" + id
		typ, ok := readTrim(zd + "/type")
		if !ok {
			continue
		}
		if typ == "pm8550_tz" {
			zc.pmicZone = id
		} else if typ == "pmih010x_tz" && zc.pmicFallback == "" {
			zc.pmicFallback = id
		} else if typ == "socd" {
			zc.socdZone = id
		}
		if zoneIsSkin(typ) {
			skinNamed = append(skinNamed, id)
		} else if typ == "ddr" || strings.HasPrefix(typ, "ddr-") {
			zc.ddr = append(zc.ddr, id)
			if zoneIsOdExtra(id, typ) {
				zc.odExtra = append(zc.odExtra, id)
			}
		} else if zoneSpoofable(id, typ) {
			zc.compute = append(zc.compute, id)
			if zoneIsCPU(typ) {
				zc.allCPU = append(zc.allCPU, id)
				pick := false
				switch {
				case strings.HasPrefix(typ, "cpu-0-") && pc0 < 1:
					pick = true
					pc0++
				case strings.HasPrefix(typ, "cpu-1-") && pc1 < 2:
					pick = true
					pc1++
				case strings.HasPrefix(typ, "cpuss-") && pcs < 1:
					pick = true
					pcs++
				case !strings.HasPrefix(typ, "cpu-0-") && !strings.HasPrefix(typ, "cpu-1-") && !strings.HasPrefix(typ, "cpuss-") && pco < 2:
					pick = true
					pco++
				}
				if pick {
					zc.primaryCPU = append(zc.primaryCPU, id)
				} else {
					zc.spoofCore = append(zc.spoofCore, id)
					zc.spoofable = append(zc.spoofable, id)
				}
				siliconNamed = append(siliconNamed, id)
			} else if zoneIsGPU(typ) {
				zc.allGPU = append(zc.allGPU, id)
				if pgpu < 2 {
					zc.primaryGPU = append(zc.primaryGPU, id)
					pgpu++
				} else {
					zc.spoofCore = append(zc.spoofCore, id)
					zc.spoofable = append(zc.spoofable, id)
				}
				siliconNamed = append(siliconNamed, id)
			} else {
				zc.spoofable = append(zc.spoofable, id)
			}
		} else if zoneIsOdExtra(id, typ) {
			zc.odExtra = append(zc.odExtra, id)
			if typ != "socd" {
				zc.odSpoofable = append(zc.odSpoofable, id)
			}
		} else {
			badSkip := zoneIsProtectedHW(typ)
			if pmSkinZones[id] && !badSkip && !strings.Contains(typ, "ambient") &&
				!strings.Contains(typ, "cpu") && !strings.Contains(typ, "gpu") {
				skinFallback = append(skinFallback, id)
			} else if !badSkip && (pmCPUZoneFallback[id] || pmGPUZoneFallback[id]) {
				siliconFallback = append(siliconFallback, id)
			}
		}
		zc.zoneTotal++
		if fileExists(PMSaved + "/emulated/" + id) {
			zc.spoofCount++
		}
		if mode, ok := readTrim(zd + "/mode"); ok && mode == "disabled" {
			zc.zoneOff++
			if fileExists(PMSaved + zd + "/mode") {
				zc.zoneOwned++
			}
		}
	}
	if len(siliconNamed) > 0 {
		zc.silicon = siliconNamed
	} else {
		zc.silicon = siliconFallback
	}
	if len(skinNamed) > 0 {
		zc.skinRead = skinNamed
	} else {
		zc.skinRead = skinFallback
	}
	return zc
}

type thermalSample struct {
	cpuPeak    int64
	gpuPeak    int64
	tMax       int64
	tMaxZone   string
	tSkin      int64
	skinSource string
	real       int
	cpuOK      bool
	gpuOK      bool
	ddrPeak    int64
	ddrOK      bool
	valid      bool
}

func sampleThermals(zc *zoneCache, zonesMode string) thermalSample {
	s := thermalSample{skinSource: "none"}
	cpuSet := make(map[string]bool)
	for _, z := range zc.allCPU {
		cpuSet[z] = true
	}
	if len(cpuSet) == 0 {
		for _, z := range zc.primaryCPU {
			cpuSet[z] = true
		}
	}
	gpuSet := make(map[string]bool)
	for _, z := range zc.allGPU {
		gpuSet[z] = true
	}
	if len(gpuSet) == 0 {
		for _, z := range zc.primaryGPU {
			gpuSet[z] = true
		}
	}
	pcpuSet := make(map[string]bool)
	for _, z := range zc.primaryCPU {
		pcpuSet[z] = true
	}
	pgpuSet := make(map[string]bool)
	for _, z := range zc.primaryGPU {
		pgpuSet[z] = true
	}
	for _, z := range zc.silicon {
		if fileExists(PMSaved + "/emulated/" + z) {
			continue
		}
		ts, ok := readTrim("/sys/class/thermal/thermal_zone" + z + "/temp")
		if !ok || !inRange(ts, 1000, 200000) {
			continue
		}
		t, _ := parseInt(ts)
		if t > s.tMax {
			s.tMax = t
			s.tMaxZone = z
		}
		s.real++
		if cpuSet[z] && t > s.cpuPeak {
			s.cpuPeak = t
		}
		if gpuSet[z] && t > s.gpuPeak {
			s.gpuPeak = t
		}
		if pcpuSet[z] {
			s.cpuOK = true
		}
		if pgpuSet[z] {
			s.gpuOK = true
		}
	}
	for _, z := range zc.skinRead {
		ts, ok := readTrim("/sys/class/thermal/thermal_zone" + z + "/temp")
		if !ok || !inRange(ts, 1000, 200000) {
			continue
		}
		t, _ := parseInt(ts)
		if t > s.tSkin {
			s.tSkin = t
			s.skinSource = "zone" + z
		}
	}
	if s.tSkin == 0 {
		if bt, ok := readTrim(TM + "/board_sensor_temp"); ok && inRange(bt, 1000, 200000) {
			t, _ := parseInt(bt)
			s.tSkin = t
			s.skinSource = "board"
		}
	}
	for _, z := range zc.ddr {
		if fileExists(PMSaved + "/emulated/" + z) {
			continue
		}
		ts, ok := readTrim("/sys/class/thermal/thermal_zone" + z + "/temp")
		if !ok || !isDigits(ts) {
			continue
		}
		t, _ := parseInt(ts)
		if t > 1000 && t < 150000 {
			s.ddrOK = true
			if t > s.ddrPeak {
				s.ddrPeak = t
			}
		}
	}
	s.valid = s.cpuOK && s.gpuOK && s.tSkin > 0 && (s.ddrOK || (len(zc.ddr) == 0 && zonesMode != "module"))
	return s
}

func sha256File(p string) (string, error) {
	b, err := os.ReadFile(p)
	if err != nil {
		return "", err
	}
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:]), nil
}

func resolveScenes() []string {
	slPath := filepath.Join(TBack, "scenes.list")
	if fileNonEmpty(slPath) && !isSymlink(slPath) {
		if b, err := os.ReadFile(slPath); err == nil {
			fields := strings.Fields(string(b))
			if len(fields) > 0 {
				return fields
			}
		}
	}
	if dirExists(TBack) && fileExists(filepath.Join(TBack, "manifest.v2")) && !fileExists(slPath) {
		return tScenesLegacy
	}
	seen := make(map[string]bool)
	var list []string
	for _, s := range tScenesBase {
		seen[s] = true
		list = append(list, s)
	}
	for _, dir := range []string{TDir, "/odm/etc"} {
		ents, err := os.ReadDir(dir)
		if err != nil {
			continue
		}
		for _, e := range ents {
			name := e.Name()
			if !strings.HasPrefix(name, "thermal-") || !strings.HasSuffix(name, ".conf") {
				continue
			}
			if strings.HasPrefix(name, "thermal-map") || name == "thermal-region-map.conf" {
				continue
			}
			if isSymlink(filepath.Join(dir, name)) || e.IsDir() {
				continue
			}
			if !seen[name] {
				seen[name] = true
				list = append(list, name)
			}
		}
	}
	return list
}

func ownTableHashes() map[string]bool {
	m := make(map[string]bool)
	ents, err := os.ReadDir(TSrc)
	if err != nil {
		return m
	}
	for _, e := range ents {
		if !e.IsDir() {
			continue
		}
		p := filepath.Join(TSrc, e.Name(), "thermal-normal.conf")
		if h, err := sha256File(p); err == nil {
			m[h] = true
		}
	}
	return m
}

func setImmutable(p string, lock bool) error {
	f, err := os.Open(p)
	if err != nil {
		return err
	}
	defer f.Close()
	var flags int64
	_, _, errno := syscall.Syscall(syscall.SYS_IOCTL, f.Fd(), fsIOCGetFlags, uintptr(unsafe.Pointer(&flags)))
	if errno != 0 {
		flagArg := "-i"
		if lock {
			flagArg = "+i"
		}
		_, cerr := runCmd(0, "chattr", flagArg, p)
		return cerr
	}
	newFlags := flags &^ fsImmutableFL
	if lock {
		newFlags = flags | fsImmutableFL
	}
	if newFlags == flags {
		return nil
	}
	_, _, errno = syscall.Syscall(syscall.SYS_IOCTL, f.Fd(), fsIOCSetFlags, uintptr(unsafe.Pointer(&newFlags)))
	if errno != 0 {
		flagArg := "-i"
		if lock {
			flagArg = "+i"
		}
		_, cerr := runCmd(0, "chattr", flagArg, p)
		return cerr
	}
	return nil
}

func unlockScenes(scenes []string) {
	for _, p := range []string{TRoot, filepath.Join(TRoot, "decrypt.txt"), TDir} {
		if fileExists(p) {
			_ = setImmutable(p, false)
		}
	}
	for _, s := range scenes {
		p := filepath.Join(TDir, s)
		if fileExists(p) {
			_ = setImmutable(p, false)
		}
	}
}

func lockScenes(scenes []string) {
	for _, s := range scenes {
		p := filepath.Join(TDir, s)
		if fileExists(p) {
			_ = setImmutable(p, true)
		}
	}
}

func buildSceneManifest(dir string, scenes []string) (string, bool) {
	if len(scenes) == 0 {
		return "", false
	}
	var b strings.Builder
	for _, s := range scenes {
		absPath := filepath.Join(dir, s+".absent")
		filePath := filepath.Join(dir, s)
		if isSymlink(absPath) || isSymlink(filePath) {
			return "", false
		}
		if st, err := os.Stat(absPath); err == nil {
			if st.IsDir() || st.Size() != 0 || fileExists(filePath) {
				return "", false
			}
			h, err := sha256File(absPath)
			if err != nil {
				return "", false
			}
			b.WriteString(h + "  " + s + ".absent\n")
		} else {
			if isSymlink(filePath) || !fileNonEmpty(filePath) {
				return "", false
			}
			h, err := sha256File(filePath)
			if err != nil {
				return "", false
			}
			b.WriteString(h + "  " + s + "\n")
		}
	}
	return b.String(), true
}

func backupComplete(scenes []string) bool {
	if !dirExists(TBack) || isSymlink(TBack) {
		return false
	}
	mf := filepath.Join(TBack, "manifest.v2")
	if isSymlink(mf) || !fileExists(mf) {
		return false
	}
	expB, err := os.ReadFile(mf)
	if err != nil || len(expB) == 0 {
		return false
	}
	cur, ok := buildSceneManifest(TBack, scenes)
	return ok && cur == string(expB)
}

func parseManifest(mf string) (want map[string]string, absent map[string]bool, ok bool) {
	b, err := os.ReadFile(mf)
	if err != nil {
		return nil, nil, false
	}
	want = make(map[string]string)
	absent = make(map[string]bool)
	for _, ln := range strings.Split(string(b), "\n") {
		f := strings.Fields(ln)
		if len(f) < 2 {
			continue
		}
		if strings.HasSuffix(f[1], ".absent") {
			absent[strings.TrimSuffix(f[1], ".absent")] = true
		} else {
			want[f[1]] = f[0]
		}
	}
	return want, absent, true
}

func sceneCheck(mode string, scenes []string) bool {
	if !dirExists(TDir) {
		return false
	}
	want, absent, ok := parseManifest(filepath.Join(TBack, "manifest.v2"))
	if !ok {
		return false
	}
	allowOwn := mode == "before"
	var own map[string]bool
	if allowOwn {
		own = ownTableHashes()
		if len(own) == 0 {
			return false
		}
	}
	okCount := 0
	for _, s := range scenes {
		cf := filepath.Join(TDir, s)
		if isSymlink(cf) {
			return false
		}
		if st, err := os.Stat(cf); err == nil {
			if st.IsDir() {
				return false
			}
			h, err := sha256File(cf)
			if err != nil {
				return false
			}
			if absent[s] {
				if allowOwn && own[h] {
					continue
				}
				return false
			}
			w, exists := want[s]
			if !exists {
				return false
			}
			if h == w || (allowOwn && own[h]) {
				okCount++
				continue
			}
			return false
		} else if !absent[s] {
			return false
		}
	}
	return okCount == len(want)
}

func matchAllScenes(srcHash string, scenes []string) bool {
	if srcHash == "" || len(scenes) == 0 {
		return false
	}
	for _, s := range scenes {
		cf := filepath.Join(TDir, s)
		if isSymlink(cf) {
			return false
		}
		h, err := sha256File(cf)
		if err != nil || h != srcHash {
			return false
		}
	}
	return true
}

func thermalCapture(scenes []string) (justCaptured bool, ok bool) {
	if isSymlink(TBack) {
		return false, false
	}
	if dirExists(TBack) {
		if backupComplete(scenes) {
			return false, true
		}
		pmLogE("capture: incomplete or invalid backup in " + TBack)
		return false, false
	}
	tmpDir := fmt.Sprintf("%s.tmp.%d", TBack, os.Getpid())
	if err := os.MkdirAll(PMPersist, 0o700); err != nil {
		return false, false
	}
	_ = os.RemoveAll(tmpDir)
	if err := os.Mkdir(tmpDir, 0o700); err != nil {
		return false, false
	}
	own := ownTableHashes()
	if len(own) == 0 {
		_ = os.RemoveAll(tmpDir)
		return false, false
	}
	var ownersBuf strings.Builder
	for _, s := range scenes {
		dst := filepath.Join(TDir, s)
		if isSymlink(dst) {
			_ = os.RemoveAll(tmpDir)
			pmLogE("capture: symlink scene=" + s)
			return false, false
		}
		if st, err := os.Stat(dst); err == nil {
			if st.IsDir() || st.Size() == 0 {
				_ = os.RemoveAll(tmpDir)
				pmLogE("capture: empty or non-file " + s)
				return false, false
			}
			b, err := os.ReadFile(dst)
			if err != nil {
				_ = os.RemoveAll(tmpDir)
				return false, false
			}
			sum := sha256.Sum256(b)
			if own[hex.EncodeToString(sum[:])] {
				_ = os.RemoveAll(tmpDir)
				pmLogE("capture: missing provenance (own table present)")
				return false, false
			}
			if err := os.WriteFile(filepath.Join(tmpDir, s), b, st.Mode().Perm()); err != nil {
				_ = os.RemoveAll(tmpDir)
				return false, false
			}
			if sst, ok := st.Sys().(*syscall.Stat_t); ok {
				ownersBuf.WriteString(fmt.Sprintf("%s %d %d\n", s, sst.Uid, sst.Gid))
			}
		} else {
			if err := os.WriteFile(filepath.Join(tmpDir, s+".absent"), nil, 0o600); err != nil {
				_ = os.RemoveAll(tmpDir)
				return false, false
			}
		}
	}
	if ownersBuf.Len() > 0 {
		_ = os.WriteFile(filepath.Join(tmpDir, "owners.list"), []byte(ownersBuf.String()), 0o600)
	}
	if err := os.WriteFile(filepath.Join(tmpDir, "scenes.list"), []byte(strings.Join(scenes, "\n")+"\n"), 0o600); err != nil {
		_ = os.RemoveAll(tmpDir)
		return false, false
	}
	mf, okMf := buildSceneManifest(tmpDir, scenes)
	if !okMf || os.WriteFile(filepath.Join(tmpDir, "manifest.v2"), []byte(mf), 0o600) != nil {
		_ = os.RemoveAll(tmpDir)
		return false, false
	}
	if err := os.Rename(tmpDir, TBack); err != nil {
		_ = os.RemoveAll(tmpDir)
		return false, false
	}
	return true, true
}

// Deploys the shared high-tier thermal table and kicks off non-blocking mi_thermald restart.
// Returns (fastPath, restarted, ok).
func thermalSwapImmediate(presetKey string) (bool, bool, bool) {
	mode := thermalTableKey(presetKey)
	src := filepath.Join(TSrc, mode, "thermal-normal.conf")
	if !romSupported() || !fileNonEmpty(src) || !dirExists(TDir) {
		return false, false, false
	}
	srcBytes, err := os.ReadFile(src)
	if err != nil {
		return false, false, false
	}
	srcSum := sha256.Sum256(srcBytes)
	srcHash := hex.EncodeToString(srcSum[:])
	scenes := resolveScenes()

	// Ultra-fast shared-table check: zero writes, zero chattr, zero restart.
	bgState := readTrimSpace(filepath.Join(PMDir, ".bgsync_state"))
	if readTrimSpace(TStamp) == mode && !strings.HasPrefix(bgState, "unconfirmed:") &&
		fileNonEmpty(filepath.Join(TRoot, "decrypt.txt")) &&
		backupComplete(scenes) && matchAllScenes(srcHash, scenes) {
		return true, false, true
	}

	justCap, ok := thermalCapture(scenes)
	if !ok {
		return false, false, false
	}
	if !justCap && (!backupComplete(scenes) || !sceneCheck("before", scenes)) {
		return false, false, false
	}
	rollbackSwap := func() {
		if _, _, rok := thermalRevertImmediate(); rok {
			thermalRevertCommit()
		}
	}
	unlockScenes(scenes)
	stageDir := fmt.Sprintf("%s/.pm_s.%d", TDir, os.Getpid())
	_ = os.RemoveAll(stageDir)
	if err := os.Mkdir(stageDir, 0o755); err != nil {
		return false, false, false
	}
	var dstArgs []string
	for _, s := range scenes {
		tmp := filepath.Join(stageDir, s)
		if err := os.WriteFile(tmp, srcBytes, 0o444); err != nil {
			_ = os.RemoveAll(stageDir)
			return false, false, false
		}
		_ = os.Chown(tmp, 0, 1000)
		_ = os.Chmod(tmp, 0o444)
	}
	_ = os.Remove(TStamp)
	for _, s := range scenes {
		dst := filepath.Join(TDir, s)
		if err := os.Rename(filepath.Join(stageDir, s), dst); err != nil {
			_ = os.RemoveAll(stageDir)
			rollbackSwap()
			return false, false, false
		}
		dstArgs = append(dstArgs, dst)
	}
	_ = os.RemoveAll(stageDir)
	// Batch restorecon once for SELinux labels (required for mi_thermald read access).
	rcArgs := append([]string{TDir}, dstArgs...)
	_, _ = runCmd(3*time.Second, "restorecon", rcArgs...)
	lockScenes(scenes)
	if !matchAllScenes(srcHash, scenes) {
		pmLogE("swap: verify failed after copy")
		rollbackSwap()
		return false, false, false
	}
	_ = writeAtomic(TThermalTS, strconv.FormatInt(time.Now().Unix(), 10))
	_ = writeAtomic(TStamp, mode)
	// Trigger non-blocking mi_thermald restart; bg-sync confirms decrypt reload.
	if !pmSetProp("ctl.restart", "mi_thermald") {
		pmStopSvc("mi_thermald")
		pmStartSvc("mi_thermald")
	}
	pmLogN(fmt.Sprintf("swap: deployed mode=%s scenes=%d (async_reload)", mode, len(scenes)))
	return false, true, true
}

func currentUnix() int64 {
	return time.Now().Unix()
}

func loadBackupOwners() map[string][2]int {
	out := make(map[string][2]int)
	b, err := os.ReadFile(filepath.Join(TBack, "owners.list"))
	if err != nil {
		return out
	}
	for _, ln := range strings.Split(string(b), "\n") {
		f := strings.Fields(ln)
		if len(f) != 3 {
			continue
		}
		uid, ok1 := parseInt(f[1])
		gid, ok2 := parseInt(f[2])
		if ok1 && ok2 {
			out[f[0]] = [2]int{int(uid), int(gid)}
		}
	}
	return out
}

func thermalRevertCommit() {
	_ = os.Remove(TStamp)
	_ = os.Remove(TThermalTS)
	_ = os.Remove(filepath.Join(PMDir, ".thermal_captured"))
	if dirExists(TBack) {
		retired := fmt.Sprintf("%s.retired.%d", TBack, os.Getpid())
		if err := os.Rename(TBack, retired); err == nil {
			_ = os.RemoveAll(retired)
		}
	}
}

func legacyChecksumBackupOK() bool {
	csPath := filepath.Join(TBack, "checksum")
	if isSymlink(csPath) || !fileNonEmpty(csPath) || fileExists(filepath.Join(TBack, "manifest.v2")) {
		return false
	}
	b, err := os.ReadFile(csPath)
	if err != nil {
		return false
	}
	for _, ln := range strings.Split(string(b), "\n") {
		f := strings.Fields(ln)
		if len(f) < 2 {
			continue
		}
		name := strings.TrimPrefix(f[1], "*")
		h, err := sha256File(filepath.Join(TBack, name))
		if err != nil || h != f[0] {
			return false
		}
	}
	return true
}

// Reverts vendor thermal tables and triggers non-blocking mi_thermald restart.
// Backup TBack is preserved until thermalRevertCommit() is called after reload confirms.
// Returns (noop, restarted, ok).
func thermalRevertImmediate() (bool, bool, bool) {
	scenes := resolveScenes()
	if !dirExists(TBack) {
		if fileExists(TBack) || isSymlink(TBack) || fileExists(TStamp) || fileExists(TThermalTS) {
			return false, false, false
		}
		own := ownTableHashes()
		for _, s := range scenes {
			p := filepath.Join(TDir, s)
			if fileExists(p) {
				if h, err := sha256File(p); err == nil && own[h] {
					pmLogE("revert: orphan module scene present")
					return false, false, false
				}
			}
		}
		if !pmIsSvcRunning("mi_thermald") {
			restarted := false
			for i := 0; i < 30; i++ {
				st := getProp("init.svc.mi_thermald")
				if st == "running" {
					restarted = true
					break
				}
				if st != "restarting" && st != "starting" {
					pmStartSvc("mi_thermald")
				}
				time.Sleep(100 * time.Millisecond)
			}
			if !restarted {
				return false, false, false
			}
		}
		return true, false, true
	}
	legacy := false
	if backupComplete(scenes) {
		if !sceneCheck("before", scenes) {
			pmLogE("revert: scene conflict")
			return false, false, false
		}
	} else if legacyChecksumBackupOK() {
		legacy = true
		pmLogW("revert: using intact legacy checksum backup")
	} else {
		pmLogE("revert: scene conflict")
		return false, false, false
	}
	unlockScenes(scenes)
	var absent map[string]bool
	if !legacy {
		var ok bool
		_, absent, ok = parseManifest(filepath.Join(TBack, "manifest.v2"))
		if !ok {
			return false, false, false
		}
	} else {
		absent = make(map[string]bool)
	}
	owners := loadBackupOwners()
	own := ownTableHashes()
	var restoreArgs []string
	for _, s := range scenes {
		dst := filepath.Join(TDir, s)
		if absent[s] {
			if fileExists(dst) {
				h, err := sha256File(dst)
				if err != nil || !own[h] {
					pmLogE("revert: refused deleting non-module file " + s)
					return false, false, false
				}
				if err := os.Remove(dst); err != nil {
					return false, false, false
				}
			}
		} else {
			src := filepath.Join(TBack, s)
			if legacy && !fileExists(src) {
				continue
			}
			b, err := os.ReadFile(src)
			if err != nil {
				return false, false, false
			}
			st, _ := os.Stat(src)
			perm := os.FileMode(0o644)
			if st != nil {
				perm = st.Mode().Perm()
			}
			tmp := fmt.Sprintf("%s/.pm_r.%d.%s", TDir, os.Getpid(), s)
			if err := os.WriteFile(tmp, b, perm); err != nil {
				return false, false, false
			}
			if og, hasOG := owners[s]; hasOG {
				_ = os.Chown(tmp, og[0], og[1])
			} else {
				_ = os.Chown(tmp, 0, 1000)
			}
			_ = os.Chmod(tmp, perm)
			if err := os.Rename(tmp, dst); err != nil {
				_ = os.Remove(tmp)
				return false, false, false
			}
			restoreArgs = append(restoreArgs, dst)
		}
	}
	if len(restoreArgs) > 0 {
		_, _ = runCmd(3*time.Second, "restorecon", restoreArgs...)
	}
	if !legacy && !sceneCheck("after", scenes) {
		pmLogE("revert: post-restore verification failed")
		return false, false, false
	}
	if !pmSetProp("ctl.restart", "mi_thermald") {
		pmStopSvc("mi_thermald")
		pmStartSvc("mi_thermald")
	}
	pmLogN("revert: stock tables restored (async_reload)")
	return false, true, true
}
