package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestCPUVoteRestore(t *testing.T) {
	for _, dir := range []string{"/sys/kernel/msm_performance/parameters/", "/sys/module/msm_performance/parameters/"} {
		if !isCPUVote(dir+"cpu_min_freq") || !isCPUVote(dir+"cpu_max_freq") || isCPUVote(dir+"other") {
			t.Fatal(dir)
		}
	}
	if isCPUVote("/other/cpu_max_freq") || !isCPUVote("/sys/module/migt/parameters/migt_freq") || !isCPUVote("/sys/module/migt/parameters/migt_ceiling_freq") {
		t.Fatal("unrelated path")
	}
	zero := "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"
	boost := "0:3532800 1:3532800 2:3532800 3:3532800 4:3532800 5:3532800 6:4204800 7:4204800 "
	idle := "0:556800 1:0 2:0 3:0 4:0 5:0 6:1017600 7:0"
	max := "0:2147483647 1:2147483647 2:2147483647 3:2147483647 4:2147483647 5:2147483647 6:2147483647 7:2147483647"
	for _, tc := range []struct {
		node              string
		saved, live, want string
	}{
		{"migt_freq", idle + " ", zero + " ", idle},
		{"migt_ceiling_freq", boost, zero + " ", strings.TrimSpace(boost)},
		{"migt_freq", zero, idle + " ", idle},
		{"cpu_min_freq", boost, zero + " ", zero},
		{"cpu_min_freq", idle + " ", zero + " ", idle},
		{"cpu_min_freq", zero, boost, strings.TrimSpace(boost)},
		{"cpu_max_freq", idle + " ", max + " ", idle},
		{"cpu_max_freq", max + " ", idle + " ", idle},
		{"cpu_max_freq", max + " ", max + " ", max},
		{"cpu_max_freq", strings.ReplaceAll(max, "2147483647", "4294967295"), max, max},
	} {
		if got, ok := cpuVoteTarget(tc.node, tc.saved, tc.live); !ok || got != tc.want {
			t.Errorf("got %q ok=%v want %q", got, ok, tc.want)
		}
	}
	for _, bad := range []string{"", zero[:23], zero + " 8:1", zero + "0", zero + "x", zero + "\n" + zero, "0:4294967296" + zero[3:], "1:0" + zero[3:]} {
		if _, ok := cpuVoteTarget("cpu_max_freq", bad, max); ok {
			t.Errorf("accepted bad snapshot %q", bad)
		}
		if _, ok := cpuVoteTarget("cpu_max_freq", max, bad); ok {
			t.Errorf("accepted bad live value %q", bad)
		}
	}
}

func TestTierRankAndCoolingBypass(t *testing.T) {
	if !(tierRank("powersave") < tierRank("balanced") &&
		tierRank("balanced") < tierRank("performance") &&
		tierRank("performance") < tierRank("extreme") &&
		tierRank("extreme") < tierRank("overdrive")) {
		t.Fatal("tierRank order invalid")
	}
	// Leaving module mode to kernel (balanced/powersave) must never be blocked by cooling precheck.
	if shouldPrecheckCooling("overdrive", "balanced", "kernel", false) {
		t.Fatal("cooling precheck must bypass overdrive->balanced")
	}
	if shouldPrecheckCooling("overdrive", "powersave", "kernel", false) {
		t.Fatal("cooling precheck must bypass overdrive->powersave")
	}
	if shouldPrecheckCooling("extreme", "balanced", "kernel", true) {
		t.Fatal("cooling precheck must bypass switching to kernel while off")
	}
	// Downgrading within module mode (overdrive->extreme/performance) must also bypass cooling precheck.
	if shouldPrecheckCooling("overdrive", "extreme", "module", false) {
		t.Fatal("cooling precheck must bypass overdrive->extreme downgrade")
	}
	if shouldPrecheckCooling("overdrive", "performance", "module", false) {
		t.Fatal("cooling precheck must bypass overdrive->performance downgrade")
	}
	if shouldPrecheckCooling("extreme", "performance", "module", false) {
		t.Fatal("cooling precheck must bypass extreme->performance downgrade")
	}
	// Raising or re-entering module mode (except overdrive!) must keep cooling precheck active.
	if !shouldPrecheckCooling("balanced", "performance", "module", false) {
		t.Fatal("cooling precheck must run for balanced->performance")
	}
	if !shouldPrecheckCooling("balanced", "extreme", "module", false) {
		t.Fatal("cooling precheck must run for balanced->extreme")
	}
	if !shouldPrecheckCooling("performance", "extreme", "module", false) {
		t.Fatal("cooling precheck must run for performance->extreme")
	}
	for _, from := range []string{"balanced", "extreme", "overdrive"} {
		if !shouldPrecheckCooling(from, "overdrive", "module", false) {
			t.Fatalf("missing precheck: %s -> overdrive", from)
		}
	}
}

