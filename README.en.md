<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**CPU, GPU and thermal controls for Xiaomi Pad 8 Pro (piano / SM8750P)**

[简体中文](README.md) · Changelog: [CHANGELOG.md](CHANGELOG.md)

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/tested-Android%2016%20%2F%20HyperOS%203-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

Open PianoMax from the launcher or KernelSU WebUI. Choose Power Saver, Balanced, Performance, Extreme or Overdrive, or adjust individual CPU, GPU, memory bus and refresh rate settings. New installations start in **Balanced** with stock thermal control.

**Overdrive** defaults to Cooler Full-Lock and No Limit. Turning off Cooler Full-Lock allows the CPU and GPU to scale down at idle. PianoMax remembers this choice. Turn off No Limit separately to restore thermal step-down.

> [!WARNING]
> Xiaomi Pad 8 Pro only. No Limit skips the module’s thermal step-down and automatic rollback. Avoid heavy loads while charging. Read the [risk notice](DISCLAIMER.en.md) before using Overdrive.

## Download & Install

<div align="center">

[![Download Latest](https://img.shields.io/badge/Download-PianoMax--v1.0.0--rc.2.2.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-rc.2.2/PianoMax-v1.0.0-rc.2.2.zip)

</div>

```text
KernelSU / APatch / Magisk Manager → Modules → Install from storage → select PianoMax-v1.0.0-rc.2.2.zip → Reboot
```

| Scenario | Behavior |
| --- | --- |
| Fresh install | Starts on Balanced and installs `com.pianomax.app` via stdin streaming (`pm install -S`) after boot |
| Upgrade | On the same ROM, keeps the profile, valid thermal selection and explicit opt-outs (`.nolimit_optout`, `.cooler_optout`). Power Save always uses system thermal control. A missing or invalid selection falls back to system control. An interrupted configuration resets to Balanced. If restoration fails, installation stops and retains the backup. |
| System OTA change | Pre-unlocks thermal files before boot, restores stock state, rebuilds Balanced, and stays off pending review |
| Module uninstall | Verifies thermal ownership and backup integrity before restoring files and symlinks; removes the companion app, checks the owner’s installed packages, re-enables Joyose, and verifies settings readback once boot completes. On failure or timeout, preserves `/data/adb/.pianomax/` and records `uninstall_incomplete` |

Tapping the active profile again preserves its custom thermal selection. Switching profiles loads the destination preset. System thermal control leaves full lock and no-throttling off.

Section 10 in diagnostics lists up to 128 optional skips from the last apply, with a count, reason and node. `absent` and `cached` indicate missing nodes and previously blocked writes. `snapshot` and `mode` identify backup failures. `unlock` and `write` indicate permission or write problems.

**Install updates over the existing module.** If you just uninstalled a previous version, the installer waits up to 15 seconds for cleanup. If `Previous cleanup pending` persists, retry five minutes after boot. If you see `Previous uninstall incomplete` or the retry fails, keep the backups and markers in `/data/adb/.pianomax/` and report the installation log and previous version.

Previous builds are listed on [Releases](https://github.com/ylx9000/PianoMax/releases). Tapping the module card **Action** button launches `com.pianomax.app` (or stream-reinstalls it if manually removed). On failure, the master switch stays unchanged.

If the installed companion app has a version code above `19`, installation stops; back up settings and remove the experimental app manually first.

<details>
<summary>How the companion app and local daemon work</summary>


- **`bin/pm-fast` (`go-src/`)**: Cross-compiled to a static `linux/arm64` binary during packaging and CI; only source files live in Git. Binds `127.0.0.1` ephemeral port only, using a single-instance file lock, a 64-char (256-bit) random token (`/api/*` accepts `X-PM-Token` header only), and an `HttpOnly; SameSite=Strict` cookie. `/?t=` redirects (`302`) to strip the token. `/api/*`, `/?t=`, static assets, and `/health` validate `Host`; `/api/*` and static assets also validate `Origin` (returning `403` otherwise); `/internal/insets.css` serves static CSS safe-area variables only. Linked into `/data/adb/ksu/bin/pm-fast` or `/data/adb/ap/bin/pm-fast`.
  - HTTP routes: `/`, `/health`, `/internal/insets.css`, `/api/status`, `/api/presets`, `/api/log`, `/api/profile`, `/api/exec`.
  - CLI subcommands: `version`, `status [snapshot|full]`, `profile <key> [--with-snap] [--wait]`, `restore`, `daemon`, `sync-auth`, `stop-daemon`, `bg-sync`.
- **`manager.apk` (`com.pianomax.app`, `apk-src/`)**:
  - Requests a single permission: `android.permission.INTERNET` (loopback `127.0.0.1` IPC only).
  - `network_security_config.xml` disables cleartext HTTP globally and permits `127.0.0.1` and `localhost` only. `allowBackup="false"`, file/content access and mixed content disabled in WebView.
  - Supports edge-to-edge safe-area inset injection, synced system bar theme, white-background rose adaptive icon, JS bridge for clipboard/downloads/external links, up to 35 cold-start connection attempts (800 ms interval), and bilingual error view preserved across main-frame failures.
  - Signing certificate SHA-256: `54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2` (`CN=PianoMax, OU=Piano, O=PianoMax, C=CN`).
  - Installed via `pm install -r -i com.android.shell -S <size>` (mutex-locked) on first boot and upgraded on APK hash change while installed. Manual app removals are respected across reboots; tap the module card Action button to restore it. Uninstalling the module removes `com.pianomax.app` automatically.
  - Run `node tools/build-apk.mjs --verify-only` to check source compilation, or set `PM_KEYSTORE`, `PM_KEY_ALIAS`, and `PM_KEYSTORE_PASS` to sign with your own key.

</details>

## Interface and controls

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="Day/night ripple toggle"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">Day/night ripple demo (recorded on beta.14) · MP4 · 7.9 s</a></p>

Open from the `com.pianomax.app` icon or the KernelSU module card. The **Performance, Thermal, Memory, Scheduler, System** tabs use PrismGlass RGB-refracted dock and switches (toggleable in System). The theme toggle expands a ripple from the tap point (blue entering dark, gold entering light); tapping before 65% reverses it, tapping at or after 65% commits and starts a new wave. Reduced-motion settings switch immediately.

Key UI features:
- **Live tiles** show CPU and GPU clocks, temperatures, and net battery power. A positive value means charging. A negative value means the battery is discharging, even if a cable is connected.
- **Diagnostics** flag low voltage, high temperatures, clock ceiling mismatches and repeated write attempts. System shows the configured cap, back-off target, effective cap and current clock for the little and prime clusters, in that order. Lower clocks are normal under light load.
- **Cooler Full-Lock card**: 5-state badge (`Locked` / `Dynamic` / `Pending` / `Overdrive Only` / `Off`), node preflight and readback check, and a 150 ms button re-enable cooldown after each request completes.
- **Rose** opens only from the small logo at the top left. Tap the flower or caption to advance through five lines, then return to the first. Tap outside or use the close button to dismiss.
- **Languages** include Simplified Chinese, Traditional Chinese, English, Classical Chinese and Pirate Speak, with an option to follow the system.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/perf-light.png">
  <img src="docs/shots/en/perf-dark.png" width="49%" alt="Performance tab">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/thermal-light.png">
  <img src="docs/shots/en/thermal-dark.png" width="49%" alt="Thermal tab">
</picture>
</p>
<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/mem-light.png">
  <img src="docs/shots/en/mem-dark.png" width="49%" alt="Memory tab">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/sched-light.png">
  <img src="docs/shots/en/sched-dark.png" width="49%" alt="Scheduler tab">
</picture>
</p>
<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/sys-light.png">
  <img src="docs/shots/en/sys-dark.png" width="49%" alt="System tab">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/language-light.png">
  <img src="docs/shots/en/language-dark.png" width="49%" alt="Language picker">
</picture>
</p>
<p align="center"><sub>WebUI preview (captured from an earlier release).</sub></p>

## Presets

`module/presets.txt` is the single source of truth for preset targets. Bus ceilings apply to `max_freq` across individual DDR / LLCC `memlat` and `bwmon` voters. Raising the DDR / LLCC slider in WebUI above the current preset ceiling raises voter `max_freq` before writing `min_freq` and `boost_freq`. Power Saver and Balanced defer to stock kernel thermal policies, which can tighten CPU ceilings dynamically under heat or idle states.

| Preset | CPU0 max (kHz) | CPU6 max (kHz) | CPU floor | Default gov | GPU max / floor | DDR target / floor (kHz) | LLCC target / floor (kHz) | Silicon / Skin trip | Thermal control |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Power Saver | 1785600 | 2246400 | auto | kernel | 9 / 12 | 1555000 / 547000 | 600000 / 350000 | 98 / 58 °C | Kernel |
| Balanced | 2918400 | 3801600 | auto | kernel | 4 (832 MHz) / 12 | 3187000 / 547000 | 933000 / 350000 | 105 / 62 °C | Kernel |
| Performance | 3321600 | 4089600 | 748800 / 1017600 | `walt` | 1 (1050 MHz) / 12 | 3686000 / 1555000 | 1066000 / 600000 | 110 / 72 °C | Unified high-control table |
| Extreme | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 1708000 | 1211000 / 600000 | 114 / 78 °C | Unified high-control table (protected) |
| Overdrive (default full lock) | 3532800 | 4320000 | 3532800 / 4320000 | `performance` | 0 / 0 (1100 MHz) | 4761000 / 4761000 | 1211000 / 1211000 | 120 / 90 °C (`nolimit=1` bypass) | Unified table + stops `poweropt` · no sleep / IFPC |
| Overdrive (Cooler Lock off) | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 2092000 | 1211000 / 806000 | 120 / 90 °C (`nolimit=1` bypass) | Unified table + dynamic scaling |

- Lower GPU level numbers mean higher clocks: level `0` is `1100 MHz`, level `4` is `832 MHz`.
- `DDR/boost_freq` and `LLCC/boost_freq` track the target ceiling when `cooler_lock=1` and follow the dynamic floor otherwise so buses can downclock at idle.

```sh
su -c "pm-fast version"
su -c "pm-fast status full"
su -c "pm-fast profile balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh off"
```

## Using Alongside Other Modules

**Use PianoMax as the sole performance and thermal governor.** Competing daemons overwrite the same sysfs nodes continuously. If another tool locks cpufreq nodes to `0444` and enforces lower ceilings, the guard log reports repeated permission retries and mismatch warnings, and Overdrive Full-Lock will fluctuate. Built-in conflict scanning checks `system/vendor/odm` thermal files, tuning/permission-lock patterns in module scripts, and known tuning/thermal module names; treat results as diagnostic leads.

| Module category | Typical behavior | Common symptom |
| --- | --- | --- |
| Performance daemons / permission lockers | Writes `scaling_max_freq` / `cpu_limits`, or locks cpufreq nodes to `0444` | Clocks oscillate, Overdrive drops below peak, logs show permission retries |
| Thermal disablers / removers (e.g. `RemoveThermal`) | Replaces or strips thermal tables, disables battery/charging/BCL zones | Abnormal `decrypt.txt` or policy conflicts; externally disabled zones are not restored by PianoMax |
| `mi_thermald` killers | Stops or stubs `mi_thermald` | Reload confirmation fails and guard restores stock |
| GPU / scheduler / memory tuners | Writes overlapping `max_pwrlevel`, `walt`, `uclamp`, or `/proc/sys/vm` nodes | Live values disagree with configured targets and depend on boot order |

If coexistence is required, disable all frequency, thermal, and permission-lock controls in the other module.

## FAQ

- **Clocks fluctuate with Cooler Full-Lock enabled?** Compare the live clock with its ceiling. Export the diagnostic log from System and check `max0`, `max6` and `sconfig`. Repeated `policy_retry` entries warrant checking for competing tuning tools. Check temperature and power conditions too.
- **Why can Balanced CPU ceilings read below `2918.4 / 3801.6 MHz`?** Balanced defers to stock kernel thermal control, so idle or warm conditions can dynamically tighten ceilings (commonly `2745.6 / 3072 MHz` on-device).
- **Why does the GPU show `389 MHz`?** Compare live clock against the active ceiling. Idle clocks drop to `389 MHz` on Balanced while the ceiling remains **`832 MHz`** (level 4); check `thermal_pwrlevel` and `max_gpuclk` to confirm thermal limits.
- **Below tripwire yet still locked?** Standard modes (`nolimit=0`) require `3 / 2 °C` hysteresis for **15 s** after step-down (`6 / 3 °C` and DDR `<= 84 °C` for 15 s after full restore), or use Clear Trip once temperatures are safe.
- **How to disable Overdrive full lock?** Toggle **Cooler Full-Lock** off on the Performance tab to switch to dynamic `walt` scaling (`1152/1401`, GPU `0/12`, IFPC on), persisted in `.cooler_optout`.
- **Uninstalled `com.pianomax.app` manually?** Reboots respect your choice. Tap the module card **Action** button to stream-reinstall and launch it.
- **`err:restore_failed` on turn-off?** Search `restore_failed` in the log, verify the failing node or thermal file, and retry restore. Keep `/data/adb/.pianomax/`, which stores persistent thermal and settings backups.
- **Battery impact?** No matched A/B dataset is available yet. Use Balanced for daily workloads.
- **How to report bugs?** System → Feedback → Export TXT or Email Draft (attaches TXT when supported, otherwise a redacted inline summary). Review contents before sending.

## Known Limitations & Validation Scope

- **Limits**. No Limit skips the module’s thermal step-down and automatic rollback. Standard protection depends on a running guard and readable sensors. Memory pressure can still trigger system reclaim.
- **Device testing**. Upgrade, profile switching, restore and UI tests during development used a Xiaomi Pad 8 Pro running `OS3.0.308.0.WPYCNXM`, Android 16, kernel `6.6.118` and KernelSU Next. Results depend on firmware, workload and cooling.
- **Not yet validated in depth**: HyperOS 4 / Android 17, Magisk, APatch, long-duration gaming frame-rate stability, and matched battery A/B tests. Sysfs names and permissions may vary across firmware builds.

---

<details>
<summary>Technical Architecture & Layout</summary>

### Hardware Specs

| Unit | Ceiling | Notes |
| --- | --- | --- |
| CPU little | 3532800 kHz | `policy0`, 6 cores, 16 steps |
| CPU prime | 4320000 kHz | `policy6`, 2 cores, 16 steps |
| GPU | 1100 MHz | level 0, bounded by `thermal_pwrlevel` |
| DDR | 4761000 kHz | `memlat` / `bwmon` voter `max_freq` & `boost_freq` |
| LLCC | 1211000 kHz | `memlat` / `bwmon` voter `max_freq` & `boost_freq` |

### Switching, Async Sync & Restore Order

1. **Switching & async sync**: Reads `presets.txt` and snaps clocks to available frequency steps. Performance, Extreme, and Overdrive share one unified high-control thermal table (`thermal/overdrive/thermal-normal.conf`) so switches within the group skip `mi_thermald` restarts. Slow thermal reloads and service controls run in generation-guarded background tasks; immediate edits advance the generation and clear stale pending indicators so older background jobs cannot overwrite newer settings. KernelSU WebUI uses a private job queue under `/dev/.pianomax-ui`.
2. **Read-only sealing & thermal profile discovery**: Under `nolimit=1`, `cpu_limits`, `thermal_pwrlevel`, `sconfig`, `temp_state`, and `market_download_limit` have their original modes saved and are set to `0444`; leaving `nolimit`, disabling software thermal control, or restoring unseals them back to their original modes. Thermal profiles under `/data/vendor/thermal/config/` are discovered dynamically (skipping map files; **47** observed on HyperOS 3 including `thermal-boost.conf`), tracked in `manifest.v2` (SHA-256), and locked with `chattr +i`.
3. **Restore order**: Boot snapshots live under `/dev/.pianomax-values/` (failed optional writes leave no snapshot). Order: unseal read-only thermal nodes → clear spoofing → start parallel thermal revert → release `sched_boost` vote → restore GPU levels and WALT `upmigrate`/`downmigrate` (lowers `downmigrate` before lowering `upmigrate` to avoid `-EINVAL`) → restore governor and `core_ctl` → restore services and `scaling_min_freq` → wait for thermal reload → restore `bus_dcvs max_freq` and `scaling_max_freq`. Readback tolerates transient `perf2-hal` and touch-boost fluctuations.

### WALT, Vendor Controls, Memory & Protections

- **WALT & bus**: `/proc/sys/walt/sched_boost` uses a single refcount vote. Tiered default `upmigrate`: `45` (Performance), `35` (Extreme), `25` (Overdrive), with `down = up - 15` (min `5`). Applies tiered `input_boost`, `sched_ed_boost`, `sched_pipeline_busy_boost_pct`, and `smart_freq`. Vendor suppression covers `metis`, `migt`, `glk`, `mi_game`, `mist`, `powersave_mode`, and `qcom_lpm/parameters/sleep_disabled`. Overdrive also pins present `devfreq` bandwidth/latency ceilings (and `min_freq` under full lock).
- **Memory (Kernel 6.6)**: Raises `min_free_kbytes` to `32768` only if lower and sets `extfrag_threshold=500`. Leaves MGLRU and `compaction_proactiveness` untouched to prevent unreclaimable file-cache OOM storms on 6.6 kernels.
- **Guard**: Runs with `renice -n 10` inside `/dev/cpuset/background/cgroup.procs` and exits cleanly on shutdown. Kernel modes hold caps under heat; transient sensor hiccups are rechecked under lock.

| Group | Sensors | Default trips (Save / Bal / Perf / Ext / OD) | Recovery (15 s continuous) |
| --- | --- | --- | --- |
| Silicon | `cpu-*`, `cpuss-*`, `gpuss-*`, `fgpuss-*` | `98 / 105 / 110 / 114 / 120 °C` (range `85–120 °C`) | `3 °C` (step-down) / `6 °C` (restore) below trip |
| DDR | `ddr`, `ddr-*` | `90 °C` (fixed; missing reading blocks locking) | `<= 84 °C` |
| Skin / aux | `quiet_therm`, `wifi_therm`, `display_therm`, `backlight_therm`, `charger1_therm`, `conn_therm*`, `xo-therm` (fallback `board_sensor_temp`) | `58 / 62 / 72 / 78 / 90 °C` (range `45–90 °C`) | `2 °C` (step-down) / `3 °C` (restore) below trip |
| OOM spike | `/proc/vmstat` `oom_kill` delta | `>= 5` kills in `10 s` (standard module modes) | Safe restore (logged only under `nolimit=1`) |

### Temperature Spoofing (Default Off, 4 Tiers)

| Tier | Framework | Kernel |
| --- | --- | --- |
| `off` | Clears override | Restores real sensor readings |
| `lock` | `cmd thermalservice override-status 0` | No `emul_temp` writes |
| `normal` | Same | `22` core compute zones (16 CPU + 6 GPU) set to `25 °C` |
| `max` | Same | Under Overdrive with `nolimit=1`, adds peripheral compute zones (e.g. `camera-0/1`, `video`, `cdsp`/`adsp`, `nsphvx-0..2`, `nsphmx-0..3`; `32/32` observed on `OS3.0.308.0`). Automatically shrinks to `22/22` otherwise |

Battery, charging, BCL, PMIC, skin, `ddr`, and `socd` are excluded. `spoof off` is allowed during cooling latch.

### GPU Latch Clearing & 10-Section Diagnostics

The GPU `cooling_device` index is located dynamically by `type=gpu` and cached. Under module control, the guard clears `cur_state` and `thermal_pwrlevel` and writes `max_pwrlevel`/`min_pwrlevel` in legal order. `piano_diag.sh` runs a 10-section read-only sweep covering module presence, guard lock, thermal ownership (`thermal_message`, both `msm_performance` paths, `qcom_lpm`, HAL services, `pause-cpu*`), frequency caps, spoof residue, tripwire coverage, log summary, state drift, tuning candidates and UFS/ZRAM health.

Section 4 checks both CPU clusters together against the back-off target when active, or the configured cap otherwise. Section 7 keeps past clamp events separate. Section 9 lists tuning candidates and checks for read-only CPU frequency nodes or an enabled core controller with a read-only minimum set to its maximum. A module name, running process or file mode alone cannot identify the writer. Both caps must match this boot’s latest SS-CPU entries without exceeding their targets for the diagnostic to report a system policy match.

For an empty legacy cleanup marker, retry at least five minutes after boot. The installer waits 15 seconds, checks for a running worker, verifies the package inventory and checks saved settings. It reads back each restored setting. Thermal backups, failure markers and unrecognized settings block takeover. Keep the installation log and the backup directory intact.

### Building & Testing

Requires Node.js 22+, Go 1.22+ (`go-src/go.mod` specifies `go 1.22`), Python 3, and Android SDK (`aapt2`, `d8`, `zipalign`, `apksigner`, JDK 11+; tested with JDK 21). Run Go unit tests and `tests/runtime.py` on Linux.

```sh
cd go-src && go test -v ./... && GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go vet ./... && cd ..
node tools/build-apk.mjs --verify-only
node tools/ci-check.mjs
python3 tests/runtime.py
node tools/release-gate.mjs v1.0.0-rc.2.2
```

### Layout

```text
PianoMax/
├── build.mjs                      # Cross-compile pm-fast and package release/PianoMax-<version>.zip
├── build.sh                       # Shell wrapper for build.mjs
├── update.json                    # Manager online update manifest
├── go-src/                        # pm-fast Go source and unit tests
├── apk-src/                       # com.pianomax.app companion app source
├── module/
│   ├── module.prop                # Module metadata (v1.0.0-rc.2.2 / versionCode=20)
│   ├── banner.png / launcher.png  # Card banner and companion app icon
│   ├── presets.txt                # Single source of truth for five presets
│   ├── customize.sh               # Install checks, daemon stop & upgrade auto-restore
│   ├── post-fs-data.sh            # Boot-loop guard, OTA pre-unlock & cold-boot GPU unlock
│   ├── service.sh                 # Boot apply, daemon launch & streaming APK install
│   ├── boot-completed.sh          # KernelSU/APatch post-boot watchdog & APK check
│   ├── action.sh                  # Action button (reinstall/launch companion app)
│   ├── uninstall.sh               # Verified thermal revert, app removal & readback settings restore
│   ├── tune.sh / profile.sh / guard.sh / restore.sh / status.sh / piano_diag.sh
│   ├── manager.apk                # Signed companion desktop app
│   ├── lib/                       # apply / common / export / mail / safety / thermal / ui-job
│   ├── thermal/                   # Encrypted thermal tables (unified overdrive/thermal-normal.conf)
│   └── webroot/                   # PrismGlass 5-tab WebUI, control.sh & 5 locales (433 keys)
├── tests/runtime.py               # Isolated backend integration tests (115 cases)
├── tools/                         # Build, locale, check & release scripts
├── release/                       # RELEASE-NOTES-*.md
└── docs/                          # Demo media and localized WebUI screenshots
```

</details>

## License

Licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE) (non-commercial use only). Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) before flashing. Sustained peak power and heat carry real hardware and burn risks borne solely by the user.
