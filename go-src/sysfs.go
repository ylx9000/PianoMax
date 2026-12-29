package main

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
	_ "time/tzdata"
)

const (
	CFG        = "/sys/devices/system/cpu/cpufreq"
	TM         = "/sys/devices/virtual/thermal/thermal_message"
	GPU        = "/sys/class/kgsl/kgsl-3d0"
	BUS        = "/sys/devices/system/cpu/bus_dcvs"
	PMOff      = "/data/adb/modules/.pianomax_off"
	PMPersist  = "/data/adb/.pianomax"
	PMSaved    = "/dev/.pianomax-values"
	PMSkipFile = "/dev/.pianomax-skip"
	PMDevCache = "/dev/.pianomax-device"
	TRoot      = "/data/vendor/thermal"
	TDir       = "/data/vendor/thermal/config"
	ModRoot    = "/data/adb/modules"
)

var (
	TBack        = "/data/adb/.pianomax/thermal"
	PMDir        string
	PMRunDir     string
	PMLog        string
	PMState      string
	PMHeartbeat  string
	PMTarget     string
	PMMinTarget  string
	PMStage      string
	PMTrip       string
	PMGPU        string
	PMGPUMinp    string
	PMBus        string
	PMZones      string
	PMProfile    string
	PMNolimit    string
	PMCoolerLock string
	PMJoyose     string
	PMCPUIDLE    string
	PMUpmig      string
	PMSpoof      string
	PMGov        string
	TStamp       string
	TThermalTS   string
	TSrc         string
	PMSwitchGen  string
	PMWriterLock string

	pmCompMu    sync.RWMutex
	pmComp      = "core"
	pmWriter    string
	pmFails     int
	pmSkips     int
	pmClNote    string
	atomicTmpID uint64
	skipMu      sync.Mutex
	skipLoad    bool
	skipSet     map[string]bool
	batchOn     bool
	batchSet    map[string]bool
	batchList   []string
	devMu       sync.Mutex
	devCache    string
	logMu       sync.Mutex
)

func setPMComp(c string) {
	pmCompMu.Lock()
	pmComp = c
	pmCompMu.Unlock()
}

func getPMComp() string {
	pmCompMu.RLock()
	c := pmComp
	pmCompMu.RUnlock()
	return c
}

func initPaths() {
	if env := os.Getenv("PM_DIR"); env != "" && fileExists(filepath.Join(env, "module.prop")) {
		PMDir = env
	} else if exe, err := os.Executable(); err == nil {
		cand := filepath.Dir(filepath.Dir(exe))
		if fileExists(filepath.Join(cand, "module.prop")) {
			PMDir = cand
		} else {
			PMDir = filepath.Dir(exe)
		}
	}
	if PMDir == "" {
		PMDir = "/data/adb/modules/pianomax"
	}
	PMRunDir = PMDir
	if PMDir == "/data/adb/modules/pianomax" {
		if err := os.MkdirAll("/dev/.pianomax-runtime", 0o700); err == nil {
			_ = os.Chmod("/dev/.pianomax-runtime", 0o700)
			PMRunDir = "/dev/.pianomax-runtime"
		}
	}
	PMLog = filepath.Join(PMDir, "pianomax.log")
	PMState = filepath.Join(PMRunDir, ".state")
	PMHeartbeat = filepath.Join(PMRunDir, ".heartbeat")
	PMTarget = filepath.Join(PMDir, ".target")
	PMMinTarget = filepath.Join(PMDir, ".min_target")
	PMStage = filepath.Join(PMDir, ".stage")
	PMTrip = filepath.Join(PMDir, ".trip")
	PMGPU = filepath.Join(PMDir, ".gpu")
	PMGPUMinp = filepath.Join(PMDir, ".gpu_minp")
	PMBus = filepath.Join(PMDir, ".bus")
	PMZones = filepath.Join(PMDir, ".zones")
	PMProfile = filepath.Join(PMDir, ".profile")
	PMNolimit = filepath.Join(PMDir, ".nolimit")
	PMCoolerLock = filepath.Join(PMDir, ".cooler_lock")
	PMJoyose = filepath.Join(PMDir, ".joyose")
	PMCPUIDLE = filepath.Join(PMDir, ".cpuidle")
	PMUpmig = filepath.Join(PMDir, ".upmigrate")
	PMSpoof = filepath.Join(PMDir, ".spoof")
	PMGov = filepath.Join(PMDir, ".gov")
	TStamp = filepath.Join(PMDir, ".thermal_mode")
	TThermalTS = filepath.Join(PMDir, ".thermal_ts")
	TSrc = filepath.Join(PMDir, "thermal")
	PMSwitchGen = filepath.Join(PMDir, ".switch_gen")
	PMWriterLock = filepath.Join(PMDir, ".writer")

	// Align Go log timestamps with Android device timezone (avoid UTC 8h drift).
	tz := getProp("persist.sys.timezone")
	if tz == "" {
		tz = "Asia/Shanghai"
	}
	if loc, err := time.LoadLocation(tz); err == nil {
		time.Local = loc
	}
	// Tighten permissions on volatile /dev directories if they already exist.
	for _, d := range []string{PMSaved, "/dev/.pianomax-boot-min"} {
		if dirExists(d) {
			_ = os.Chmod(d, 0o700)
		}
	}
}