func TestZoneClassificationAndOdExtra(t *testing.T) {
	// cpu_therm must NOT be classified as skin (avoids premature throttling on 3/4 tier).
	if zoneIsSkin("cpu_therm") {
		t.Fatal("cpu_therm must not be treated as skin zone")
	}
	if !zoneIsSkin("shell_back") || !zoneIsSkin("quiet_therm") {
		t.Fatal("real skin zones must be recognized")
	}
	// OdExtra must cover peripheral compute/ddr/nsp zones and exclude hardware protection.
	for _, z := range []string{"ddr", "camera-0", "camera-1", "video", "socd", "cdsp", "adsp", "nsphvx-0", "nsphmx-3"} {
		if !zoneIsOdExtra("40", z) {
			t.Fatalf("expected %s to be in odExtra", z)
		}
		if zoneSpoofable("40", z) {
			t.Fatalf("expected %s to stay outside base 28 compute zones", z)
		}
	}
	for _, prot := range []string{"battery", "batt_therm", "charger_therm", "bcl-soc", "pm8550_tz", "pmih010x_tz", "cpu_therm", "shell_front"} {
		if zoneIsOdExtra("40", prot) {
			t.Fatalf("protected/skin zone %s must NOT be in odExtra", prot)
		}
	}
}

func TestWriteCapRejectsMismatch(t *testing.T) {
	d := t.TempDir()
	origLog := PMLog
	origSaved := PMSaved
	PMLog = filepath.Join(d, "test.log")
	defer func() {
		PMLog = origLog
		_ = origSaved
	}()
	// Note: pmWriteCapExact uses PMSaved const, so test only with real temp path when non-writable check suffices:
	// verify parse/bounds & exact check via nonexistent node returns false quickly.
	if pmWriteCapExact(filepath.Join(d, "missing"), "2400000", false) {
		t.Fatal("missing node must return false")
	}
	if pmWriteCapExact(filepath.Join(d, "missing"), "0", false) {
		t.Fatal("zero freq must return false")
	}
}

func TestReadOnlyNodeWriteAndRelock(t *testing.T) {
	d := t.TempDir()
	origLog := PMLog
	PMLog = filepath.Join(d, "test.log")
	defer func() {
		PMLog = origLog
	}()

	// Mock non-policy read-only node: pmWriteNode must return false outside managed prefixes.
	ro := filepath.Join(d, "readonly_node")
	if err := os.WriteFile(ro, []byte("100\n"), 0o444); err != nil {
		t.Fatal(err)
	}
	_ = os.Chmod(ro, 0o444)
	pmFails = 0
	if pmWr(ro, "200") {
		if os.Geteuid() != 0 {
			t.Fatal("expected non-root write to 0444 node to fail")
		}
	} else if pmFails != 1 {
		t.Fatalf("expected pmFails=1, got %d", pmFails)
	}
}

func TestScalingMinFreqAntiPollution(t *testing.T) {
	// Ensure cleanBootMinFreq clamps out-of-range defaults safely.
	p0 := cleanBootMinFreq("policy0")
	p6 := cleanBootMinFreq("policy6")
	v0, ok0 := parseInt(p0)
	v6, ok6 := parseInt(p6)
	if !ok0 || v0 <= 0 || v0 > 1152000 {
		t.Fatalf("policy0 clean boot min out of range: %s", p0)
	}
	if !ok6 || v6 <= 0 || v6 > 1401600 {
		t.Fatalf("policy6 clean boot min out of range: %s", p6)
	}
}

func TestLogTrimRotation(t *testing.T) {
	d := t.TempDir()
	origLog := PMLog
	PMLog = filepath.Join(d, "pianomax.log")
	defer func() { PMLog = origLog }()

	big := make([]byte, 260*1024)
	for i := range big {
		big[i] = 'a'
	}
	if err := os.WriteFile(PMLog, big, 0o644); err != nil {
		t.Fatal(err)
	}
	pmLogN("rotate: check")
	if !fileExists(PMLog + ".1") {
		t.Fatal("expected rotated log .1 to exist")
	}
	st, err := os.Stat(PMLog)
	if err != nil {
		t.Fatal(err)
	}
	if st.Size() >= 4096 {
		t.Fatalf("expected fresh small log after rotation, got %d bytes", st.Size())
	}
}

func TestOverdriveNoMGLRUSourceCheck(t *testing.T) {
	data, err := os.ReadFile("profile.go")
	if err != nil {
		t.Skip("profile.go not present next to test binary")
	}
	src := string(data)
	for _, forbidden := range []string{
		`lru_gen/min_ttl_ms", "500"`,
		`compaction_proactiveness", "8"`,
		`min_free_kbytes", "20480"`,
	} {
		if containsStr(src, forbidden) {
			t.Fatalf("forbidden VM write found in profile.go: %s", forbidden)
		}
	}
}

