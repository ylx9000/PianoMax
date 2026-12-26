<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**KernelSU frequency & thermal governor for Xiaomi Pad 8 Pro (`piano` / SM8750P), with a Go local daemon (`pm-fast`), companion desktop app, and 5-tab PrismGlass WebUI**

[简体中文](README.md) · Changelog: [CHANGELOG.md](CHANGELOG.md)

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/platform-Android%2016%E2%80%9317%20%2F%20HyperOS%203%E2%80%934-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **Five presets**: Power Saver / Balanced / Performance / Extreme / Overdrive. Fresh installs default to **Balanced** (kernel thermal control). Performance and Extreme use `walt` dynamic scaling with software protection. Selecting **Overdrive** enables **Cooler Full-Lock by default (`cooler_lock=1`, `nolimit=1`)**: pins CPU `3.53 / 4.32 GHz` (`performance`), GPU `1100 MHz` (`0/0`), DDR `4761 MHz`, and LLCC `1211 MHz`, disables deep sleep and IFPC, and stops `poweropt-service` with no time limit. Turning **Cooler Full-Lock** off (`cooler_lock=0`) switches back to `walt` dynamic scaling and idle downclocking; the preference persists via `.cooler_optout` across switches and upgrades.
- **Go daemon (`pm-fast`) + companion app + async switching**: Switching and telemetry are served by `pm-fast` compiled from `go-src/` (loopback-only `127.0.0.1` ephemeral port, 256-bit random token, Cookie/`Host`/`Origin` enforcement). The companion app `com.pianomax.app` (source in `apk-src/`) talks directly to the local daemon while KernelSU WebUI remains supported. Slow thermal reloads and service operations run in generation-guarded background jobs (`bg-sync` / `lib/ui-job.sh`).
- **Dual-track thermal control & unified high-control table**: Power Saver and Balanced defer to stock kernel thermal policies (GPU writes defer under thermal limit). Performance / Extreme / Overdrive share one unified high-control table (`thermal/overdrive/thermal-normal.conf`) deployed across dynamically discovered scene files (**47** observed on `piano` HyperOS 3 including `thermal-boost.conf`, `manifest.v2` + `chattr +i`) so switching inside the high-control group avoids `mi_thermald` restarts. Standard modes enforce silicon / skin / 90 °C DDR protection and an OOM spike guard; optional 4-tier 25 °C temperature spoofing is off by default.
- **5-tab PrismGlass WebUI (5 locales × 428 keys)**: Four dashboard tiles (CPU, GPU 830 with live load, battery net power, thermal radar), live diagnostic banner (voltage sag, low-battery charging, SOCD, hotspot, and external conflict alerts), day/night ripple toggle, Cooler Lock switch with 5-state badge, PMIC / battery V·I·W / GPU load / SOCD telemetry, CPU/GPU/DDR/LLCC controls, WALT tiered tuning, ZRAM compaction, live logs, 10-section diagnostics, one-tap feedback email/export, 40-second boot-loop guard, and cross-OTA thermal pre-unlock.

> [!WARNING]
> Strictly for Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16–17 / HyperOS 3–4, KernelSU / APatch / Magisk). **Enabling `nolimit=1` (default on Overdrive) disables all software step-down and automatic silicon/skin/DDR/sensor/OOM rollback — only hardware thermal shutdown remains.** Sustained peak clocks raise temperature, power draw, and battery stress. Verified on-device on `OS3.0.308.0.WPYCNXM` / Android 16 / Kernel `6.6.118`. [Read the full disclaimer before flashing](DISCLAIMER.en.md).
>
> **Upgrade note**: `customize.sh` stops the old daemon and restores active/pending state on upgrade, preserving selected profile and explicit Overdrive opt-outs (`.nolimit_optout`, `.cooler_optout`, and thermal ownership), and keeps the module enabled if it was on before upgrade. If auto-restore fails on a broken install, installation aborts to protect backups. See [RELEASE-NOTES-rc.1.md](release/RELEASE-NOTES-rc.1.md).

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
| Module uninstall | Verifies thermal ownership and backup integrity before restoring files/symlinks; uninstalls `com.pianomax.app`, re-enables Joyose, and verifies settings readback once boot completes; clears `uninstall_pending` and keeps recovery files with `uninstall_incomplete` on failure or timeout |

