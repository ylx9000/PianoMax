package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

const (
	appPkgName      = "com.pianomax.app"
	appDataDir      = "/data/user/0/com.pianomax.app"
	daemonStateFile = "/data/adb/.pianomax/daemon.json"
	daemonPIDFile   = "/data/adb/.pianomax/daemon.pid"
	daemonLockFile  = "/data/adb/.pianomax/daemon.lock"
	daemonAuthName  = "daemon_auth.json"
	daemonCookie    = "pm_token"
)

var (
	daemonOpMu   sync.Mutex
	argSafeRe    = regexp.MustCompile(`^[a-zA-Z0-9_.:/-]+$`)
	profileKeyRe = regexp.MustCompile(`^(powersave|balanced|performance|extreme|overdrive)$`)
	digitsOnlyRe = regexp.MustCompile(`^[0-9]+$`)
)

type daemonState struct {
	Port  int    `json:"port"`
	Token string `json:"token"`
	PID   int    `json:"pid"`
}

type appAuthFile struct {
	Port  int    `json:"port"`
	Token string `json:"token"`
}

type apiResp struct {
	Errno  int    `json:"errno"`
	Stdout string `json:"stdout"`
	Stderr string `json:"stderr"`
	Snap   string `json:"snap,omitempty"`
	Gen    string `json:"gen,omitempty"`
	Bgsync string `json:"bgsync,omitempty"`
}