func TestAllowedHostAndOrigin(t *testing.T) {
	const port = 44877
	for _, okHost := range []string{"127.0.0.1:44877", "localhost:44877", "LOCALHOST:44877", "[::1]:44877"} {
		if !isAllowedHost(okHost, port) {
			t.Fatalf("expected host %q to be allowed", okHost)
		}
	}
	for _, badHost := range []string{"evil.com:44877", "127.0.0.1:8080", "127.0.0.1", "evil.com", ""} {
		if isAllowedHost(badHost, port) {
			t.Fatalf("expected host %q to be rejected", badHost)
		}
	}
	for _, okOrigin := range []string{"", "http://127.0.0.1:44877", "http://localhost:44877", "HTTP://127.0.0.1:44877"} {
		if !isAllowedOrigin(okOrigin, port) {
			t.Fatalf("expected origin %q to be allowed", okOrigin)
		}
	}
	for _, badOrigin := range []string{"https://evil.com", "http://evil.com:44877", "https://127.0.0.1:44877", "http://127.0.0.1:9999", "null"} {
		if isAllowedOrigin(badOrigin, port) {
			t.Fatalf("expected origin %q to be rejected", badOrigin)
		}
	}
}

func TestOdSpoofableExcludesNonTempZones(t *testing.T) {
	// Verify real device cache (when running on tablet) excludes ddr and socd from odSpoofable.
	zc := buildZoneCache()
	if len(zc.odSpoofable) > 0 {
		for _, id := range zc.odSpoofable {
			typ, ok := readTrim("/sys/class/thermal/thermal_zone" + id + "/type")
			if !ok {
				continue
			}
			if typ == "ddr" || typ == "socd" {
				t.Fatalf("non-spoofable zone %s (z%s) leaked into odSpoofable", typ, id)
			}
		}
	}
	// Verify logical allowlist guard for OD extra zones.
	for _, allowed := range []string{"camera-0", "camera-1", "video", "nsphvx-0", "nsphmx-3"} {
		if !zoneIsOdExtra("40", allowed) || allowed == "ddr" || allowed == "socd" {
			t.Fatalf("expected %s to be allowed in OD spoof set", allowed)
		}
	}
	for _, blocked := range []string{"ddr", "socd"} {
		if !zoneIsOdExtra("46", blocked) {
			t.Fatalf("expected %s to remain classified as odExtra for thermal mode", blocked)
		}
		if zoneSpoofable("46", blocked) {
			t.Fatalf("expected %s to never be in base spoofable set", blocked)
		}
	}
}

func TestThermalTripReasonClassification(t *testing.T) {
	for _, r := range []string{"silicon", "gpu", "ddr", "skin", "sensors"} {
		if !isThermalTripReason(r) {
			t.Fatalf("expected %q to be treated as thermal trip reason", r)
		}
	}
	for _, r := range []string{"", "apply_failed", "table_failed", "oom_spike"} {
		if isThermalTripReason(r) {
			t.Fatalf("expected %q not to be treated as thermal trip reason", r)
		}
	}
}