Tapping the module card **Action** button launches `com.pianomax.app` (or reinstalls it via stdin streaming if manually removed). If installation or launch fails, the master switch stays unchanged.

If the installed companion app has a version code above `17`, installation stops; back up settings and remove the experimental app manually first. Keep recovery files under `/data/adb/.pianomax/` if a previous uninstall is marked incomplete.

## Companion App & Local Daemon

- **`bin/pm-fast` (`go-src/`)**: Cross-compiled to a static `linux/arm64` binary during packaging/CI (not committed to Git). Binds `127.0.0.1:0` only, uses `daemon.lock` single-instance `flock`, 64-char (256-bit) random hex token (`/api/*` accepts `X-PM-Token` header only), `HttpOnly; SameSite=Strict` cookie, `302` redirect stripping `/?t=`, and `Host` (including `/health`) and `Origin` checks (returning `403` otherwise). Linked into `/data/adb/ksu/bin/pm-fast` or `/data/adb/ap/bin/pm-fast`.
  - HTTP routes: `/`, `/health`, `/internal/insets.css`, `/api/status`, `/api/presets`, `/api/log`, `/api/profile`, `/api/exec`.
  - CLI subcommands: `version`, `status [snapshot|full]`, `profile <key> [--with-snap] [--wait]`, `restore`, `daemon`, `sync-auth`, `stop-daemon`, `bg-sync`.
- **`manager.apk` (`com.pianomax.app`, `apk-src/`)**:
  - **Single permission**: `android.permission.INTERNET` (for local `127.0.0.1` IPC only).
  - **Network security & WebView isolation**: `network_security_config.xml` disables cleartext HTTP globally and permits it only for `127.0.0.1` and `localhost`. `allowBackup="false"`, file/content access and mixed content disabled in WebView.
  - **Native shell behavior**: True edge-to-edge layout pushing `--pm-inset-*` CSS vars, system bar theme synced with the web UI, adaptive launcher icon, JS bridge for clipboard / downloads / external links, 12 connection retries (800 ms interval) with bilingual error view, and `onPageFinished` guarded so main-frame errors stay visible.
  - **Signing certificate SHA-256**: `54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2` (`CN=PianoMax, OU=Piano, O=PianoMax, C=CN`).
  - **Install & removal**: Installed via `pm install -r -i com.android.shell -S <size>` (mutex-locked) on first install and upgraded on APK hash change while installed. Manual app uninstalls are respected across reboots; tap the module card Action button to restore it. Uninstalling the PianoMax module removes the app automatically after boot completes.
  - **Reproducible source verification**: Run `node tools/build-apk.mjs --verify-only` (enforced in CI). Provide `PM_KEYSTORE`, `PM_KEY_ALIAS`, `PM_KEYSTORE_PASS` to sign your own build.

## WebUI Preview

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="Day/night ripple toggle"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">Watch day/night ripple demo · MP4 · 7.9 s</a></p>

Open from the `com.pianomax.app` icon or the KernelSU module card. The **Performance, Thermal, Memory, Scheduler, System** tabs use PrismGlass RGB-refracted dock and switches (toggleable in System). The theme toggle expands a ripple from the tap point (blue entering dark, gold entering light); tapping before 65% reverses it, tapping at or after 65% commits and starts a new wave. Reduced-motion settings switch immediately.

New dashboard & status elements:
- **Four top tiles**: `CPU GHz`, `GPU 830` (with live load `%`), `Battery Net Power` (voltage / current / net watts), and `Thermal Radar` (temps, PMIC, spoof indicator).
- **Live diagnostic banner**: Flags voltage sag (`bat_mv < 3600 mV`), low-battery charging (`< 20%` while charging), high SOCD (`>= 85`), high hotspot readings (`>= 98 °C`), conflicting modules by name, Cooler Lock status, and background sync progress.
- **Cooler Full-Lock card**: 5-state badge (`Locked` / `Dynamic` / `Pending` / `Overdrive Only` / `Off`), node preflight and readback check, and 150 ms tap cooldown.
- **Localization**: Five locales (Simplified Chinese / Traditional Chinese / English / Classical Chinese / Pirate Speak), **428 keys** each (+64 vs `beta.14`).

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

```sh
su -c "pm-fast version"
su -c "pm-fast status full"
su -c "pm-fast profile balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh off"
```

## Key Changes vs `v1.0.0-beta.14`

