<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**KernelSU frequency & thermal governor for Xiaomi Pad 8 Pro (`piano` / SM8750P), with a Go local daemon (`pm-fast`), companion desktop app, and 5-tab WebUI**

[简体中文](README.md) · Changelog: [CHANGELOG.md](CHANGELOG.md)

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/platform-Android%2016%E2%80%9317%20%2F%20HyperOS%203%E2%80%934-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **Five presets**: Power Saver / Balanced / Performance / Extreme / Overdrive. Fresh installs default to **Balanced** (kernel thermal control). Performance and Extreme use `walt` dynamic scaling with software tripwires. Selecting **Overdrive** enables **full lock by default (`cooler_lock=1`, `nolimit=1`)**: pins CPU `3.53 / 4.32 GHz` (`performance`), GPU `1100 MHz` (`0/0`), DDR `4761 MHz`, and LLCC `1211 MHz`, disables deep sleep and IFPC, and stops `poweropt-service` with no time limit. Turn **Cooler Full-Lock** off (`cooler_lock=0`) inside Overdrive to switch back to `walt` dynamic scaling and idle downclocking.
- **Go daemon (`pm-fast`) + companion app**: Fast switching and telemetry are served by `pm-fast` compiled from `go-src/` (loopback-only `127.0.0.1` ephemeral port, 256-bit random token, `HttpOnly; SameSite=Strict` cookie, `Host`/`Origin` enforcement including `/health`). The companion app `com.pianomax.app` (source in `apk-src/`) talks directly to the local daemon while KernelSU WebUI remains supported.
- **Dual-track thermal control & unified high-control table**: Power Saver and Balanced defer to stock kernel thermal policies (GPU writes defer under thermal limit). Performance / Extreme / Overdrive share one unified high-control table (`thermal/overdrive/thermal-normal.conf`) deployed across dynamically discovered scene files (**47** observed on `piano` HyperOS 3, `manifest.v2` + `chattr +i`) so switching inside the high-control group avoids `mi_thermald` restarts. Standard modes enforce silicon / skin / 90 °C DDR protection; optional 4-tier 25 °C temperature spoofing is off by default.
- **5-tab WebUI (5 locales × 428 keys)**: Day/night ripple toggle, Cooler Lock readback verification, PMIC / battery V·I·W / GPU load / SOCD telemetry, CPU/GPU/DDR/LLCC controls, WALT tuning, ZRAM compaction, live logs, 10-section diagnostics, one-tap feedback email/export, 40-second boot-loop guard, and cross-OTA thermal pre-unlock.

> [!WARNING]
> Strictly for Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16–17 / HyperOS 3–4, KernelSU / APatch / Magisk). **Enabling `nolimit=1` (default on Overdrive) disables all software step-down and automatic silicon/skin/DDR/sensor/OOM rollback — only hardware thermal shutdown remains.** Sustained peak clocks raise temperature, power draw, and battery stress. Verified on-device on `OS3.0.308.0.WPYCNXM` / Android 16 / Kernel `6.6.118`. [Read the full disclaimer before flashing](DISCLAIMER.en.md).
>
> **Upgrade note**: `customize.sh` stops the old daemon and restores active/pending state on upgrade, preserving selected profile and explicit Overdrive opt-outs (`.nolimit_optout`, `.cooler_optout`, and thermal ownership). If auto-restore fails on a broken install, installation aborts to protect backups. See [RELEASE-NOTES-rc.1.md](release/RELEASE-NOTES-rc.1.md).

## Download & Install

<div align="center">

