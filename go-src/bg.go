package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

func bumpSwitchGen() string {
	cur, _ := parseInt(readTrimSpace(PMSwitchGen))
	next := cur + 1
	gs := strconv.FormatInt(next, 10)
	_ = writeAtomic(PMSwitchGen, gs)
	return gs
}

func currentSwitchGen() string {
	return readTrimSpace(PMSwitchGen)
}

func overlayFileCount() int {
	ents, err := os.ReadDir(TDir)
	if err != nil {
		return -1
	}
	n := 0
	for _, e := range ents {
		if !e.IsDir() {
			n++
		}
	}
	return n
}

func snapshotThermalState() (string, string) {
	dec := filepath.Join(TRoot, "decrypt.txt")
	beforeStat := ""
	if st, err := os.Stat(dec); err == nil {
		beforeStat = fmt.Sprintf("%d:%d", st.ModTime().UnixNano(), st.Size())
	}
	return beforeStat, firstPidByComm("mi_thermald")
}

func setBgsyncState(state string) {
	_ = writeAtomic(filepath.Join(PMDir, ".bgsync_state"), state)
}

func waitThermalReload(beforeStat, beforePID, purpose string, maxWait time.Duration, gen string) bool {
	dec := filepath.Join(TRoot, "decrypt.txt")
	start := time.Now()
	deadline := start.Add(maxWait)
	retried := false
	for time.Now().Before(deadline) {
		if purpose != "revert" && gen != "" && fileExists(PMOff) {
			pmLogD("verify: module turned off gen=" + gen + " purpose=" + purpose)
			return false
		}
		if gen != "" && currentSwitchGen() != gen {
			pmLogD("verify: superseded gen=" + gen + " purpose=" + purpose)
			return false
		}
		svcRunning := pmIsSvcRunning("mi_thermald")
		pidAfter := firstPidByComm("mi_thermald")
		afterStat := ""
		if st, err := os.Stat(dec); err == nil {
			afterStat = fmt.Sprintf("%d:%d", st.ModTime().UnixNano(), st.Size())
		}
		if fileNonEmpty(dec) && afterStat != "" && afterStat != beforeStat && svcRunning {
			pmLogN(fmt.Sprintf("verify: reload observed via=decrypt pid=%s->%s purpose=%s", beforePID, pidAfter, purpose))
			return true
		}
		if beforePID != "" && pidAfter != "" && pidAfter != beforePID && svcRunning {
			pmLogN(fmt.Sprintf("verify: reload observed via=pid pid=%s->%s purpose=%s", beforePID, pidAfter, purpose))
			return true
		}
		if purpose == "revert" && svcRunning && overlayFileCount() == 0 && (beforeStat == "" || afterStat != beforeStat) {
			pmLogN(fmt.Sprintf("verify: revert observed overlay=0 pid=%s->%s", beforePID, pidAfter))
			return true
		}
		if !retried && time.Since(start) >= 3*time.Second {
			retried = true
			pmLogW("verify: restart fallback stop/start mi_thermald purpose=" + purpose)
			pmStopSvc("mi_thermald")
			pmStartSvc("mi_thermald")
		}
		time.Sleep(40 * time.Millisecond)
	}
	pmLogE("verify: daemon reload unconfirmed purpose=" + purpose)
	return false
}

func stopBoostDaemons(presetKey string, nolimit bool) {
	// Keep vendor.perfservice & miuibooster alive by default for HyperOS frame/pipeline boost.
	list := []string{"perfd", "perfd.dyn", "qti-perfd", "perf-l2", "vendor.tcpdump"}
	if presetKey == "overdrive" && coolerLockOn() {
		list = append(list, "poweropt-service")
	}
	for _, svc := range list {
		if !pmIsSvcRunning(svc) {
			continue
		}
		_ = os.MkdirAll(PMSaved+"/services", 0o700)
		_ = os.WriteFile(PMSaved+"/services/"+svc, nil, 0o600)
		if pmStopSvc(svc) {
			pmLogN("boost: daemon " + svc + " stopped")
		}
	}
}

func restoreServices(onlyPoweropt bool) bool {
	sdir := PMSaved + "/services"
	ents, err := os.ReadDir(sdir)
	if err != nil {
		return true
	}
	okAll := true
	for _, e := range ents {
		svc := e.Name()
		if onlyPoweropt && svc != "poweropt-service" {
			continue
		}
		if pmStartSvc(svc) && os.Remove(filepath.Join(sdir, svc)) == nil {
			pmLogN("service_restored: " + svc)
		} else {
			pmLogE("restore_failed: service=" + svc)
			okAll = false
		}
	}
	return okAll
}