| Area | `v1.0.0-beta.14` (versionCode `16`) | `v1.0.0-rc.1` (versionCode `17`) |
| --- | --- | --- |
| Runtime & UI | Shell + KernelSU WebUI | Adds Go daemon `pm-fast` and companion app `com.pianomax.app` (KernelSU WebUI supported); millisecond same-group switching |
| Async switching | Foreground blocking reload | Generation-guarded `bg.go` background sync (`.bgsync_state`) + `lib/ui-job.sh` private job queue (`/dev/.pianomax-ui`) |
| Overdrive mode | Full lock by default (`nolimit=1`), no dynamic toggle | Keeps **full lock by default (`cooler_lock=1`, `nolimit=1`)** and adds Cooler Lock toggle to drop back to dynamic `walt` scaling (`.cooler_optout` persisted) with preflight, readback, and touch-boost tolerance |
| Thermal tables | 28 scenes, separate per-tier tables (restarts `mi_thermald` on tier switch) | Unified `thermal/overdrive/thermal-normal.conf` across dynamically discovered scenes (47 on `OS3.0.308.0` including `thermal-boost.conf`); zero restart inside high-control group; async parallel swap/revert |
| Presets & gov | Power Saver `1555/1958` · Balanced `2400/2841` · Perf `3321/3993` (DDR `4224`) · Extreme `performance` `2400/2841` | Power Saver `1785/2246` · Balanced `2918/3801` · Perf `3321/4089` (DDR `3686`) · Extreme `3532/4320` (`walt` floor `1152/1401`, GPU `0/12`), bus caps applied to all `memlat`/`bwmon` voters |
| WALT / vendor / mem | Generic WALT tuning; `tune_mem` wrote MGLRU & `compaction_proactiveness` | Tiered `upmigrate` (`45/35/25`), tiered `input_boost`/`ed_boost`/`smart_freq`; adds `mist`/`metis`/`migt`/`powersave_mode`/`qcom_lpm`; `tune_mem` leaves MGLRU & `compaction_proactiveness` untouched on 6.6 (`min_free_kbytes >= 32768`) |
| Spoofing `max` | Core compute zones | Adds 10 peripheral compute zones under `overdrive` + `nolimit=1` (`32/32` verified), strictly excludes `ddr` and `socd`; shrinks to `22/22` when `nolimit=0`; allows `spoof off` during cooling latch |
| Telemetry & i18n | No power/SOCD tiles or diagnostic banner; 5 locales × 364 keys | 4 top tiles (with GPU load & net power), PMIC/battery V·I·W/SOCD, live warning banner, Cooler Lock 5-state badge; 5 locales × 428 keys (+64) |
| Guard & stability | 3-way thermal protection | Adds `oom_spike` guard (5+ kills / 10 s triggers safe restore unless `nolimit=1`), `kernel_hold`, graceful shutdown exit, locked transient sensor recheck, 60 s `od_sync` log throttle, `renice +10` + `background` cpuset, `0444` thermal seal & policy batch locks |
| Upgrade / uninstall | Stays off after upgrade; legacy uninstall; Action toggled power | Stops old daemon, restores prior state, preserves enabled state; uninstall verifies thermal integrity, settings readback, clears `uninstall_pending`; Action launches/reinstalls app and preserves master switch on failure; WALT migrate lowers `downmigrate` first |
| Build & tests | 49 runtime tests + `tests/web.cjs` / `tests/gestures.cjs` | 15 Go unit tests + ARM64 `go vet`; 66 `tests/runtime.py` cases; `tools/build-apk.mjs --verify-only` & `aapt2` checks; Actions `@v7` (Node 24, `cache: false`) |

## Using Alongside Other Modules

**Use PianoMax as the sole performance and thermal governor.** When two modules write the same sysfs node, values read back by one daemon can be overwritten a second later, and disabling PianoMax only restores values captured before its first write. Built-in conflict scanning inspects `system/vendor/odm` thermal tables, `mi_thermald` / `scaling_max_freq` / `max_pwrlevel` / `core_ctl` scripts, and `service.d/*.sh`.