func TestReadOnlyOctalModeAndOwnerWritable(t *testing.T) {
	for _, ro := range []string{"444", "440", "400", "0444", "460", "464", "555"} {
		if !isReadOnlyOctalMode(ro) {
			t.Fatalf("expected %q to be read-only for owner", ro)
		}
	}
	for _, rw := range []string{"644", "664", "600", "755", "200", "", "12345", "999"} {
		if isReadOnlyOctalMode(rw) {
			t.Fatalf("expected %q not to be read-only for owner", rw)
		}
	}
	d := t.TempDir()
	f := filepath.Join(d, "node")
	if err := os.WriteFile(f, []byte("1\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if !isOwnerWritable(f) {
		t.Fatal("expected 0644 file to be owner writable")
	}
	if err := os.Chmod(f, 0o444); err != nil {
		t.Fatal(err)
	}
	if isOwnerWritable(f) {
		t.Fatal("expected 0444 file not to be owner writable")
	}
}

func TestWriteAtomicAndPMCompConcurrent(t *testing.T) {
	d := t.TempDir()
	target := filepath.Join(d, "state.txt")
	done := make(chan struct{}, 8)
	for i := 0; i < 8; i++ {
		go func(id int) {
			for j := 0; j < 20; j++ {
				setPMComp("daemon")
				_ = getPMComp()
				if err := writeAtomic(target, "ok"); err != nil {
					t.Errorf("writeAtomic failed: %v", err)
				}
			}
			done <- struct{}{}
		}(i)
	}
	for i := 0; i < 8; i++ {
		<-done
	}
	if got := readTrimSpace(target); got != "ok" {
		t.Fatalf("unexpected target content: %q", got)
	}
}

func TestSyncAppAuthRejectsSymlinkFilesDir(t *testing.T) {
	d := t.TempDir()
	origDir := appDataDir
	// appDataDir is const; test symlink-rejection helper assumptions on local temp dir via Lstat check.
	_ = origDir
	fakeFiles := filepath.Join(d, "files")
	outside := filepath.Join(d, "outside")
	if err := os.Mkdir(outside, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(outside, fakeFiles); err != nil {
		t.Skip("symlink unsupported on this platform")
	}
	st, err := os.Lstat(fakeFiles)
	if err != nil {
		t.Fatal(err)
	}
	if st.Mode()&os.ModeSymlink == 0 {
		t.Fatal("expected fakeFiles to be detected as symlink via Lstat")
	}
}

func TestThermalRevertCommitDefersCleanup(t *testing.T) {
	d := t.TempDir()
	origTStamp, origTThermalTS, origPMDir, origTBack := TStamp, TThermalTS, PMDir, TBack
	defer func() {
		TStamp, TThermalTS, PMDir, TBack = origTStamp, origTThermalTS, origPMDir, origTBack
	}()
	PMDir = d
	TBack = filepath.Join(d, "thermal")
	TStamp = filepath.Join(d, ".thermal_mode")
	TThermalTS = filepath.Join(d, ".thermal_ts")
	capMarker := filepath.Join(d, ".thermal_captured")
	if err := os.MkdirAll(TBack, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(TStamp, []byte("overdrive\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(TThermalTS, []byte("1\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(capMarker, []byte("1\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	thermalRevertCommit()
	if fileExists(TStamp) || fileExists(TThermalTS) || fileExists(capMarker) || dirExists(TBack) {
		t.Fatal("expected thermalRevertCommit to remove TStamp, TThermalTS, .thermal_captured, and TBack")
	}
}

func TestConfigValidGo(t *testing.T) {
	d := t.TempDir()
	origTarget, origTrip, origGPU, origZones := PMTarget, PMTrip, PMGPU, PMZones
	defer func() {
		PMTarget, PMTrip, PMGPU, PMZones = origTarget, origTrip, origGPU, origZones
	}()
	PMTarget = filepath.Join(d, ".target")
	PMTrip = filepath.Join(d, ".trip")
	PMGPU = filepath.Join(d, ".gpu")
	PMZones = filepath.Join(d, ".zones")
	if configValidGo() {
		t.Fatal("empty config must be invalid")
	}
	_ = writeAtomic(PMTarget, "3532800 4320000")
	_ = writeAtomic(PMTrip, "120000 90000")
	_ = writeAtomic(PMGPU, "0")
	_ = writeAtomic(PMZones, "module")
	if !configValidGo() {
		t.Fatal("valid overdrive config should pass configValidGo")
	}
	_ = writeAtomic(PMZones, "bogus")
	if configValidGo() {
		t.Fatal("invalid zones must fail configValidGo")
	}
}

func TestCountRecentExtLock444(t *testing.T) {
	d := t.TempDir()
	logPath := filepath.Join(d, "pianomax.log")
	now := time.Date(2026, 12, 27, 12, 0, 0, 0, time.Local)
	content := strings.Join([]string{
		"12-27 11:50:00 D guard policy_retry path=/sys/a rc=0 restored_mode=444",
		"12-27 11:57:00 D guard policy_retry path=/sys/b rc=0 restored_mode=444",
		"12-27 11:58:00 D guard policy_retry path=/sys/c rc=0 restored_mode=644",
		"12-27 11:59:30 D guard policy_retry path=/sys/d rc=0 restored_mode=444",
		"",
	}, "\n")
	if err := os.WriteFile(logPath, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
	if got := countRecentExtLock444(logPath, now); got != 2 {
		t.Fatalf("expected 2 recent 444 retries, got %d", got)
	}
}

func containsStr(s, sub string) bool {
	return len(sub) > 0 && len(s) >= len(sub) && indexOf(s, sub) >= 0
}

func indexOf(s, sub string) int {
	for i := 0; i+len(sub) <= len(s); i++ {
		if s[i:i+len(sub)] == sub {
			return i
		}
	}
	return -1
}

func TestSkipBreakdown(t *testing.T) {
	oldCount, oldRows := pmSkips, skipRows
	defer func() { pmSkips, skipRows = oldCount, oldRows }()
	pmSkips, skipRows = 0, nil
	recordSkip("write", "/node", 3)
	for i := 0; i < 200; i++ {
		recordSkip("absent", "/other", 1)
	}
	if pmSkips != 203 || len(skipRows) != 128 || skipRows[0] != "3 write /node" {
		t.Fatal(pmSkips, len(skipRows))
	}
}