func tuneJoyoseSync() bool {
	want := readTrimSpace(PMJoyose)
	if want == "1" {
		out, err := runCmd(2*time.Second, "pm", "list", "packages", "-e", "--user", "0", "com.xiaomi.joyose")
		if err != nil || !strings.Contains(out, "package:com.xiaomi.joyose") {
			return true
		}
		_ = os.MkdirAll(PMPersist, 0o700)
		if os.WriteFile(filepath.Join(PMPersist, "joyose_disabled"), nil, 0o600) != nil {
			return false
		}
		_, _ = runCmd(2*time.Second, "am", "force-stop", "com.xiaomi.joyose")
		_, _ = runCmd(2*time.Second, "pm", "disable-user", "--user", "0", "com.xiaomi.joyose")
		out2, _ := runCmd(2*time.Second, "pm", "list", "packages", "-d", "--user", "0", "com.xiaomi.joyose")
		if strings.Contains(out2, "package:com.xiaomi.joyose") {
			pmLogN("joyose: disabled")
			return true
		}
		return false
	}
	return restoreJoyoseSync()
}

func restoreJoyoseSync() bool {
	flag := filepath.Join(PMPersist, "joyose_disabled")
	if !fileExists(flag) {
		return true
	}
	_, _ = runCmd(2*time.Second, "pm", "enable", "--user", "0", "com.xiaomi.joyose")
	out, _ := runCmd(2*time.Second, "pm", "list", "packages", "-e", "--user", "0", "com.xiaomi.joyose")
	if strings.Contains(out, "package:com.xiaomi.joyose") {
		_ = os.Remove(flag)
		pmLogN("joyose: re-enabled")
		return true
	}
	pmLogE("restore_failed: joyose not re-enabled")
	return false
}

func spawnBgSync(gen, action, beforeStat, beforePID string) {
	setBgsyncState("pending:" + gen)
	exe, err := os.Executable()
	if err != nil {
		setBgsyncState("unconfirmed:" + gen)
		return
	}
	devNull, _ := os.OpenFile("/dev/null", os.O_RDWR, 0)
	cmd := exec.Command(exe, "bg-sync", gen, action, beforeStat, beforePID)
	cmd.Stdin = devNull
	cmd.Stdout = devNull
	cmd.Stderr = devNull
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err == nil {
		go func() { _ = cmd.Wait() }()
	} else {
		setBgsyncState("unconfirmed:" + gen)
	}
	if devNull != nil {
		_ = devNull.Close()
	}
}