| Module category | Typical writes | Conflict symptom |
| --- | --- | --- |
| Performance daemons | `scaling_max_freq` or `cpu_limits` | Ceilings oscillate between two targets |
| Thermal disablers | Battery / charging / BCL zones set to `disabled` | Outside PianoMax ownership; disabling PianoMax will not restore them |
| `mi_thermald` killers | Stops or stubs `mi_thermald` | Reload confirmation fails and guard restores stock |
| GPU frequency lockers | `max_pwrlevel` or cooling devices | Target level disagrees with live hardware cap |
| Scheduler / WALT tuners | Overlapping `sched`/`walt`/`uclamp` nodes | Both UIs show stale values |
| Memory tuners | Same `/proc/sys/vm` nodes | Final values depend on boot order |

If coexistence is required, disable overlapping frequency and thermal controls in the other module.

## FAQ

- **Battery impact?** No matched A/B dataset is published yet. Use Balanced for daily workloads.
- **Why can't software thermal control be enabled?** Power Saver has no table override; other presets require `piano` and `/data/vendor/thermal/config`.
- **Why does the GPU show 389 MHz?** Compare live clock against `max_pwrlevel`/`max_gpuclk` and `thermal_pwrlevel`; idle clocks naturally drop on Balanced.
- **Below tripwire but still locked?** Standard modes (`nolimit=0`) require `3 / 2 °C` hysteresis for **15 s** after step-down (`6 / 3 °C` and DDR `<= 84 °C` after full restore), or use Clear Trip once safe.
- **How to disable Overdrive full lock?** Toggle **Cooler Full-Lock** off on the Performance tab to switch to `walt` dynamic scaling (`1152/1401`, GPU `0/12`, IFPC on), persisted in `.cooler_optout`.
- **Uninstalled `com.pianomax.app` manually?** Reboots respect your removal. Tap the module card **Action** button to stream-reinstall and launch it.
- **Why did the module stay enabled after upgrade?** `customize.sh` restores prior state during install and keeps the enabled state. On a major system OTA change, it restores Balanced and stays off pending review.
- **`err:restore_failed` on turn-off?** Check `restore_failed` lines in the log. Do not delete `/data/adb/.pianomax/`, which holds persistent thermal and settings backups.
- **How to report bugs?** System → Feedback → Export TXT or Email Draft (attaches TXT when supported, otherwise redacted inline summary). Review before sending.

## Known Limitations

- Overdrive defaults to `nolimit=1`, disabling all software silicon/skin/DDR/sensor/OOM protection — only hardware thermal shutdown remains. Never run heavy load while charging.
- Standard software protections depend on the running guard daemon and readable sensors; they do not run during kernel panic or hang.
- Heavy pressure on 8 GB RAM can still trigger kernel OOM; PianoMax does not modify Launcher or SystemUI `oom_score_adj`.
- Sysfs nodes and permissions may vary across firmware revisions; sustained peak power raises heat and battery wear.

---

<details>
<summary>Technical Architecture (Specs, Daemon & Async Switching, WALT/Bus/Vendor, Unified Thermal Table, Guards, Spoofing, GPU Latch & Layout)</summary>

### Hardware Specs

| Unit | Ceiling | Notes |
| --- | --- | --- |
| CPU little | 3532800 kHz | `policy0`, 6 cores, 16 steps |
| CPU prime | 4320000 kHz | `policy6`, 2 cores, 16 steps |
| GPU | 1100 MHz | level 0, bounded by `thermal_pwrlevel` |
| DDR | 4761000 kHz | `memlat` / `bwmon` voter `max_freq` & `boost_freq` |
| LLCC | 1211000 kHz | `memlat` / `bwmon` voter `max_freq` & `boost_freq` |

### Switching, Sealing & Restore Order