func fileExists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}

func fileNonEmpty(p string) bool {
	st, err := os.Stat(p)
	return err == nil && !st.IsDir() && st.Size() > 0
}

func dirExists(p string) bool {
	st, err := os.Stat(p)
	return err == nil && st.IsDir()
}

func isSymlink(p string) bool {
	st, err := os.Lstat(p)
	return err == nil && st.Mode()&os.ModeSymlink != 0
}

func readTrim(p string) (string, bool) {
	b, err := os.ReadFile(p)
	if err != nil {
		return "", false
	}
	return strings.TrimRight(string(b), "\r\n"), true
}

func readTrimSpace(p string) string {
	b, err := os.ReadFile(p)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func isDigits(s string) bool {
	if s == "" {
		return false
	}
	for i := 0; i < len(s); i++ {
		if s[i] < '0' || s[i] > '9' {
			return false
		}
	}
	return true
}

func parseInt(s string) (int64, bool) {
	s = strings.TrimSpace(s)
	if s == "" {
		return 0, false
	}
	v, err := strconv.ParseInt(s, 10, 64)
	if err != nil {
		return 0, false
	}
	return v, true
}

func inRange(s string, lo, hi int64) bool {
	if !isDigits(s) {
		return false
	}
	v, err := strconv.ParseInt(s, 10, 64)
	return err == nil && v >= lo && v <= hi
}

func writeAtomic(p, val string) error {
	dir := filepath.Dir(p)
	mode := os.FileMode(0o755)
	if dir == PMSaved || strings.HasPrefix(dir, PMSaved+string(os.PathSeparator)) || dir == PMPersist {
		mode = 0o700
	}
	if err := os.MkdirAll(dir, mode); err != nil {
		return err
	}
	seq := atomic.AddUint64(&atomicTmpID, 1)
	tmp := fmt.Sprintf("%s.tmp.%d.%d", p, os.Getpid(), seq)
	data := []byte(val + "\n")
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	if err := os.Rename(tmp, p); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func pmLogWithComp(comp, level, msg string) {
	logMu.Lock()
	defer logMu.Unlock()
	if comp == "" {
		comp = "core"
	}
	evt := msg
	if idx := strings.IndexAny(msg, " :"); idx >= 0 {
		evt = msg[:idx]
		rest := strings.TrimPrefix(msg[idx:], ": ")
		if rest == msg[idx:] {
			rest = strings.TrimPrefix(msg[idx:], ":")
		}
		if rest == msg[idx:] {
			rest = strings.TrimPrefix(msg[idx:], " ")
		}
		msg = rest
	} else {
		msg = ""
	}
	if evt == "" {
		evt = "evt"
	}
	evt = strings.ToLower(evt)
	var clean strings.Builder
	for i := 0; i < len(evt); i++ {
		c := evt[i]
		if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' {
			clean.WriteByte(c)
		}
	}
	if clean.Len() == 0 {
		clean.WriteString("evt")
	}
	ts := time.Now().Format("01-02 15:04:05")
	line := fmt.Sprintf("%s %s %s %s %s\n", ts, level, comp, clean.String(), msg)
	pmLogTrimLocked()
	f, err := os.OpenFile(PMLog, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o640)
	if err != nil {
		return
	}
	_, _ = f.WriteString(line)
	_ = f.Close()
}

func pmLog(level, msg string) {
	pmLogWithComp(getPMComp(), level, msg)
}

func pmLogTrimLocked() {
	const maxLogBytes = 256 * 1024
	st, err := os.Stat(PMLog)
	if err != nil || st.Size() < maxLogBytes {
		return
	}
	_ = os.Rename(PMLog, PMLog+".1")
}

func pmLogN(msg string) { pmLog("N", msg) }
func pmLogW(msg string) { pmLog("W", msg) }
func pmLogE(msg string) { pmLog("E", msg) }
func pmLogD(msg string) { pmLog("D", msg) }

func runCmd(timeout time.Duration, name string, args ...string) (string, error) {
	cmd := exec.Command(name, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = nil
	if timeout <= 0 {
		err := cmd.Run()
		return strings.TrimSpace(out.String()), err
	}
	if err := cmd.Start(); err != nil {
		return "", err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case err := <-done:
		return strings.TrimSpace(out.String()), err
	case <-timer.C:
		if cmd.Process != nil {
			_ = syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL)
		}
		<-done
		return "", fmt.Errorf("timeout")
	}
}

func getProp(key string) string {
	out, err := runCmd(1*time.Second, "getprop", key)
	if err != nil {
		return ""
	}
	return out
}

func deviceMatches() bool {
	devMu.Lock()
	if devCache != "" {
		ok := devCache == "piano"
		devMu.Unlock()
		return ok
	}
	devMu.Unlock()
	if v := readTrimSpace(PMDevCache); v != "" {
		devMu.Lock()
		devCache = v
		devMu.Unlock()
		return v == "piano"
	}
	v := getProp("ro.product.device")
	if v != "" {
		devMu.Lock()
		devCache = v
		devMu.Unlock()
		_ = os.WriteFile(PMDevCache, []byte(v+"\n"), 0o644)
	}
	return v == "piano"
}

func romSupported() bool {
	return deviceMatches() && dirExists(TDir)
}

func uptimeSec() (int64, bool) {
	b, err := os.ReadFile("/proc/uptime")
	if err != nil {
		return 0, false
	}
	fields := strings.Fields(string(b))
	if len(fields) == 0 {
		return 0, false
	}
	dot := strings.IndexByte(fields[0], '.')
	if dot >= 0 {
		return parseInt(fields[0][:dot])
	}
	return parseInt(fields[0])
}

func findPidsByComm(target string) []string {
	ents, err := os.ReadDir("/proc")
	if err != nil {
		return nil
	}
	var pids []string
	for _, e := range ents {
		name := e.Name()
		if !isDigits(name) {
			continue
		}
		b, err := os.ReadFile("/proc/" + name + "/comm")
		if err != nil {
			continue
		}
		if strings.TrimSpace(string(b)) == target {
			pids = append(pids, name)
		}
	}
	return pids
}

func firstPidByComm(target string) string {
	pids := findPidsByComm(target)
	if len(pids) == 0 {
		return ""
	}
	return pids[0]
}

func ownerLive(pid string) bool {
	if !isDigits(pid) || !dirExists("/proc/"+pid) {
		return false
	}
	b, err := os.ReadFile("/proc/" + pid + "/stat")
	if err != nil {
		return true
	}
	s := string(b)
	if idx := strings.LastIndex(s, ") "); idx >= 0 && idx+2 < len(s) {
		st := s[idx+2]
		if st == 'Z' || st == 'X' {
			return false
		}
	}
	return true
}

func pmLock() bool {
	self := strconv.Itoa(os.Getpid())
	envWriter := os.Getenv("PM_WRITER")
	if owner, err := os.Readlink(PMWriterLock); err == nil && owner != "" {
		if ownerLive(owner) {
			if envWriter != "" && owner == envWriter {
				pmWriter = envWriter
				return true
			}
			return owner == self
		}
		gcDir := filepath.Join(PMDir, ".lock_gc")
		if err := os.Mkdir(gcDir, 0o700); err != nil {
			if st, serr := os.Stat(gcDir); serr == nil && time.Since(st.ModTime()) > 5*time.Second {
				_ = os.Remove(gcDir)
			}
			if err2 := os.Mkdir(gcDir, 0o700); err2 != nil {
				return false
			}
		}
		if cur, err := os.Readlink(PMWriterLock); err == nil && cur == owner && !ownerLive(owner) {
			_ = os.Remove(PMWriterLock)
		}
		_ = os.Remove(gcDir)
	}
	if err := os.Symlink(self, PMWriterLock); err != nil {
		return false
	}
	pmWriter = self
	return true
}

func pmLockWait(maxWait time.Duration) bool {
	deadline := time.Now().Add(maxWait)
	for {
		if pmLock() {
			return true
		}
		if time.Now().After(deadline) {
			return false
		}
		time.Sleep(20 * time.Millisecond)
	}
}

func pmUnlock() {
	self := strconv.Itoa(os.Getpid())
	if pmWriter != self {
		return
	}
	if cur, err := os.Readlink(PMWriterLock); err == nil && cur == self {
		_ = os.Remove(PMWriterLock)
	}
	pmWriter = ""
}

func pmSkipLoad() {
	skipMu.Lock()
	defer skipMu.Unlock()
	if skipLoad {
		return
	}
	skipLoad = true
	skipSet = make(map[string]bool)
	if b, err := os.ReadFile(PMSkipFile); err == nil {
		for _, ln := range strings.Split(string(b), "\n") {
			ln = strings.TrimSpace(ln)
			if ln != "" {
				skipSet[ln] = true
			}
		}
	}
}

func pmSkipHas(p string) bool {
	pmSkipLoad()
	skipMu.Lock()
	defer skipMu.Unlock()
	return skipSet[p]
}

func pmSkipAdd(p string) {
	pmSkipLoad()
	skipMu.Lock()
	defer skipMu.Unlock()
	if skipSet[p] {
		return
	}
	skipSet[p] = true
	f, err := os.OpenFile(PMSkipFile, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err == nil {
		_, _ = f.WriteString(p + "\n")
		_ = f.Close()
	}
}

func pmPolicyNode(p string) bool {
	switch p {
	case CFG + "/policy0/scaling_governor",
		CFG + "/policy0/scaling_min_freq",
		CFG + "/policy0/scaling_max_freq",
		CFG + "/policy6/scaling_governor",
		CFG + "/policy6/scaling_min_freq",
		CFG + "/policy6/scaling_max_freq",
		GPU + "/min_pwrlevel",
		GPU + "/max_pwrlevel":
		return true
	}
	return false
}

func statModeOctal(p string) (string, bool) {
	st, err := os.Stat(p)
	if err != nil {
		return "", false
	}
	return fmt.Sprintf("%o", st.Mode().Perm()), true
}

func isReadOnlyOctalMode(m string) bool {
	if len(m) < 3 || len(m) > 4 {
		return false
	}
	mv, err := strconv.ParseUint(m, 8, 32)
	if err != nil {
		return false
	}
	return (mv & 0o200) == 0
}

func isOwnerWritable(p string) bool {
	st, err := os.Stat(p)
	if err != nil {
		return false
	}
	return (st.Mode().Perm() & 0o200) != 0
}

func pmRelockPolicy(p string) bool {
	if !pmPolicyNode(p) {
		return false
	}
	jf := PMSaved + "/relock" + p
	if !fileExists(jf) {
		return true
	}
	om := readTrimSpace(jf)
	if !isReadOnlyOctalMode(om) {
		return false
	}
	mv, err := strconv.ParseUint(om, 8, 32)
	if err != nil {
		return false
	}
	if err := os.Chmod(p, os.FileMode(mv)); err == nil {
		if m, ok := statModeOctal(p); ok && m == om {
			if os.Remove(jf) == nil {
				return true
			}
		}
	}
	pmLogE("policy_relock: failed " + p)
	_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0o600)
	return false
}

func pmPolicyBatchBegin() {
	if batchOn {
		return
	}
	batchOn = true
	batchSet = make(map[string]bool)
	batchList = nil
	nodes := []string{
		CFG + "/policy0/scaling_governor",
		CFG + "/policy0/scaling_max_freq",
		CFG + "/policy0/scaling_min_freq",
		CFG + "/policy6/scaling_governor",
		CFG + "/policy6/scaling_max_freq",
		CFG + "/policy6/scaling_min_freq",
		GPU + "/max_pwrlevel",
		GPU + "/min_pwrlevel",
	}
	for _, p := range nodes {
		m, ok := statModeOctal(p)
		if !ok || !isReadOnlyOctalMode(m) {
			continue
		}
		jf := PMSaved + "/relock" + p
		if err := os.MkdirAll(filepath.Dir(jf), 0o700); err != nil {
			continue
		}
		if err := os.WriteFile(jf, []byte(m+"\n"), 0o600); err != nil {
			continue
		}
		if err := os.Chmod(p, 0o644); err != nil {
			pmRelockPolicy(p)
			continue
		}
		batchSet[p] = true
		batchList = append(batchList, p)
	}
}

func pmPolicyBatchEnd() bool {
	if !batchOn {
		return true
	}
	batchOn = false
	list := batchList
	batchList = nil
	batchSet = nil
	okAll := true
	for _, p := range list {
		jf := PMSaved + "/relock" + p
		om := readTrimSpace(jf)
		if !isReadOnlyOctalMode(om) {
			om = "444"
		}
		mv, _ := strconv.ParseUint(om, 8, 32)
		_ = os.Chmod(p, os.FileMode(mv))
		if m, ok := statModeOctal(p); ok && m == om {
			_ = os.Remove(jf)
		} else if !pmRelockPolicy(p) {
			okAll = false
		}
	}
	return okAll
}

func pmWriteNode(p, val string) bool {
	if !fileExists(p) {
		return false
	}
	if batchOn && batchSet[p] {
		return os.WriteFile(p, []byte(val+"\n"), 0o644) == nil
	}
	if pmPolicyNode(p) && fileExists(PMSaved+"/relock"+p) && !pmRelockPolicy(p) {
		return false
	}
	if err := os.WriteFile(p, []byte(val+"\n"), 0o644); err == nil {
		return true
	}
	isManagedPath := pmPolicyNode(p) ||
		strings.HasPrefix(p, "/sys/") ||
		strings.HasPrefix(p, "/dev/cpuctl/") ||
		strings.HasPrefix(p, "/dev/cpuset/")
	if !isManagedPath {
		return false
	}
	origMode, ok := statModeOctal(p)
	if !ok {
		return false
	}
	if isOwnerWritable(p) {
		return false
	}
	if pmPolicyNode(p) {
		jf := PMSaved + "/relock" + p
		if err := os.MkdirAll(filepath.Dir(jf), 0o700); err != nil {
			return false
		}
		if err := writeAtomic(jf, origMode); err != nil {
			return false
		}
		rc := 1
		if err := os.Chmod(p, 0o644); err == nil {
			if err2 := os.WriteFile(p, []byte(val+"\n"), 0o644); err2 == nil {
				rc = 0
			}
		}
		if !pmRelockPolicy(p) {
			return false
		}
		pmLogD(fmt.Sprintf("policy_retry: path=%s rc=%d restored_mode=%s", p, rc, origMode))
		return rc == 0
	}
	// Generic 0444 sysfs unlock -> write -> restore original permission.
	mv, err := strconv.ParseUint(origMode, 8, 32)
	if err != nil {
		return false
	}
	if err := os.Chmod(p, 0o644); err != nil {
		return false
	}
	werr := os.WriteFile(p, []byte(val+"\n"), 0o644)
	_ = os.Chmod(p, os.FileMode(mv))
	if werr != nil {
		pmLogE(fmt.Sprintf("unlock_write_fail: path=%s mode=%s err=%v", p, origMode, werr))
		return false
	}
	pmLogD(fmt.Sprintf("unlock_write_ok: path=%s restored_mode=%s", p, origMode))
	return true
}

func cleanBootMinFreq(pol string) string {
	const (
		p0Cap int64 = 1152000
		p0Def       = "556800"
		p6Cap int64 = 1401600
		p6Def       = "1017600"
	)
	capV, defV := p0Cap, p0Def
	if pol == "policy6" {
		capV, defV = p6Cap, p6Def
	}
	if b := readTrimSpace("/dev/.pianomax-boot-min/" + pol); isDigits(b) {
		if bv, ok := parseInt(b); ok && bv > 0 && bv <= capV {
			return b
		}
	}
	return defV
}

func pmRemember(p string) bool {
	if !(strings.HasPrefix(p, "/sys/") || strings.HasPrefix(p, "/proc/sys/") ||
		strings.HasPrefix(p, "/dev/cpuctl/") || strings.HasPrefix(p, "/dev/cpuset/")) {
		return false
	}
	saved := PMSaved + p
	if fileNonEmpty(saved) {
		return true
	}
	orig, ok := readTrim(p)
	if !ok || orig == "" {
		return false
	}
	if strings.HasPrefix(p, CFG+"/policy") && strings.HasSuffix(p, "/scaling_max_freq") {
		hwPath := filepath.Join(filepath.Dir(p), "cpuinfo_max_freq")
		if hwStr, ok2 := readTrim(hwPath); ok2 {
			hw, hok := parseInt(hwStr)
			ov, ook := parseInt(orig)
			if hok && ook && ov < hw {
				orig = hwStr
			}
		}
	}
	if p == CFG+"/policy0/scaling_min_freq" {
		if ov, ook := parseInt(orig); ook && ov > 1152000 {
			orig = cleanBootMinFreq("policy0")
		}
	} else if p == CFG+"/policy6/scaling_min_freq" {
		if ov, ook := parseInt(orig); ook && ov > 1401600 {
			orig = cleanBootMinFreq("policy6")
		}
	}
	if err := os.MkdirAll(filepath.Dir(saved), 0o700); err != nil {
		return false
	}
	_ = os.Chmod(PMSaved, 0o700)
	return os.WriteFile(saved, []byte(orig+"\n"), 0o600) == nil
}

func pmWr(p, val string) bool {
	if !fileExists(p) {
		pmFails++
		pmLogE("wr_miss: node absent " + p)
		return false
	}
	if cur, ok := readTrim(p); ok && cur == val {
		return true
	}
	if pmRemember(p) && pmWriteNode(p, val) {
		return true
	}
	pmFails++
	pmLogE(fmt.Sprintf("wr_fail: kernel refused %s value=%s", p, val))
	return false
}

// Only the last apply is retained. Do not write per-node diagnostics on the hot path.
var skipRows []string

func recordSkip(reason, node string, count int) {
	pmSkips += count
	if len(skipRows) < 128 {
		skipRows = append(skipRows, fmt.Sprintf("%d %s %s", count, reason, node))
	}
}

func pmWrOpt(p, val string) bool {
	if !fileExists(p) {
		recordSkip("absent", p, 1)
		return true
	}
	if pmSkipHas(p) {
		recordSkip("cached", p, 1)
		return true
	}
	if cur, ok := readTrim(p); ok {
		if isCPUVote(p) {
			cur = strings.TrimSpace(cur)
			if filepath.Base(p) == "cpu_max_freq" {
				cur = strings.ReplaceAll(cur, ":2147483647", ":4294967295")
			}
		}
		if cur == val {
			return true
		}
	}
	had := fileNonEmpty(PMSaved + p)
	if pmRemember(p) && pmWriteNode(p, val) {
		return true
	}
	if !had {
		_ = os.Remove(PMSaved + p)
	}
	pmSkipAdd(p)
	recordSkip("write", p, 1)
	pmLogD(fmt.Sprintf("wr_opt: skipped %s value=%s", p, val))
	return true
}

func pmPinOpt(p, val string) bool {
	if strings.HasPrefix(p, "/proc/sys/") {
		return pmWrOpt(p, val)
	}
	if !fileExists(p) {
		recordSkip("absent", p, 1)
		return true
	}
	if pmSkipHas(p) {
		recordSkip("cached", p, 1)
		return true
	}
	had := fileNonEmpty(PMSaved + p)
	mf := PMSaved + "/modes" + p
	hadM := fileNonEmpty(mf)
	if hadM {
		if cur, ok := readTrim(p); ok && snapMatches(isCPUVote(p), cur, val) {
			if m, ok2 := statModeOctal(p); ok2 && m == "444" {
				return true
			}
		}
	}
	if !pmRemember(p) {
		recordSkip("snapshot", p, 1)
		return true
	}
	origMode := ""
	if !hadM {
		m, ok := statModeOctal(p)
		if !ok || !isDigits(m) {
			if !had {
				_ = os.Remove(PMSaved + p)
			}
			recordSkip("mode", p, 1)
			pmLogW("pin_opt: no permission snapshot for " + p)
			return true
		}
		origMode = m
		if err := os.MkdirAll(filepath.Dir(mf), 0o700); err != nil || os.WriteFile(mf, []byte(origMode+"\n"), 0o600) != nil {
			if !had {
				_ = os.Remove(PMSaved + p)
			}
			recordSkip("mode", p, 1)
			pmLogW("pin_opt: no permission snapshot for " + p)
			return true
		}
	}
	_ = os.Chmod(p, 0o644)
	if err := os.WriteFile(p, []byte(val+"\n"), 0o644); err == nil {
		_ = os.Chmod(p, 0o444)
		return true
	}
	if !hadM && origMode != "" {
		if mv, err := strconv.ParseUint(origMode, 8, 32); err == nil {
			_ = os.Chmod(p, os.FileMode(mv))
		}
		_ = os.Remove(mf)
	}
	if !had {
		_ = os.Remove(PMSaved + p)
	}
	pmSkipAdd(p)
	recordSkip("write", p, 1)
	pmLogD(fmt.Sprintf("pin_opt: skipped %s value=%s", p, val))
	return true
}

func pmWriteCapExact(p, val string, exact bool) bool {
	if !inRange(val, 1, 10000000) || !pmRemember(p) {
		return false
	}
	want, _ := parseInt(val)
	capOK := func(gotS string, ok bool) bool {
		if !ok || !inRange(gotS, 1, 10000000) {
			return false
		}
		got, _ := parseInt(gotS)
		if exact {
			return got == want
		}
		return got <= want
	}
	if cur, ok := readTrim(p); ok && cur == val {
		return true
	}
	if !pmWriteNode(p, val) {
		return false
	}
	got, ok := readTrim(p)
	if capOK(got, ok) {
		return true
	}
	// Short bounded retry: if scaling_min_freq was temporarily holding max above want,
	// drop min_freq to clean boot min first and rewrite max_freq.
	polDir := filepath.Dir(p)
	minP := filepath.Join(polDir, "scaling_min_freq")
	pol := filepath.Base(polDir)
	for i := 1; i <= 8; i++ {
		time.Sleep(15 * time.Millisecond)
		if c, okC := readTrim(p); capOK(c, okC) {
			pmLogN(fmt.Sprintf("cap_settled: %s want=%s got=%s retry=%d", p, val, c, i))
			return true
		}
		if curMinS, okM := readTrim(minP); okM {
			if curMin, okMI := parseInt(curMinS); okMI && curMin > want {
				tMin := cleanBootMinFreq(pol)
				if tmv, okT := parseInt(tMin); okT && tmv > want {
					tMin = val
				}
				_ = pmWriteNode(minP, tMin)
			}
		}
		_ = pmWriteNode(p, val)
		if c, okC := readTrim(p); capOK(c, okC) {
			pmLogN(fmt.Sprintf("cap_retry_ok: %s want=%s got=%s retry=%d", p, val, c, i))
			return true
		}
	}
	got, _ = readTrim(p)
	pmLogE(fmt.Sprintf("cap_verify_fail: %s want=%s got=%s exact=%t", p, val, got, exact))
	return false
}

func pmWriteCap(p, val string) bool {
	return pmWriteCapExact(p, val, false)
}

func pmRestoreCap(p string) bool {
	saved := PMSaved + p
	if !fileNonEmpty(saved) {
		return true
	}
	base, ok := readTrim(saved)
	if !ok || !inRange(base, 1, 10000000) {
		return false
	}
	baseInt, _ := parseInt(base)
	hi := baseInt
	if hwStr, ok2 := readTrim(filepath.Join(filepath.Dir(p), "cpuinfo_max_freq")); ok2 {
		if hw, hok := parseInt(hwStr); hok && hw > hi {
			hi = hw
		}
	}
	if !pmWriteNode(p, base) {
		return false
	}
	got, ok := readTrim(p)
	if ok && inRange(got, 1, hi) {
		_ = os.Remove(saved)
		return true
	}
	return false
}

func pmSettingsGet(ns, key string) (string, bool) {
	out, err := runCmd(2*time.Second, "cmd", "settings", "get", ns, key)
	if err != nil {
		out, err = runCmd(2*time.Second, "settings", "get", ns, key)
		if err != nil {
			return "", false
		}
	}
	return out, true
}

func pmSettingsPut(ns, key, val string) bool {
	if _, err := runCmd(2*time.Second, "cmd", "settings", "put", ns, key, val); err == nil {
		return true
	}
	_, err := runCmd(2*time.Second, "settings", "put", ns, key, val)
	return err == nil
}

func pmSettingsDel(ns, key string) bool {
	if _, err := runCmd(2*time.Second, "cmd", "settings", "delete", ns, key); err == nil {
		return true
	}
	_, err := runCmd(2*time.Second, "settings", "delete", ns, key)
	return err == nil
}

func pmSetting(ns, key, val string) bool {
	save := filepath.Join(PMPersist, ns+"."+key)
	cur, ok := pmSettingsGet(ns, key)
	if !ok {
		return false
	}
	if !fileNonEmpty(save) {
		if cur == "" {
			return false
		}
		if err := os.MkdirAll(PMPersist, 0o700); err != nil {
			return false
		}
		if err := writeAtomic(save, cur); err != nil {
			return false
		}
	}
	if cur == val {
		return true
	}
	if !pmSettingsPut(ns, key, val) {
		return false
	}
	got, ok := pmSettingsGet(ns, key)
	return ok && got == val
}

func pmRestoreSettings() bool {
	okAll := true
	// The uninstall worker rechecks these values after Android has restarted.
	retire := func(path string) {
		if !fileExists(filepath.Join(PMDir, "remove")) {
			_ = os.Remove(path)
		}
	}
	ents, err := os.ReadDir(PMPersist)
	if err != nil {
		return true
	}
	for _, e := range ents {
		name := e.Name()
		if !strings.HasPrefix(name, "secure.") && !strings.HasPrefix(name, "global.") && !strings.HasPrefix(name, "system.") {
			continue
		}
		save := filepath.Join(PMPersist, name)
		if !fileNonEmpty(save) {
			continue
		}
		dot := strings.IndexByte(name, '.')
		ns, key := name[:dot], name[dot+1:]
		val, ok := readTrim(save)
		if !ok {
			pmFails++
			okAll = false
			continue
		}
		cur, _ := pmSettingsGet(ns, key)
		if cur == val {
			retire(save)
			continue
		}
		if val == "null" {
			pmSettingsDel(ns, key)
		} else {
			pmSettingsPut(ns, key, val)
		}
		got, _ := pmSettingsGet(ns, key)
		if got == val {
			retire(save)
		} else {
			pmLogE(fmt.Sprintf("setting_restore_fail: ns=%s key=%s want=%s got=%s", ns, key, val, got))
			pmFails++
			okAll = false
		}
	}
	return okAll
}

func pmGuardPid() string {
	p := readTrimSpace(filepath.Join(PMDir, ".guard_lock", "pid"))
	if !isDigits(p) || !dirExists("/proc/"+p) {
		return ""
	}
	b, err := os.ReadFile("/proc/" + p + "/cmdline")
	if err != nil {
		return ""
	}
	if !bytes.Contains(b, []byte(PMDir+"/guard.sh")) {
		return ""
	}
	return p
}

func pmHeartbeatFresh() bool {
	now, ok := uptimeSec()
	if !ok {
		return false
	}
	raw := readTrimSpace(PMHeartbeat)
	if raw == "" && PMRunDir != PMDir {
		raw = readTrimSpace(filepath.Join(PMDir, ".heartbeat"))
	}
	beat, ok2 := parseInt(raw)
	return ok2 && now >= beat && (now-beat) <= 15
}

func pmGuardHealthy() bool {
	return pmGuardPid() != "" && pmHeartbeatFresh()
}

func pmGuardUp() bool {
	return !fileExists(filepath.Join(PMDir, "remove")) &&
		!fileExists(filepath.Join(PMDir, "disable")) &&
		!fileExists(PMOff)
}

func pmGuardStart() bool {
	if !pmGuardUp() {
		return false
	}
	if pmGuardPid() != "" {
		if pmGuardHealthy() {
			return true
		}
		if !pmGuardStop() {
			return false
		}
	}
	devNull, _ := os.OpenFile("/dev/null", os.O_RDWR, 0)
	cmd := exec.Command("sh", filepath.Join(PMDir, "guard.sh"))
	cmd.Stdin = devNull
	cmd.Stdout = devNull
	cmd.Stderr = devNull
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	err := cmd.Start()
	if devNull != nil {
		_ = devNull.Close()
	}
	if err != nil {
		pmLogE("guard_start: FAILED")
		return false
	}
	go func() { _ = cmd.Wait() }()
	for i := 0; i < 20; i++ {
		time.Sleep(100 * time.Millisecond)
		if gp := pmGuardPid(); gp != "" {
			pmLogN("guard_start: ok pid=" + gp)
			return true
		}
	}
	pmLogE("guard_start: FAILED")
	return false
}

func pmGuardStop() bool {
	gp := pmGuardPid()
	if gp == "" {
		return true
	}
	pid, err := strconv.Atoi(gp)
	if err == nil {
		_ = syscall.Kill(pid, syscall.SIGTERM)
	}
	for i := 0; i < 55; i++ {
		if pmGuardPid() != gp {
			return true
		}
		time.Sleep(100 * time.Millisecond)
	}
	return false
}

func pmIsSvcRunning(svc string) bool {
	return getProp("init.svc."+svc) == "running"
}

func pmStartSvc(svc string) bool {
	_, err := runCmd(2*time.Second, "start", svc)
	return err == nil
}

func pmStopSvc(svc string) bool {
	_, err := runCmd(2*time.Second, "stop", svc)
	return err == nil
}

func pmSetProp(k, v string) bool {
	_, err := runCmd(2*time.Second, "setprop", k, v)
	return err == nil
}

func coolerLockOn() bool {
	return readTrimSpace(PMProfile) == "狂暴" && readTrimSpace(PMCoolerLock) == "1"
}
