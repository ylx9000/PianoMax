package main

import (
	"fmt"
	"os"
	"strings"
)

const pmFastVersion = "pm-fast/v1.0.0-rc.2.2"

func main() {
	initPaths()
	if len(os.Args) < 2 {
		fmt.Println("usage: pm-fast {version|status [snapshot|full]|profile <key> [--with-snap] [--wait]|restore|daemon|sync-auth|stop-daemon|bg-sync <gen> <action> [beforeStat] [beforePID]}")
		os.Exit(1)
	}
	cmd := os.Args[1]
	switch cmd {
	case "version":
		fmt.Println(pmFastVersion)
	case "daemon":
		os.Exit(runDaemon())
	case "sync-auth":
		st, err := readDaemonState()
		if err != nil {
			fmt.Println("err:daemon_not_running")
			os.Exit(1)
		}
		if err := syncAppAuth(st.Port, st.Token); err != nil {
			fmt.Printf("err:sync_auth:%v\n", err)
			os.Exit(1)
		}
		fmt.Println("ok:synced")
	case "stop-daemon":
		n := stopExistingDaemon()
		fmt.Printf("ok:stopped=%d\n", n)
	case "status":
		mode := "full"
		if len(os.Args) >= 3 {
			switch os.Args[2] {
			case "--snapshot", "snapshot", "light":
				mode = "snapshot"
			default:
				mode = "full"
			}
		}
		os.Stdout.WriteString(collectStatus(mode))
	case "profile":
		if len(os.Args) < 3 {
			fmt.Println("err:missing")
			os.Exit(2)
		}
		key := os.Args[2]
		withSnap := false
		waitBG := false
		for _, a := range os.Args[3:] {
			switch a {
			case "--with-snap":
				withSnap = true
			case "--wait":
				waitBG = true
			}
		}
		out, rc := runProfileSwitch(key, withSnap, waitBG)
		if !strings.HasSuffix(out, "\n") && out != "" {
			out += "\n"
		}
		os.Stdout.WriteString(out)
		os.Exit(rc)
	case "restore":
		if os.Getenv("PM_WRITER") == "" {
			if !pmGuardStop() {
				fmt.Println("err:guard")
				os.Exit(1)
			}
		}
		out, rc := runFullRestore(false, false)
		if out != "" {
			fmt.Println(out)
		}
		os.Exit(rc)
	case "bg-sync":
		if len(os.Args) < 4 {
			os.Exit(2)
		}
		bStat, bPID := "", ""
		if len(os.Args) >= 5 {
			bStat = os.Args[4]
		}
		if len(os.Args) >= 6 {
			bPID = os.Args[5]
		}
		runBgSync(os.Args[2], os.Args[3], bStat, bPID)
	default:
		fmt.Println("err:bad_command")
		os.Exit(1)
	}
}