1. **Switching (`go-src/profile.go` / `module/profile.sh`).** Reads `presets.txt` and snaps clocks to available frequencies. Stepping down inside the high-control group uses `pm_downgrade_tier` to release Overdrive-only extras (`od_modes`, `odExtra` zones, `poweropt-service`, GPU/dynamic_tj/cpuset snapshots) without restarting `mi_thermald`.
2. **Read-only sealing & batching.** Under `nolimit=1`, `pm_od_seal_thermal` saves permissions and sets `0444` on `cpu_limits`, `thermal_pwrlevel`, `sconfig`, `temp_state`, and `market_download_limit`. `pm_policy_batch_begin`/`end` batch permission changes; `pm_skip_cache` caches missing optional nodes.
3. **Async sync & job queue.** `bg.go` runs slow thermal reloads, `mi_thermald` verification, and `poweropt`/`joyose` control with generation guards (`switchGen`, `.bgsync_state`). KernelSU WebUI uses private per-boot jobs in `lib/ui-job.sh` (`/dev/.pianomax-ui/job.XXXXXXXX`).
4. **Restore (`go-src/profile.go` / `module/restore.sh`).** Snapshots live under `/dev/.pianomax-values/` (failed optional writes leave no snapshot). Order: unseal `od_modes` → clear spoofing → start async thermal revert (overlaps Pass 1) → release `sched_boost` vote → GPU legal order & WALT `upmigrate`/`downmigrate` (lowers `downmigrate` before lowering `upmigrate` to avoid `-EINVAL`) → `scaling_governor` & `core_ctl` → services & `scaling_min_freq` → finish thermal revert → restore `bus_dcvs max_freq` & `scaling_max_freq`. Tolerates transient `perf2-hal` touch boosts on `msm_performance/parameters/cpu_{min,max}_freq` and `scaling_min_freq` readback.

### WALT, Bus, Vendor Controls & Memory

- **WALT**: `/proc/sys/walt/sched_boost` uses a single refcount vote (`1` on, `-1` off). Tiered default `upmigrate`: `45` (Performance), `35` (Extreme), `25` (Overdrive); `down = up - 15` (min `5`), written in `down <= up` order. Applies tiered `input_boost_freq`/`input_boost_ms`, `sched_ed_boost`, `sched_pipeline_busy_boost_pct`, and `cluster{0,1}/smart_freq/ipc_freq_levels`.
- **Bus**: Applies preset DDR / LLCC ceilings across all `memlat`/`bwmon` `max_freq` voters; `boost_freq` pins high only when `cooler_lock=1` and tracks the floor otherwise.
- **Vendor controls**: Manages `metis`, `migt`, `glk`, `mi_game`, `mist` (`mist_memlat_vote_enable=0`), `/sys/class/thermal/power_save/powersave_mode`, and `/sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled` with full value/mode restoration.
- **Memory (Kernel 6.6)**: `tune_mem` raises `min_free_kbytes` to `32768` only if lower and sets `extfrag_threshold=500`. Leaves MGLRU (`/sys/kernel/mm/lru_gen`) and `compaction_proactiveness` untouched to avoid unreclaimable page-cache OOM storms on 6.6.

### Unified High-Control Table & Dynamic Scene Discovery

Performance, Extreme, and Overdrive all resolve to `thermal/overdrive/thermal-normal.conf` via `pm_thermal_table_key`, avoiding `mi_thermald` restarts on in-group switches. `pm_resolve_scenes` scans `/data/vendor/thermal/config/thermal-*.conf` (skipping `thermal-map*.conf` and `thermal-region-map.conf`; **47** observed on `OS3.0.308.0` including `thermal-boost.conf`) and writes `scenes.list`. Deploy and revert split into `*_start` / `*_finish` stages overlapping reload wait time. Each deployed file is recorded in `manifest.v2` (SHA-256) and locked with `chattr +i`.

### Thermal & OOM Spike Guards

| Group | Sensors | Default trips (Save / Bal / Perf / Ext / OD) | Recovery (15 s continuous) |
| --- | --- | --- | --- |
| Silicon | `cpu-*`, `cpuss-*`, `gpuss-*`, `fgpuss-*` | `98 / 105 / 110 / 114 / 120 °C` (range `85–120 °C`) | `3 °C` (step-down) / `6 °C` (restore) below trip |
| DDR | `ddr`, `ddr-*` | `90 °C` (fixed; missing reading blocks locking) | `<= 84 °C` |
| Skin / aux | `quiet_therm`, `wifi_therm`, `display_therm`, `backlight_therm`, `charger1_therm`, `conn_therm*`, `xo-therm` (fallback `board_sensor_temp`) | `58 / 62 / 72 / 78 / 90 °C` (range `45–90 °C`) | `2 °C` (step-down) / `3 °C` (restore) below trip |
| OOM spike | `/proc/vmstat` `oom_kill` delta | `>= 5` kills in `10 s` (module-controlled modes) | Safe restore (logged & skipped under `nolimit=1`) |

- Guard runs with `renice -n 10` inside `/dev/cpuset/background/cgroup.procs` and exits cleanly when `sys.shutdown.requested` is set.
- Kernel modes hold caps on heat (`kernel_hold`) instead of releasing upward. Transient sensor hiccups are rechecked under lock; `od_sync` tolerates dynamic touch boost and throttles mismatch warnings to 60 s.

