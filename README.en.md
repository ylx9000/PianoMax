<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**KernelSU userspace frequency & thermal governor for Xiaomi Pad 8 Pro (`piano` / SM8750P) with a built-in 5-tab WebUI**

[简体中文](README.md) · See [CHANGELOG.md](CHANGELOG.md) for release notes

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/platform-Android%2016%E2%80%9317%20%2F%20HyperOS%203%E2%80%934-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **Five presets** cover Power save / Balanced / Performance / Extreme / Overdrive. Fresh installs start on **Balanced** (kernel thermal control); clean upgrades keep the selected preset name and off-flag. Selecting **Overdrive** continuously requests `3.5328 / 4.320 GHz` CPU floors and caps, `1100 MHz` GPU (level 0 at both ends), DDR `4761 MHz`, and LLCC `1211 MHz` with `dynamic_tj=1105105` and 28-scene thermal override, while retaining emergency restoration on overheat, invalid sensors, or `mi_thermald` failure.
- **10-item policy sync & GPU latch clearing**: the guard checks both CPU clusters (floors, ceilings, governors), GPU levels, and DDR/LLCC targets roughly once per second, re-reading and re-writing changed items under the writer lock while keeping `sconfig=-1` and clearing `cooling_device(type=gpu)` latches.
- **Five-tab WebUI** with `nolimit` mode, Joyose suppression, CPU floor clocks, GPU `min_pwrlevel`, `cpuidle` disable, WALT `upmigrate`, 10-item policy read-back vs live clock display on Overdrive, log filtering/copying, and private diagnostic export. First-write snapshots are kept for clean restore, alongside a 40-second boot-loop guard and pre-upgrade recovery checks.

> [!WARNING]
> Only the Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16–17 / HyperOS 3–4, KernelSU) is supported. Selecting **Overdrive** continuously requests peak clocks and replaces 28 scene thermal tables, which significantly increases surface temperature, power draw, and battery stress. Emergency restoration remains active for over-temperature (`120 / 90 °C`), invalid key sensors, and `mi_thermald` failure, though those thresholds are high and not safe operating temperatures. This build was checked against 7 official China images across HyperOS 3 (`OS3.0.3.0`–`OS3.0.309.0`) and HyperOS 4 (`OS4.0.4.0`–`OS4.0.6.0`), passed CI, dual-shell Linux simulation, 60-second sustained correction, and offline Chromium WebUI tests, and still needs on-device measurements of clocks, temperature, power, and frame rates. **Read the [disclaimer and risk notice](DISCLAIMER.en.md) before flashing.**
>
> **Upgrading?** Turn off the master switch in the old WebUI and confirm restoration is complete before installing. Incomplete restorations, pending reloads, or incomplete legacy backups block upgrades and preserve existing originals. Reboot and check diagnostics and thermal service state. See the [release notes](release/RELEASE-NOTES-beta.11.md).

## Download & Install

<div align="center">