func runBgSync(gen, action, beforeStat, beforePID string) {
	setPMComp("bgsync")
	if currentSwitchGen() != gen {
		return
	}
	stillMine := func() bool { return currentSwitchGen() == gen && !fileExists(PMOff) }
	setBgsyncState("pending:" + gen)

	if beforeStat == "" && beforePID == "" {
		beforeStat, beforePID = snapshotThermalState()
	}

	confirmed := true
	switch action {
	case "enter-module":
		if stillMine() && pmLockWait(2*time.Second) {
			if stillMine() {
				pn := readTrimSpace(PMProfile)
				pk := profileNameToKey(pn)
				nl := readTrimSpace(PMNolimit) == "1"
				stopBoostDaemons(pk, nl)
				if !tuneJoyoseSync() {
					confirmed = false
				}
				if stillMine() {
					reqOK := true
					for _, s := range [][3]string{
						{"secure", "user_refresh_rate", "144"},
						{"secure", "miui_refresh_rate", "144"},
					} {
						if !stillMine() || fileExists(PMOff) {
							pmUnlock()
							return
						}
						if !pmSetting(s[0], s[1], s[2]) {
							reqOK = false
							confirmed = false
							pmLogW("settings: not verified " + s[1])
						}
					}
					for _, s := range [][3]string{
						{"secure", "speed_mode_enable", "1"},
						{"system", "peak_refresh_rate", "144.0"},
						{"system", "min_refresh_rate", "60.0"},
					} {
						if !stillMine() || fileExists(PMOff) {
							pmUnlock()
							return
						}
						if !pmSetting(s[0], s[1], s[2]) {
							pmLogD("settings: optional skipped " + s[1])
						}
					}
					if reqOK && stillMine() {
						_ = writeAtomic(filepath.Join(PMDir, ".refresh_cache"), "144")
					}
				}
			}
			pmUnlock()
		} else if stillMine() {
			confirmed = false
			pmLogW("bgsync: lock busy during enter-module settings")
		}
		if stillMine() {
			if !waitThermalReload(beforeStat, beforePID, "swap", 6*time.Second, gen) {
				confirmed = false
			}
		}
		// Re-pin CPU/GPU quickly under batch lock if thermald reload clobbered anything.
		if stillMine() && pmLockWait(800*time.Millisecond) {
			pmPolicyBatchBegin()
			if curK := profileNameToKey(readTrimSpace(PMProfile)); stillMine() &&
				(curK == "performance" || curK == "extreme" || curK == "overdrive") &&
				readTrimSpace(PMZones) == "module" {
				p := loadPreset(curK)
				if p.key != "" {
					c0 := snapCPU("policy0", p.c0)
					c6 := snapCPU("policy6", p.c6)
					if tf := strings.Fields(readTrimSpace(PMTarget)); len(tf) == 2 {
						if _, ok0 := parseInt(tf[0]); ok0 {
							if _, ok1 := parseInt(tf[1]); ok1 {
								c0 = snapCPU("policy0", tf[0])
								c6 = snapCPU("policy6", tf[1])
							}
						}
					}
					if !pmWriteCapExact(CFG+"/policy0/scaling_max_freq", c0, true) ||
						!pmWriteCapExact(CFG+"/policy6/scaling_max_freq", c6, true) {
						confirmed = false
					}
					wantGPU := readTrimSpace(PMGPU)
					if !inRange(wantGPU, 0, 12) {
						wantGPU = p.gpu
					}
					if curK == "overdrive" && coolerLockOn() {
						_ = pmWriteNode(CFG+"/policy0/scaling_min_freq", c0)
						_ = pmWriteNode(CFG+"/policy6/scaling_min_freq", c6)
						if dirExists(GPU) {
							gpuClearLatch()
							_ = pmWriteNode(GPU+"/max_pwrlevel", wantGPU)
							_ = pmWriteNode(GPU+"/min_pwrlevel", wantGPU)
						}
					} else {
						m0, m6 := "", ""
						if mf := strings.Fields(readTrimSpace(PMMinTarget)); len(mf) == 2 {
							if _, ok0 := parseInt(mf[0]); ok0 {
								if _, ok1 := parseInt(mf[1]); ok1 {
									m0, m6 = mf[0], mf[1]
								}
							}
						}
						if curK == "overdrive" || curK == "extreme" {
							if m0 == "" {
								m0, m6 = "1152000", "1401600"
							}
							_ = pmWriteNode(CFG+"/policy0/scaling_min_freq", m0)
							_ = pmWriteNode(CFG+"/policy6/scaling_min_freq", m6)
							if dirExists(GPU) {
								gpuClearLatch()
								wantGPUI, _ := parseInt(wantGPU)
								curMin, okM := parseInt(readTrimSpace(GPU + "/min_pwrlevel"))
								if okM && curMin < wantGPUI {
									_ = pmWriteNode(GPU+"/min_pwrlevel", "12")
									_ = pmWriteNode(GPU+"/max_pwrlevel", wantGPU)
								} else {
									_ = pmWriteNode(GPU+"/max_pwrlevel", wantGPU)
									_ = pmWriteNode(GPU+"/min_pwrlevel", "12")
								}
							}
						} else if curK == "performance" {
							if m0 == "" {
								m0, m6 = "748800", "1017600"
							}
							_ = pmWriteNode(CFG+"/policy0/scaling_min_freq", m0)
							_ = pmWriteNode(CFG+"/policy6/scaling_min_freq", m6)
						}
					}
				}
			}
			pmPolicyBatchEnd()
			pmUnlock()
		}

	case "leave-module":
		if stillMine() && pmLockWait(2*time.Second) {
			if stillMine() {
				if !restoreServices(false) {
					confirmed = false
				}
			}
			if stillMine() {
				if !restoreJoyoseSync() {
					confirmed = false
				}
			}
			if stillMine() {
				if !pmRestoreSettings() {
					confirmed = false
				}
				_ = os.Remove(filepath.Join(PMDir, ".refresh_cache"))
			}
			pmUnlock()
		} else if stillMine() {
			pmLogE("bgsync: lock busy during leave-module")
			confirmed = false
		}
		if stillMine() {
			if waitThermalReload(beforeStat, beforePID, "revert", 6*time.Second, gen) {
				if stillMine() && pmLockWait(1500*time.Millisecond) {
					if stillMine() {
						thermalRevertCommit()
					}
					pmUnlock()
				}
			} else {
				confirmed = false
			}
		}
		if stillMine() && !confirmed {
			_ = os.WriteFile(filepath.Join(PMDir, ".restore_pending"), nil, 0o600)
			pmLogE("bgsync: leave-module incomplete, marked .restore_pending")
		}

	case "enter-overdrive":
		if stillMine() && pmLockWait(2*time.Second) {
			if stillMine() {
				stopBoostDaemons("overdrive", readTrimSpace(PMNolimit) == "1")
				if !tuneJoyoseSync() {
					confirmed = false
				}
			}
			pmUnlock()
		} else if stillMine() {
			confirmed = false
		}

	case "leave-overdrive":
		if stillMine() && pmLockWait(2*time.Second) {
			if stillMine() {
				if !restoreServices(true) {
					confirmed = false
				}
				if !restoreJoyoseSync() {
					confirmed = false
				}
			}
			pmUnlock()
		} else if stillMine() {
			confirmed = false
		}
	}
	if stillMine() {
		if confirmed {
			setBgsyncState("confirmed:" + gen)
		} else {
			setBgsyncState("unconfirmed:" + gen)
		}
	}
}