### Temperature Spoofing (Default Off, 4 Tiers)

- `off`: Clear all overrides and report real sensor readings.
- `lock`: `cmd thermalservice override-status 0` only (no `emul_temp` writes).
- `normal`: Framework override + `22` core compute zones (16 CPU + 6 GPU) set to `25 °C`.
- `max`: Under `overdrive` + `nolimit=1`, adds peripheral compute zones (e.g., `camera-0/1`, `video`, `cdsp`/`adsp`, `nsphvx-0..2`, `nsphmx-0..3`; `10` added on `OS3.0.308.0`, `32/32` total verified). Automatically shrinks to `22/22` under `performance`/`extreme` or `nolimit=0`.

Battery, charging, BCL, PMIC, skin, `ddr`, and `socd` are strictly excluded. `spoof off` is permitted during cooling latch.

### GPU Latch Clearing & Diagnostics

`cooling_device` indices vary across kernels and are located dynamically by `type=gpu`. Under module control, the guard clears `cur_state` and `thermal_pwrlevel`, and writes `max_pwrlevel`/`min_pwrlevel` in legal order relative to live state. `piano_diag.sh` additionally reports `thermal_message` (`sconfig`/`temp_state`/`cpu_nolimit_temp`), both `msm_performance` `cpu_max_freq` paths, `qcom_lpm sleep_disabled`, HAL service states (`perf2-hal-1-0`/`miperf2-hal`/`poweropt-service`), active `pause-cpu*` cooling devices, and orphan spoof zones.

### Building & Testing

Run Go tests and `tests/runtime.py` on Linux. Requires Node.js 22+, Go 1.22+, Python 3, and Android SDK (`aapt2`, `d8`, `zipalign`, `apksigner`, JDK 11+, tested with JDK 21).

```sh
cd go-src && go test -v ./... && GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go vet ./... && cd ..
node tools/build-apk.mjs --verify-only
node tools/ci-check.mjs
python3 tests/runtime.py
node tools/release-gate.mjs v1.0.0-rc.1
```

### Layout

```text
PianoMax/
├── build.mjs                      # Cross-compile pm-fast and package release/PianoMax-<version>.zip
├── build.sh                       # Shell wrapper for build.mjs
├── update.json                    # Manager online update manifest
├── go-src/                        # pm-fast Go source (daemon / bg / profile / status / sysfs / thermal / tests)
├── apk-src/                       # com.pianomax.app companion app source (MainActivity / res / network_security_config)
├── module/
│   ├── module.prop                # Module metadata (v1.0.0-rc.1 / versionCode=17)
│   ├── banner.png / launcher.png  # Card banner and companion app icon
│   ├── presets.txt                # Single source of truth for the five presets
│   ├── customize.sh               # Install validation, daemon stop & upgrade auto-restore
│   ├── post-fs-data.sh            # Boot-loop guard, OTA pre-unlock & cold-boot GPU unlock
│   ├── service.sh                 # Boot apply, daemon launch & streaming APK install
│   ├── boot-completed.sh          # KernelSU/APatch post-boot watchdog & APK check
│   ├── action.sh                  # Action button (reinstall/launch app; keeps master switch on error)
│   ├── uninstall.sh               # Verified thermal revert, post-boot app removal & readback settings restore
│   ├── tune.sh / profile.sh / guard.sh / restore.sh / status.sh / piano_diag.sh
│   ├── manager.apk                # Signed companion app built via tools/build-apk.mjs
│   ├── lib/                       # apply / common / export / mail / safety / thermal / ui-job
│   ├── thermal/                   # Encrypted thermal tables (unified overdrive/thermal-normal.conf)
│   └── webroot/                   # PrismGlass 5-tab WebUI, control.sh & 5 locales (428 keys)
├── tests/runtime.py               # Isolated backend integration tests (66 cases)
├── tools/                         # build-apk / ci-check / check-locales / release-gate / release-check / make-release-body
├── release/                       # RELEASE-NOTES-*.md
└── docs/                          # Demo media and localized WebUI screenshots
```

</details>

## License

Licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE) (non-commercial use only). Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) before flashing. Sustained peak power and heat carry real hardware and burn risks borne solely by the user.