func randomTokenHex(nBytes int) (string, error) {
	b := make([]byte, nBytes)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

func writeFileAtomicMode(path string, data []byte, perm os.FileMode) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	tmp := fmt.Sprintf("%s.tmp.%d.%d", path, os.Getpid(), time.Now().UnixNano())
	if err := os.WriteFile(tmp, data, perm); err != nil {
		return err
	}
	if err := os.Chmod(tmp, perm); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	if err := os.Rename(tmp, path); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func readDaemonState() (*daemonState, error) {
	b, err := os.ReadFile(daemonStateFile)
	if err != nil {
		return nil, err
	}
	var st daemonState
	if err := json.Unmarshal(b, &st); err != nil {
		return nil, err
	}
	if st.Port <= 0 || len(st.Token) < 32 {
		return nil, errors.New("invalid daemon state")
	}
	return &st, nil
}

func isDaemonPIDAlive(pid int) bool {
	if pid <= 1 {
		return false
	}
	cmd, err := os.ReadFile(fmt.Sprintf("/proc/%d/cmdline", pid))
	if err != nil {
		return false
	}
	s := string(cmd)
	return strings.Contains(s, "pm-fast") && strings.Contains(s, "daemon")
}

func readAppDirContext(path string) string {
	out, err := runCmd(2*time.Second, "ls", "-ldZ", path)
	if err != nil || out == "" {
		return ""
	}
	for _, tok := range strings.Fields(out) {
		if strings.HasPrefix(tok, "u:object_r:") {
			return tok
		}
	}
	return ""
}

func syncAppAuth(port int, token string) error {
	st, err := os.Lstat(appDataDir)
	if err != nil || !st.IsDir() || st.Mode()&os.ModeSymlink != 0 {
		return nil // App not installed yet or unsafe path
	}
	sysStat, ok := st.Sys().(*syscall.Stat_t)
	if !ok {
		return errors.New("cannot read app dir stat")
	}
	uid := int(sysStat.Uid)
	gid := int(sysStat.Gid)
	ctx := readAppDirContext(appDataDir)

	filesDir := filepath.Join(appDataDir, "files")
	fst, err := os.Lstat(filesDir)
	if os.IsNotExist(err) {
		if err := os.Mkdir(filesDir, 0o771); err != nil {
			return err
		}
		_ = os.Chown(filesDir, uid, gid)
		_ = os.Chmod(filesDir, 0o771)
		if ctx != "" {
			_, _ = runCmd(2*time.Second, "chcon", ctx, filesDir)
		}
	} else if err != nil || !fst.IsDir() || fst.Mode()&os.ModeSymlink != 0 {
		return errors.New("unsafe app files dir")
	} else if fsys, ok2 := fst.Sys().(*syscall.Stat_t); ok2 && (int(fsys.Uid) != uid || int(fsys.Gid) != gid) {
		return errors.New("app files dir owner mismatch")
	}

	authPath := filepath.Join(filesDir, daemonAuthName)
	payload, err := json.Marshal(appAuthFile{Port: port, Token: token})
	if err != nil {
		return err
	}
	// Skip rewrite if already identical and properly owned/mode'd (never follow symlinks).
	if ast, err2 := os.Lstat(authPath); err2 == nil && ast.Mode().IsRegular() {
		if asys, ok2 := ast.Sys().(*syscall.Stat_t); ok2 {
			if int(asys.Uid) == uid && int(asys.Gid) == gid && ast.Mode().Perm() == 0o600 {
				if cur, err3 := os.ReadFile(authPath); err3 == nil && string(cur) == string(payload) {
					return nil
				}
			}
		}
	}

	nonce, err := randomTokenHex(6)
	if err != nil {
		return err
	}
	tmp := fmt.Sprintf("%s.tmp.%d.%s", authPath, os.Getpid(), nonce)
	f, err := os.OpenFile(tmp, os.O_WRONLY|os.O_CREATE|os.O_EXCL|syscall.O_NOFOLLOW, 0o600)
	if err != nil {
		return err
	}
	cleanupTmp := func() {
		_ = f.Close()
		_ = os.Remove(tmp)
	}
	if _, err := f.Write(payload); err != nil {
		cleanupTmp()
		return err
	}
	if err := f.Chown(uid, gid); err != nil {
		cleanupTmp()
		return err
	}
	if err := f.Chmod(0o600); err != nil {
		cleanupTmp()
		return err
	}
	if err := f.Close(); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	if ctx != "" {
		if _, err := runCmd(2*time.Second, "chcon", ctx, tmp); err != nil {
			_ = os.Remove(tmp)
			return err
		}
	}
	if err := os.Rename(tmp, authPath); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func stopExistingDaemon() int {
	stopped := 0
	if raw := readTrimSpace(daemonPIDFile); raw != "" {
		if pid, ok := parseInt(raw); ok && int(pid) != os.Getpid() && isDaemonPIDAlive(int(pid)) {
			if proc, err := os.FindProcess(int(pid)); err == nil {
				_ = proc.Signal(syscall.SIGTERM)
				for i := 0; i < 60; i++ {
					if !isDaemonPIDAlive(int(pid)) {
						break
					}
					time.Sleep(100 * time.Millisecond)
				}
				if isDaemonPIDAlive(int(pid)) {
					_ = proc.Signal(syscall.SIGKILL)
					for i := 0; i < 10 && isDaemonPIDAlive(int(pid)); i++ {
						time.Sleep(50 * time.Millisecond)
					}
				}
				stopped++
			}
		}
	}
	if lockFile, gotLock := acquireDaemonLock(); gotLock {
		_ = os.Remove(daemonPIDFile)
		_ = os.Remove(daemonStateFile)
		_ = syscall.Flock(int(lockFile.Fd()), syscall.LOCK_UN)
		_ = lockFile.Close()
	}
	return stopped
}

func readPresetsFormatted() (string, int) {
	b, err := os.ReadFile(filepath.Join(PMDir, "presets.txt"))
	if err != nil {
		return "err:no-table\n", 1
	}
	var sb strings.Builder
	for _, ln := range strings.Split(string(b), "\n") {
		if ln == "" || strings.HasPrefix(ln, "#") {
			continue
		}
		f := strings.Split(ln, "\t")
		if len(f) < 6 {
			continue
		}
		sb.WriteString(f[0])
		sb.WriteByte('|')
		sb.WriteString(f[1])
		sb.WriteByte('|')
		sb.WriteString(f[2])
		sb.WriteByte('|')
		sb.WriteString(f[3])
		sb.WriteByte('|')
		sb.WriteString(f[4])
		sb.WriteByte('|')
		sb.WriteString(f[5])
		sb.WriteByte('\n')
	}
	return sb.String(), 0
}

func readLogTail(linesArg string) (string, int) {
	b, err := os.ReadFile(PMLog)
	if err != nil {
		return "", 0
	}
	if linesArg == "all" {
		return string(b), 0
	}
	n := 500
	if digitsOnlyRe.MatchString(linesArg) {
		if v, err2 := strconv.Atoi(linesArg); err2 == nil {
			n = v
		}
	}
	if n < 50 {
		n = 50
	}
	if n > 2000 {
		n = 2000
	}
	s := string(b)
	if s == "" {
		return "", 0
	}
	rows := strings.Split(s, "\n")
	if len(rows) > 0 && rows[len(rows)-1] == "" {
		rows = rows[:len(rows)-1]
	}
	if len(rows) <= n {
		return strings.Join(rows, "\n") + "\n", 0
	}
	return strings.Join(rows[len(rows)-n:], "\n") + "\n", 0
}

func writeJSON(w http.ResponseWriter, code int, v interface{}) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(v)
}

func constantTimeEq(a, b string) bool {
	if len(a) != len(b) || len(a) == 0 {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(a), []byte(b)) == 1
}

func isAllowedHost(host string, port int) bool {
	h := strings.ToLower(strings.TrimSpace(host))
	pStr := strconv.Itoa(port)
	return h == "127.0.0.1:"+pStr || h == "localhost:"+pStr || h == "[::1]:"+pStr
}

func isAllowedOrigin(origin string, port int) bool {
	o := strings.TrimSpace(origin)
	if o == "" {
		return true
	}
	o = strings.ToLower(o)
	pStr := strconv.Itoa(port)
	return o == "http://127.0.0.1:"+pStr || o == "http://localhost:"+pStr
}

func runControlScript(timeout time.Duration, args []string) (int, string, string) {
	script := filepath.Join(PMDir, "webroot", "control.sh")
	fullArgs := append([]string{script}, args...)
	cmd := exec.Command("/system/bin/sh", fullArgs...)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	var outBuf, errBuf strings.Builder
	cmd.Stdout = &outBuf
	cmd.Stderr = &errBuf
	if err := cmd.Start(); err != nil {
		return 1, "err:exec_failed", err.Error()
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case err := <-done:
		rc := 0
		if err != nil {
			var ee *exec.ExitError
			if errors.As(err, &ee) {
				rc = ee.ExitCode()
			} else {
				rc = 1
			}
		}
		return rc, outBuf.String(), errBuf.String()
	case <-timer.C:
		if cmd.Process != nil {
			_ = syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL)
		}
		<-done
		return -2, "err:job_timeout", "timeout"
	}
}