[![Download](https://img.shields.io/badge/Download-PianoMax--v1.0.0--beta.11.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.11/PianoMax-v1.0.0-beta.11.zip)

</div>

```text
KernelSU Manager → Modules → Install from storage → select the downloaded zip (do not extract or rename) → reboot
```

Older versions are on [Releases](https://github.com/ylx9000/PianoMax/releases). Toggle via the KernelSU module card action button or configure in the **WebUI**.

## WebUI Preview

Open from the KernelSU module card. Five tabs (**performance, thermal, memory, scheduler, system**) with a single-channel SVG Liquid Glass dock (dual-layer GPU cross-fade between resting pill and floating lens, zero reflow), optical-refraction toggles, "Liquid Glass" fallback and reduced-motion options on the System tab, automatic dark/light theme, narrow-screen layout, 10-item policy comparison separated from live clocks on Overdrive, read-back verification ("applied" / "snapped" / "clamped" / "not written"), distinct pending-restore / pending-reload / off states, per-parameter `?` explanation sheets, and filtered log copy.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/perf-light.png">
  <img src="docs/shots/perf-dark.png" width="49%" alt="Performance">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/thermal-light.png">
  <img src="docs/shots/thermal-dark.png" width="49%" alt="Thermal">
</picture>
</p>
<p align="center">
<img src="docs/shots/mem-dark.png" width="32%" alt="Memory">
<img src="docs/shots/sched-dark.png" width="32%" alt="Scheduler">
<img src="docs/shots/sys-dark.png" width="32%" alt="System">
</p>
<p align="center"><sub>WebUI preview (captured on an earlier build)</sub></p>

## The Five Presets

Switching presets commits CPU / GPU floors and ceilings, governors, DDR / LLCC targets, tripwires, thermal tables, and preset-specific flags together. **Extreme** keeps staged thermal backoff and recovery; **Overdrive** has no timed window and skips staged backoff while retaining emergency restoration.

| Preset | LITTLE | Prime | CPU floor | GPU cap / floor | DDR | LLCC | Silicon / Skin trip | Soft thermal |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 (powersave) | 1555200 | 1958400 | auto | 389 MHz / 12 | 1353000 | 533000 | 90 / 50 °C | kernel |
| 均衡 (balanced) | 2400000 | 2841600 | auto | 660 MHz / 12 | 3187000 | 933000 | 100 / 55 °C | kernel |
| 性能 (performance) | 3321600 | 3993600 | 1555200 / 1958400 | level 2 / 6 | 4224000 | 1066000 | 108 / 68 °C | 28-scene module |
| 极限 (extreme) | 3532800 | 4320000 | 2400000 / 2841600 | 1100 MHz / 3 | 4761000 | 1211000 | 112 / 78 °C | 28-scene (staged) |
| 狂暴 (overdrive) | 3532800 | 4320000 | 3532800 / 4320000 | 1100 MHz / 0 | 4761000 | 1211000 | 120 / 90 °C | 28-scene + sustained target |

- **Power save / Balanced** default to kernel thermal control. **Performance / Extreme / Overdrive** deploy 28 scene thermal tables by default on `piano` devices when `/data/vendor/thermal/config` exists.
- The GPU column is a **cap**. Idle clocks drop on demand. Check `max_gpuclk` on the System tab for the effective ceiling; Overdrive displays the 10 policy settings separately from live clocks.
- The example below selects Balanced. Substitute `powersave`, `performance`, `extreme`, or `overdrive` for the other presets. The last command restores saved values and switches the module off.

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

## Living with Other Modules (Important)

**Use PianoMax as your only performance module.** Another daemon can overwrite a node immediately after the WebUI reads it back. On restore, PianoMax can only put back the value it saw before its own first write.

| Conflicting module type | Typical change | Symptom |
| --- | --- | --- |
| Performance daemons and game boosters | Write `scaling_max_freq` or `cpu_limits` | The two daemons keep moving the ceiling in opposite directions |
| Thermal masking scripts | Disable battery / charger / BCL zones | PianoMax leaves these zones alone and cannot undo another script’s changes |
| `mi_thermald` killers | Kill or replace the service | Reload verification fails and the guard attempts to restart the service and restore settings |
| GPU clock lockers | Write `max_pwrlevel` or cooling devices | The preset, effective cap and current clock can all disagree |
| Scheduler modules (sched / walt / uclamp) | Write the same nodes | Both UIs can show stale values |
| Memory tuning (min_free_kbytes / LRU) | Write the same `/proc` nodes | The result depends on boot order |

If coexistence is unavoidable, disable the frequency and thermal portions of the other module first.

## FAQ

- **Battery life?** There are no comparable on-device runs for this build yet. Fresh installs default to Balanced; step up as needed.
- **Why won’t thermal takeover enable?** Power save does not offer takeover; the other presets require `ro.product.device=piano` and `/data/vendor/thermal/config`.
- **Why does the GPU show 389 MHz?** On Balanced the GPU can idle at 389 MHz with a 660 MHz cap. Check `thermal_pwrlevel` and `max_gpuclk` for thermal limits.
- **Why can’t I switch presets after the temperature drops below the tripwire?** In normal mode, after stepping down, silicon and skin must stay at least `5 / 3 °C` below their tripwires for **20 seconds** (`10 / 5 °C` for 20 seconds after a full restore). You can also tap `clear_trip` on the Thermal tab to clear the cooldown lock.
- **What if switching off returns `err:restore_failed` or shows pending reload?** The System tab separates pending restore, pending reload, and normal off states. Check the log or private `exports/` diagnostic file for failed items, and keep `/data/adb/.pianomax/` backups, manifests, and guard markers intact.

## Known Limitations

- Overdrive enables `nolimit=1` by default and skips staged software backoff, retaining emergency restoration only for over-temperature (`120 / 90 °C`), invalid key sensors, or `mi_thermald` failure. Those thresholds are high and uncalibrated against surface temperature; never run heavy load while charging.
- All software tripwires and emergency restoration rely on the guard reading sensors. Neither works while the system hangs, panics, or the guard is down; hardware, power delivery, and driver limits still determine actual clocks.
- Heavy memory stress can still trigger kernel OOM on the 8 GB model. Background processes are reclaimed first. This module does not rewrite the launcher's or SystemUI's `oom_score_adj`, so the system's own adj calculation decides whether the launcher survives.
- Full-speed power draw is significantly higher; use the original charger and ensure adequate cooling.

---

<details>
<summary>Technical Architecture & Measurements (Specs, CPU Caps, Thermal Table Swap, Spoofing, GPU Latch, Layout)</summary>

### Specification

| Unit | Value | Note |
| --- | --- | --- |
| CPU LITTLE | 3532800 kHz | policy0, 6 cores, 16 OPPs |
| CPU prime | 4320000 kHz | policy6, 2 cores, 16 OPPs |
| GPU | 1100 MHz | subject to `thermal_pwrlevel` |
| DDR | 4761000 kHz | memlat votes |
| LLCC | 1211000 kHz | memlat and bwmon votes |

### How the Guard Maintains CPU Caps

1. **Preset switch.** `profile.sh` reads `presets.txt`, snaps each cluster to available OPPs, and commits preset flags, floors, governors, and bus settings together (interrupted writes restore and stay off on the next boot). Moving off Overdrive, stepping down from Extreme to Performance, or returning to kernel control runs `restore.sh` first. With the master switch off it only saves settings; clean upgrades preserve the preset name and off-flag without migrating manual overrides.
2. **Apply.** Under module control, `lib/apply.sh` writes `cpu_limits`, `scaling_max_freq`, `scaling_min_freq`, `sconfig=-1`, and GPU power levels, and clears `cooling_device(type=gpu)` and `thermal_pwrlevel` thermal latches. Kernel-governed presets (Power save / Balanced) only write ceilings and leave system limits alone.
3. **Guard.** `guard.sh` checks active targets roughly once per second. On Overdrive, when any of the 10 policy items (CPU floors/caps/governors for both clusters, GPU levels, DDR/LLCC) drifts, it re-reads the current preset and target and re-writes changed items under the writer lock. Normal module presets enforce ceilings in both directions and clear GPU latches; kernel-governed presets only lower values above the target.
4. **Restore.** Original node values and modes for this boot live in `/dev/.pianomax-values/` (refused optional writes leave no stale snapshot). The writer lock reclaims zombie owners; automatic restore retries use monotonic backoff (~30 / 60 / 120 s, max 3 attempts). Restore clears spoofing, reverts thermal tables, restores services and ordinary nodes including `scaling_min_freq` in pass 1, and restores `scaling_max_freq` in pass 2. Persistent `settings` keys and thermal backups live under `/data/adb/.pianomax/` and are cleared only once verified.

Thermal limits can change between request, read-back and restore. A ceiling read-back within `[1, original]` counts as restored.

If a damaged profile blocks protection recovery, a successful explicit shutdown rebuilds Balanced and clears custom governor and spoof selections. The protection latch and continuous cooldown still apply, so re-enabling can return `err:cooling`. Do not remove the latch manually.

### Thermal Table Swap

`mi_thermald` loads different `thermal-*.conf` files per active scene. PianoMax deploys the selected preset table across the 28 scene files in `T_SCENES` (covering all 23 China stock scene tables across HyperOS 3/4 plus common mapped tables; `thermal-boost.conf` is untouched, as it does not use the `thermalopenssl.h` key) and applies `chattr +i` to prevent cloud overwrites.

| Item | Value |
| --- | --- |
| Requirement | `ro.product.device=piano` and `/data/vendor/thermal/config` present (no single-incremental gate) |
| Module source | `thermal/{balanced,performance,extreme,overdrive}/thermal-normal.conf` |
| Destination | `/data/vendor/thermal/config/` (28 scene files) |
| Backup | `/data/adb/.pianomax/thermal/` |
| Reload | `setprop ctl.restart mi_thermald` |

- **Balanced table.** Balanced defaults to kernel control; you can opt into module control with this table manually. Power save has no takeover option.
- **How is a reload checked?** The module compares installed files byte for byte, polls the timestamp and size of `decrypt.txt`, or checks `mi_thermald` PID changes and `init.svc.mi_thermald`. When reload evidence is missing, backups are retained and the state is reported as pending reload.
- **Original & conflict protection.** First swap records per-file originals and `.absent` markers, checking for external changes before restore. Legacy single-table backups, missing records, incomplete restores, and third-party edits block conflicting operations.

### Temperature Policy

| Group | Sensors | Tripwire (Power save / Balanced / Performance / Extreme / Overdrive) |
| --- | --- | --- |
| Silicon | Dynamically matched `cpu-*`, `cpuss-*`, `gpuss-*`, and recognised PMIC junction sensors | `90 / 100 / 108 / 112 / 120 °C` |
| Skin | Dynamically matched `quiet_therm`, `wifi_therm`, `display_therm`, `backlight_therm`, `charger1_therm`, `conn_therm*`, `xo-therm`, etc. (excluding `*bcl*` and PMIC) | `50 / 55 / 68 / 78 / 90 °C` |

- **Step down.** In normal mode (`nolimit=0`), at either tripwire the guard first lowers any `scaling_min_freq` above the new cap, then drops each cluster to 88% of its base cap rounded down to an available frequency. After 15 seconds above the threshold the next step is 78%. A further hot sample at step two triggers a restore attempt.
- **Immediate restore.** Overshooting either tripwire by at least `6 °C`, losing valid CPU, GPU or skin input (5 consecutive invalid samples), or failing to write or verify a lower cap can skip both steps.
- **Recovery.** Silicon and skin must stay at least `5 / 3 °C` below their respective tripwires for **20 seconds** to climb one step. After a full restore, re-applying requires margins of `10 / 5 °C` for **20 seconds**. Invalid samples or a gap longer than 3 seconds reset the timer. Overdrive defaults to `nolimit=1`, skipping staged backoff while retaining emergency restoration on overheat, invalid key sensors, or `mi_thermald` failure.

### Temperature Spoof (Default Off · Four Tiers)

| Tier | Framework | Kernel |
| --- | --- | --- |
| Off | Release the module’s override | Clear emulation set by the module |
| Lock only | `cmd thermalservice override-status 0` | Leave `emul_temp` alone |
| Normal | Same override | Report 25 °C on eligible CPU / GPU zones |
| Max | Same override | Extend to the remaining eligible compute zones |

- **Zone selection.** The module filters zones by `type`, reserving skin zones and independent CPU / GPU inputs. Battery, charger, BCL, PMIC and unrecognised types are excluded, so the count varies with firmware.
- **Side effects.** A framework override changes the thermal status apps see. Normal and Max also affect processes reading `thermal_zone*/temp`. Returning to kernel control clears those two tiers. Leave spoofing off and read the [disclaimer and risk notice](DISCLAIMER.en.md).

### GPU Latch Mechanism

```text
/sys/class/thermal/cooling_device37  type=gpu  cur_state=4   # indices vary across kernels; lookup by type=gpu
  → thermal_pwrlevel=4
  → max_gpuclk=832000000
```

This is a recorded example of a GPU thermal latch. Because `cooling_device` indices vary across kernels, the module finds and caches the device by `type=gpu`. Under module control, the guard actively clears `cur_state` and `thermal_pwrlevel` to lift the latch; kernel-governed presets leave it untouched.

### WebUI Control Surface & Development Layout

- `control.sh snapshot` collects state. `control.sh set` validates and reads back each write. Full diagnostic exports are saved to the module's private `exports/` directory (capped at 20 files; review for privacy before sharing). The WebUI uses light polling, slows down in the background, and refreshes fully on first load and after writes.
- Local checks use Node.js 24, Python 3, Git and `unzip`. Run Linux simulation tests as an unprivileged user in an isolated environment without Android mounts. WebUI tests also need Playwright and Chromium (`CHROMIUM` overrides the executable path).

```sh
node build.mjs                             # build release/PianoMax-<version>.zip
node tools/ci-check.mjs                    # sh -n, LF, manifest and zip checks
python3 tests/runtime.py                   # simulated nodes (32 tests)
python3 tests/sustained.py                 # 60s sustained 10-item correction test
python3 tests/faults.py                    # 17 fault & boundary observations
node tests/web.cjs                         # WebUI regression tests
node tests/viewports.cjs                   # 4-viewport & theme checks
node tools/release-gate.mjs v1.0.0-beta.11 # check versions and download URL
node tools/release-check.mjs               # compare local zip, tag and published asset
```

```text
module/
  module.prop
  banner.png          module card banner
  post-fs-data.sh     clear stale boot state and writer locks
  service.sh          one-shot apply after boot
  boot-completed.sh   daemon self-heal
  tune.sh             apply / restore / status entry
  restore.sh          restore recorded values
  guard.sh            resident daemon
  status.sh           single-shot status collector
  piano_diag.sh       one-shot health check (read-only, eight sections)
  action.sh           module card button
  uninstall.sh
  customize.sh
  lib/common.sh       paths, logging, write counters
  lib/safety.sh       writer lock, zone checks, backoff and emergency decisions
  lib/apply.sh        every tunable write (shared by tune and guard)
  lib/thermal.sh      table backup, manifest checks, swap and reload
  lib/export.sh       status and private diagnostic export
  profile.sh          preset switching
  presets.txt         single source of truth for the five presets
  thermal/            per-preset tables (balanced / performance / extreme / overdrive)
  webroot/
    index.html
    control.sh        the WebUI's only control surface
```

</details>

## License

PolyForm Noncommercial License 1.0.0 ([LICENSE](LICENSE)). Free to use, modify and redistribute for personal, non-commercial purposes; any commercial use (paid ROMs, bundled commercial module packs) requires prior written permission. Required Notice: Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) in full before flashing. In short: this runs the device at high temperature and power points; you bear the risk.