[![Download Latest](https://img.shields.io/badge/Download-PianoMax--v1.0.0--rc.1.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-rc.1/PianoMax-v1.0.0-rc.1.zip)

</div>

```text
KernelSU / APatch / Magisk Manager → Modules → Install from storage → select PianoMax-v1.0.0-rc.1.zip → Reboot
```

| Scenario | State after boot |
| --- | --- |
| Fresh install | Starts on Balanced and installs companion app `com.pianomax.app` via stdin streaming (`pm install -S`) |
| Upgrade (e.g. `beta.14` → `rc.1`) | Restores old state during install, preserves profile & explicit opt-outs, and keeps enabled state if previously on |
| System OTA detected | Pre-unlocks thermal files, restores stock state, rebuilds Balanced, and stays off until reviewed |
| Module uninstall | Verifies thermal ownership and backup integrity before restoring files/symlinks; uninstalls `com.pianomax.app`, re-enables Joyose, and verifies settings readback once boot completes, keeping recovery files with `uninstall_incomplete` on failure |

Tapping the module card **Action** button launches `com.pianomax.app` (or reinstalls it if manually removed). If installation or launch fails, the master switch stays unchanged.

If the installed companion app has a version code above `17`, installation stops; back up settings and remove the experimental app manually first. Keep recovery files under `/data/adb/.pianomax/` if a previous uninstall is marked incomplete.

## Companion App & Local Daemon

- **`bin/pm-fast` (`go-src/`)**: Cross-compiled to a static `linux/arm64` binary during packaging/CI (not committed to Git). Binds `127.0.0.1:0` only, enforces single-instance `flock` (`daemon.lock`), checks `Host` (including `/health`) and `Origin` (returning `403` otherwise), and links into `/data/adb/ksu/bin/pm-fast` or `/data/adb/ap/bin/pm-fast`.
- **`manager.apk` (`com.pianomax.app`, `apk-src/`)**:
  - **Single permission**: `android.permission.INTERNET` (for local `127.0.0.1` IPC only).
  - **Network security**: `network_security_config.xml` disables cleartext HTTP globally and permits it only for `127.0.0.1` and `localhost`. `allowBackup="false"`, file/content access and mixed content disabled in WebView.
  - **Signing certificate SHA-256**: `54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2` (`CN=PianoMax, OU=Piano, O=PianoMax, C=CN`).
  - **Install & removal**: Installed via `pm install -r -i com.android.shell -S <size>` stdin streaming on first install, and upgraded on APK hash change while installed. Manual app uninstalls are respected across reboots; tap the module card Action button to restore it. Uninstalling the PianoMax module removes the app automatically after boot completes.
  - **Reproducible source verification**: Run `node tools/build-apk.mjs --verify-only` (enforced in CI). Provide `PM_KEYSTORE`, `PM_KEY_ALIAS`, `PM_KEYSTORE_PASS` to sign your own build.

## Presets

`module/presets.txt` is the single source of truth for preset targets. Bus ceilings apply to `max_freq` on individual DDR / LLCC `memlat` and `bwmon` voters. System policies can further restrict CPU ceilings in kernel thermal modes.

| Preset | CPU0 max (kHz) | CPU6 max (kHz) | CPU floor | Default gov | GPU max / floor | DDR target / floor (kHz) | LLCC target / floor (kHz) | Silicon / Skin trip | Thermal control |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Power Saver | 1785600 | 2246400 | auto | kernel | 9 / 12 | 1555000 / 547000 | 600000 / 350000 | 98 / 58 °C | Kernel |
| Balanced | 2918400 | 3801600 | auto | kernel | 4 / 12 | 3187000 / 547000 | 933000 / 350000 | 105 / 62 °C | Kernel |
| Performance | 3321600 | 4089600 | 748800 / 1017600 | `walt` | 1 / 12 | 3686000 / 1555000 | 1066000 / 600000 | 110 / 72 °C | Unified high-control table |
| Extreme | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 1708000 | 1211000 / 600000 | 114 / 78 °C | Unified high-control table (fused) |
| Overdrive (default full lock) | 3532800 | 4320000 | 3532800 / 4320000 | `performance` | 0 / 0 (1100 MHz) | 4761000 / 4761000 | 1211000 / 1211000 | 120 / 90 °C (`nolimit=1` bypass) | Unified table + stops `poweropt` · no sleep / IFPC |
| Overdrive (Cooler Lock off) | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 2092000 | 1211000 / 806000 | 120 / 90 °C (`nolimit=1` bypass) | Unified table + dynamic scaling |

`DDR/boost_freq` and `LLCC/boost_freq` match the target ceiling while `cooler_lock=1`; otherwise they follow the dynamic floor so the bus can downclock at idle.

## Key Changes vs `v1.0.0-beta.14`

| Area | `v1.0.0-beta.14` (versionCode `16`) | `v1.0.0-rc.1` (versionCode `17`) |
| --- | --- | --- |
| Runtime & UI | Shell + KernelSU WebUI | Adds Go daemon `pm-fast` and companion app `com.pianomax.app` (KernelSU WebUI supported); millisecond same-group switching |
| Overdrive mode | Full lock by default (`nolimit=1`), no dynamic toggle | Keeps **full lock by default (`cooler_lock=1`, `nolimit=1`)** and adds Cooler Lock toggle to drop back to dynamic `walt` scaling (`.cooler_optout` persisted) |
| Thermal tables | 28 scenes, separate per-tier tables (restarts `mi_thermald` on tier switch) | Unified `thermal/overdrive/thermal-normal.conf` across dynamically discovered scenes (47 on `OS3.0.308.0`); zero restart inside high-control group |
| Presets & gov | Power Saver `1555/1958` · Balanced `2400/2841` · Perf `3321/3993` (DDR `4224`) · Extreme `performance` `2400/2841` | Power Saver `1785/2246` · Balanced `2918/3801` · Perf `3321/4089` (DDR `3686`) · Extreme `3532/4320` (`walt` floor `1152/1401`, GPU `0/12`), bus caps applied to all `memlat`/`bwmon` voters |
| Spoofing `max` | Core compute zones | Adds 10 peripheral compute zones under `overdrive` + `nolimit=1` (`32/32` verified), strictly excludes `ddr` and `socd`; shrinks to `22/22` when `nolimit=0` |
| Telemetry & i18n | 5 locales × 364 keys | Adds PMIC, battery V·I·W, GPU load, and SOCD telemetry; 5 locales × 428 keys |
| Upgrade & uninstall | Stays off after upgrade; legacy uninstall | Stops old daemon, restores prior state, preserves enabled state; uninstall verifies thermal integrity, settings readback, and clears `uninstall_pending` on failure/timeout |

## WebUI Preview

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="Day/night ripple toggle"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">Watch day/night ripple demo · MP4 · 7.9 s</a></p>

<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/perf-light.png">
  <img src="docs/shots/perf-dark.png" width="49%" alt="Performance tab">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/thermal-light.png">
  <img src="docs/shots/thermal-dark.png" width="49%" alt="Thermal tab">
</picture>
</p>
<p align="center"><sub>WebUI preview (captured from an earlier release).</sub></p>

Five locales (Simplified Chinese / Traditional Chinese / English / Classical Chinese / Pirate Speak), **428 keys** each.

## Temperature Spoofing (Default Off, 4 Tiers)

- `off`: Clear all overrides and report real sensor readings.
- `lock`: `cmd thermalservice override-status 0` only (no `emul_temp` writes).
- `normal`: Framework override + `22` compute zones (16 CPU + 6 GPU) set to `25 °C`.
- `max`: Under `overdrive` + `nolimit=1`, adds peripheral compute zones (e.g., `camera-0/1`, `video`, `cdsp`/`adsp`, `nsphvx-0..2`, `nsphmx-0..3`; `10` added on `OS3.0.308.0`, `32/32` total verified on-device). Under `performance`/`extreme` or `nolimit=0`, it stays at the same `22` core compute zones as `normal`.

Battery, charging, BCL, PMIC, skin, `ddr`, and battery-deficit indicator `socd` are strictly excluded from spoofing.

## Building & Testing

Run Go tests and `tests/runtime.py` on Linux. Requires Node.js 22+, Go 1.22+, Python 3, and Android SDK (`aapt2`, `d8`, `zipalign`, `apksigner`, JDK 11+, tested with JDK 21).

```sh
cd go-src && go test -v ./... && GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go vet ./... && cd ..
node tools/build-apk.mjs --verify-only
node tools/ci-check.mjs
python3 tests/runtime.py
```

## Layout

```text
PianoMax/
├── build.mjs                      # Cross-compile pm-fast and package release/PianoMax-<version>.zip
├── build.sh                       # Shell wrapper for build.mjs
├── update.json                    # Manager online update manifest
├── go-src/                        # pm-fast Go source (HTTP daemon / switching / status / thermal / tests)
├── apk-src/                       # com.pianomax.app companion app source (MainActivity / res / network config)
├── module/
│   ├── module.prop                # Module metadata (v1.0.0-rc.1 / versionCode=17)
│   ├── presets.txt                # Single source of truth for the five presets
│   ├── customize.sh               # Install & upgrade auto-restore hook
│   ├── post-fs-data.sh            # Boot-loop guard, OTA pre-unlock & cold-boot GPU unlock
│   ├── service.sh                 # Boot apply, daemon launch & streaming APK install
│   ├── boot-completed.sh          # KernelSU/APatch post-boot watchdog & APK check
│   ├── action.sh                  # Action button (reinstall/launch companion app; keeps master switch on error)
│   ├── uninstall.sh               # Verified thermal revert, post-boot app removal & readback settings restore
│   ├── tune.sh / profile.sh / guard.sh / restore.sh / status.sh / piano_diag.sh
│   ├── manager.apk                # Signed companion app built via tools/build-apk.mjs
│   ├── lib/                       # apply / common / export / mail / safety / thermal / ui-job
│   ├── thermal/                   # Encrypted thermal tables (unified overdrive/thermal-normal.conf)
│   └── webroot/                   # 5-tab WebUI, control.sh & 5 locales (428 keys)
├── tests/runtime.py               # Isolated backend integration tests (66 cases)
├── tools/                         # build-apk / ci-check / check-locales / release-gate / release-check / make-release-body
├── release/                       # RELEASE-NOTES-*.md
└── docs/                          # Demo media and WebUI screenshots
```

## License

Licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE) (non-commercial use only). Read [DISCLAIMER.en.md](DISCLAIMER.en.md) before flashing.