func isWriteControlCmd(op string) bool {
	switch op {
	case "set", "on", "off", "apply", "restore", "toggle", "clear_trip", "compact", "clear_log":
		return true
	default:
		return false
	}
}

func resetRunGlobals() {
	pmFails = 0
	pmSkips = 0
	pmClNote = ""
	batchOn = false
	batchSet = nil
	batchList = nil
}

func acquireDaemonLock() (*os.File, bool) {
	if err := os.MkdirAll(filepath.Dir(daemonLockFile), 0o700); err != nil {
		return nil, false
	}
	f, err := os.OpenFile(daemonLockFile, os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return nil, false
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		_ = f.Close()
		return nil, false
	}
	return f, true
}

func runDaemon() int {
	lockFile, gotLock := acquireDaemonLock()
	if !gotLock {
		if st, err := readDaemonState(); err == nil {
			_ = syncAppAuth(st.Port, st.Token)
		}
		return 0
	}
	defer func() {
		_ = syscall.Flock(int(lockFile.Fd()), syscall.LOCK_UN)
		_ = lockFile.Close()
	}()

	if raw := readTrimSpace(daemonPIDFile); raw != "" {
		if pid, ok := parseInt(raw); ok && isDaemonPIDAlive(int(pid)) {
			// Already running; ensure auth file is synced and exit cleanly.
			if st, err := readDaemonState(); err == nil {
				_ = syncAppAuth(st.Port, st.Token)
			}
			return 0
		}
	}

	token, err := randomTokenHex(32)
	if err != nil {
		fmt.Fprintf(os.Stderr, "pm-fast daemon: token gen failed: %v\n", err)
		return 1
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintf(os.Stderr, "pm-fast daemon: listen failed: %v\n", err)
		return 1
	}
	port := ln.Addr().(*net.TCPAddr).Port
	pid := os.Getpid()

	st := daemonState{Port: port, Token: token, PID: pid}
	stBytes, _ := json.Marshal(st)
	if err := writeFileAtomicMode(daemonStateFile, stBytes, 0o600); err != nil {
		_ = ln.Close()
		fmt.Fprintf(os.Stderr, "pm-fast daemon: write state failed: %v\n", err)
		return 1
	}
	_ = os.Chmod(filepath.Dir(daemonStateFile), 0o700)
	_ = writeFileAtomicMode(daemonPIDFile, []byte(strconv.Itoa(pid)+"\n"), 0o600)
	_ = syncAppAuth(port, token)

	setPMComp("daemon")
	pmLogN(fmt.Sprintf("daemon_start: port=%d pid=%d", port, pid))

	stopCh := make(chan struct{})
	go func() {
		ticker := time.NewTicker(3 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case <-stopCh:
				return
			case <-ticker.C:
				_ = syncAppAuth(port, token)
			}
		}
	}()

	checkAPIToken := func(r *http.Request) bool {
		tok := r.Header.Get("X-PM-Token")
		return constantTimeEq(tok, token)
	}

	checkStaticAuth := func(r *http.Request) bool {
		if c, err := r.Cookie(daemonCookie); err == nil && constantTimeEq(c.Value, token) {
			return true
		}
		return constantTimeEq(r.Header.Get("X-PM-Token"), token)
	}

	webroot := filepath.Clean(filepath.Join(PMDir, "webroot"))

	mux := http.NewServeMux()
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = io.WriteString(w, "ok\n")
	})

	mux.HandleFunc("/internal/insets.css", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/css; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = io.WriteString(w, ":root{--window-inset-top:0px;--window-inset-bottom:0px;}\n")
	})

	mux.HandleFunc("/api/status", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, apiResp{Errno: 1, Stdout: "err:method"})
			return
		}
		if !checkAPIToken(r) {
			writeJSON(w, http.StatusUnauthorized, apiResp{Errno: 401, Stdout: "err:unauthorized"})
			return
		}
		mode := r.URL.Query().Get("mode")
		if mode != "snapshot" && mode != "light" {
			mode = "full"
		} else {
			mode = "snapshot"
		}
		out := collectStatus(mode)
		writeJSON(w, http.StatusOK, apiResp{Errno: 0, Stdout: out})
	})

	mux.HandleFunc("/api/presets", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, apiResp{Errno: 1, Stdout: "err:method"})
			return
		}
		if !checkAPIToken(r) {
			writeJSON(w, http.StatusUnauthorized, apiResp{Errno: 401, Stdout: "err:unauthorized"})
			return
		}
		out, rc := readPresetsFormatted()
		writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out})
	})

	mux.HandleFunc("/api/log", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, apiResp{Errno: 1, Stdout: "err:method"})
			return
		}
		if !checkAPIToken(r) {
			writeJSON(w, http.StatusUnauthorized, apiResp{Errno: 401, Stdout: "err:unauthorized"})
			return
		}
		lines := r.URL.Query().Get("lines")
		if lines == "" {
			lines = "500"
		}
		out, rc := readLogTail(lines)
		writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out})
	})

	mux.HandleFunc("/api/profile", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, apiResp{Errno: 1, Stdout: "err:method"})
			return
		}
		if !checkAPIToken(r) {
			writeJSON(w, http.StatusUnauthorized, apiResp{Errno: 401, Stdout: "err:unauthorized"})
			return
		}
		var req struct {
			Key string `json:"key"`
		}
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_value"})
			return
		}
		if !profileKeyRe.MatchString(req.Key) {
			writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_value"})
			return
		}
		daemonOpMu.Lock()
		resetRunGlobals()
		out, rc := runProfileSwitch(req.Key, false, false)
		snap := collectStatus("full")
		gen := currentSwitchGen()
		bg := readTrimSpace(filepath.Join(PMDir, ".bgsync_state"))
		daemonOpMu.Unlock()
		writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out, Snap: snap, Gen: gen, Bgsync: bg})
	})

	mux.HandleFunc("/api/exec", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, apiResp{Errno: 1, Stdout: "err:method"})
			return
		}
		if !checkAPIToken(r) {
			writeJSON(w, http.StatusUnauthorized, apiResp{Errno: 401, Stdout: "err:unauthorized"})
			return
		}
		var req struct {
			Kind string `json:"kind"`
			Args string `json:"args"`
		}
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_value"})
			return
		}
		switch req.Kind {
		case "profile":
			key := strings.TrimSpace(req.Args)
			if !profileKeyRe.MatchString(key) {
				writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_value"})
				return
			}
			daemonOpMu.Lock()
			resetRunGlobals()
			out, rc := runProfileSwitch(key, false, false)
			snap := collectStatus("full")
			gen := currentSwitchGen()
			bg := readTrimSpace(filepath.Join(PMDir, ".bgsync_state"))
			daemonOpMu.Unlock()
			writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out, Snap: snap, Gen: gen, Bgsync: bg})
			return

		case "am":
			switch strings.TrimSpace(req.Args) {
			case "downloads":
				_, _ = runCmd(4*time.Second, "am", "start", "--user", "0", "-a", "android.intent.action.VIEW_DOWNLOADS")
				writeJSON(w, http.StatusOK, apiResp{Errno: 0, Stdout: "ok"})
			case "repository":
				_, _ = runCmd(4*time.Second, "am", "start", "--user", "0", "-a", "android.intent.action.VIEW", "-d", "https://github.com/ylx9000/PianoMax")
				writeJSON(w, http.StatusOK, apiResp{Errno: 0, Stdout: "ok"})
			default:
				writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_value"})
			}
			return

		case "control":
			parts := strings.Fields(req.Args)
			if len(parts) == 0 || len(parts) > 4 {
				writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_value"})
				return
			}
			for _, tok := range parts {
				if !argSafeRe.MatchString(tok) || strings.Contains(tok, "..") {
					writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_value"})
					return
				}
			}
			op := parts[0]
			switch op {
			case "snapshot":
				mode := "full"
				if len(parts) >= 2 && (parts[1] == "snapshot" || parts[1] == "light") {
					mode = "snapshot"
				}
				writeJSON(w, http.StatusOK, apiResp{Errno: 0, Stdout: collectStatus(mode)})
				return
			case "full":
				writeJSON(w, http.StatusOK, apiResp{Errno: 0, Stdout: collectStatus("full")})
				return
			case "presets":
				out, rc := readPresetsFormatted()
				writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out})
				return
			case "log":
				lines := "500"
				if len(parts) >= 2 {
					lines = parts[1]
				}
				out, rc := readLogTail(lines)
				writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out})
				return
			case "clear_log":
				daemonOpMu.Lock()
				err := os.WriteFile(PMLog, nil, 0o640)
				if err == nil {
					pmLogWithComp("daemon", "N", "log_cleared: cleared from app")
				}
				daemonOpMu.Unlock()
				if err != nil {
					writeJSON(w, http.StatusOK, apiResp{Errno: 3, Stdout: "err:write_failed"})
					return
				}
				writeJSON(w, http.StatusOK, apiResp{Errno: 0, Stdout: "ok:cleared"})
				return
			case "restore", "off":
				daemonOpMu.Lock()
				resetRunGlobals()
				out, rc := runDaemonOff()
				snap := collectStatus("full")
				daemonOpMu.Unlock()
				writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out, Snap: snap})
				return
			case "toggle":
				daemonOpMu.Lock()
				if !fileExists(PMOff) {
					resetRunGlobals()
					out, rc := runDaemonOff()
					snap := collectStatus("full")
					daemonOpMu.Unlock()
					writeJSON(w, http.StatusOK, apiResp{Errno: rc, Stdout: out, Snap: snap})
					return
				}
				defer daemonOpMu.Unlock()
				rc, out, errStr := runControlScript(30*time.Second, []string{"on"})
				resp := apiResp{Errno: rc, Stdout: out, Stderr: errStr, Snap: collectStatus("full")}
				writeJSON(w, http.StatusOK, resp)
				return
			case "set", "on", "apply", "clear_trip", "compact", "diag", "mail_log", "mail", "export_log", "export_summary":
				timeout := 30 * time.Second
				if op == "mail_log" || op == "mail" {
					timeout = 45 * time.Second
				}
				if isWriteControlCmd(op) {
					daemonOpMu.Lock()
					defer daemonOpMu.Unlock()
				}
				rc, out, errStr := runControlScript(timeout, parts)
				resp := apiResp{Errno: rc, Stdout: out, Stderr: errStr}
				if isWriteControlCmd(op) {
					resp.Snap = collectStatus("full")
				}
				writeJSON(w, http.StatusOK, resp)
				return
			default:
				writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_command"})
				return
			}

		default:
			writeJSON(w, http.StatusBadRequest, apiResp{Errno: 2, Stdout: "err:bad_command"})
			return
		}
	})

	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		if q := r.URL.Query().Get("t"); q != "" {
			if !constantTimeEq(q, token) {
				http.Error(w, "unauthorized", http.StatusUnauthorized)
				return
			}
			http.SetCookie(w, &http.Cookie{
				Name:     daemonCookie,
				Value:    token,
				Path:     "/",
				HttpOnly: true,
				SameSite: http.SameSiteStrictMode,
			})
			http.Redirect(w, r, "/", http.StatusFound)
			return
		}
		if !checkStaticAuth(r) {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}
		reqPath := r.URL.Path
		if reqPath == "/" {
			reqPath = "/index.html"
		}
		if strings.Contains(reqPath, "..") || strings.ContainsRune(reqPath, 0) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		rel := strings.TrimPrefix(filepath.Clean("/"+reqPath), "/")
		full := filepath.Join(webroot, filepath.FromSlash(rel))
		if !strings.HasPrefix(full, webroot+string(os.PathSeparator)) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		// Never serve control.sh or hidden files/directories over HTTP.
		if strings.HasSuffix(full, ".sh") {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		for _, seg := range strings.Split(filepath.ToSlash(rel), "/") {
			if strings.HasPrefix(seg, ".") {
				http.Error(w, "forbidden", http.StatusForbidden)
				return
			}
		}
		data, err := os.ReadFile(full)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		ext := strings.ToLower(filepath.Ext(full))
		ctype := mime.TypeByExtension(ext)
		switch ext {
		case ".html":
			ctype = "text/html; charset=utf-8"
		case ".json":
			ctype = "application/json; charset=utf-8"
		case ".png":
			ctype = "image/png"
		case ".css":
			ctype = "text/css; charset=utf-8"
		case ".js":
			ctype = "application/javascript; charset=utf-8"
		}
		if ctype != "" {
			w.Header().Set("Content-Type", ctype)
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.WriteHeader(http.StatusOK)
		if r.Method == http.MethodGet {
			_, _ = w.Write(data)
		}
	})

	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/health" {
			if !isAllowedHost(r.Host, port) {
				http.Error(w, "forbidden", http.StatusForbidden)
				return
			}
		} else if r.URL.Path != "/internal/insets.css" {
			if !isAllowedHost(r.Host, port) || !isAllowedOrigin(r.Header.Get("Origin"), port) {
				if strings.HasPrefix(r.URL.Path, "/api/") {
					writeJSON(w, http.StatusForbidden, apiResp{Errno: 403, Stdout: "err:forbidden"})
				} else {
					http.Error(w, "forbidden", http.StatusForbidden)
				}
				return
			}
		}
		mux.ServeHTTP(w, r)
	})

	srv := &http.Server{
		Handler:           handler,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      60 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGTERM, syscall.SIGINT)
	go func() {
		<-sigCh
		close(stopCh)
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		_ = srv.Shutdown(ctx)
	}()

	err = srv.Serve(ln)
	// Ensure any in-flight state-mutating request finishes and releases locks before exit.
	daemonOpMu.Lock()
	daemonOpMu.Unlock()
	if curPID, ok := parseInt(readTrimSpace(daemonPIDFile)); ok && int(curPID) == pid {
		_ = os.Remove(daemonPIDFile)
		_ = os.Remove(daemonStateFile)
	}
	if err != nil && !errors.Is(err, http.ErrServerClosed) {
		pmLogE("daemon_exit: err=" + err.Error())
		return 1
	}
	pmLogN("daemon_stop: clean")
	return 0
}
