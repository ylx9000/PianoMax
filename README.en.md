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

- **Power save / Balanced / Performance / Extreme / Overdrive**. Fresh installations use **Balanced**. Selecting Overdrive applies sustained targets of CPU `3.53 / 4.32 GHz`, GPU `1100 MHz`, DDR `4761 MHz`, and LLCC `1211 MHz` without a timer.
- **Dual-channel active repin & GPU latch clearing**: the guard actively enforces both `cpu_limits` and `scaling_max_freq`, pins CPU/GPU minimum floors, locks `sconfig=-1`, and clears `cooling_device(type=gpu)` thermal latches.
- **Five-tab WebUI** with `nolimit` mode, Joyose suppression, CPU floor clocks, GPU `min_pwrlevel`, `cpuidle` disable, WALT `upmigrate`, one-tap cooldown unlock, ZRAM status & gentle reclaim, and live log viewer / 10-section diagnostic sweep / redacted 10-section remote diagnostic bundle TXT export (full thermal zones, cooling devices, `bus_dcvs`/LPM probing, filtered `dmesg`/`logcat`, and top-15 error aggregation). First-write snapshots are kept for clean restore, alongside 40-second boot-loop protection and OTA thermal pre-unlock.

> [!WARNING]
> Only for Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16–17 / HyperOS 3–4, KernelSU). **Selecting Overdrive enables `nolimit=1` and disables the guard’s software backoff and thermal tripwires.** Sustained high clocks increase heat, power consumption and battery stress. Beta 13 still needs on-device validation. [Read the risk notice before installing](DISCLAIMER.en.md).
>
> **Upgrading**  Turn the module off and confirm restoration first. Pending restore or apply markers block upgrades. A valid preset is retained. Overdrive keeps explicit no-limit opt-outs and the thermal policy choice. Other settings can be rebuilt from the preset. Selecting Overdrive again reapplies its defaults. [Release notes](release/RELEASE-NOTES-beta.13.md)

## Download & Install

<div align="center">

[![Download](https://img.shields.io/badge/Download-PianoMax--v1.0.0--beta.13.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.13/PianoMax-v1.0.0-beta.13.zip)

</div>

```text
KernelSU Manager → Modules → Install from storage → select the downloaded zip (do not extract or rename) → reboot
```

Older versions are on [Releases](https://github.com/ylx9000/PianoMax/releases). Toggle via the KernelSU module card action button or configure in the **WebUI**.

## WebUI Preview

Open the WebUI from KernelSU. The five tabs cover performance, thermals, memory, scheduling and system settings. PrismGlass uses an RGB displacement filter and refractive switches. The System tab includes a glass toggle and a choice of 145 locales. Review live readings and the audit log after changing settings.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/perf-light.png">
  <img src="docs/shots/en/perf-dark.png" width="49%" alt="Performance">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/thermal-light.png">
  <img src="docs/shots/en/thermal-dark.png" width="49%" alt="Thermals">
</picture>
</p>
<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/mem-light.png">
  <img src="docs/shots/en/mem-dark.png" width="49%" alt="Memory">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/sched-light.png">
  <img src="docs/shots/en/sched-dark.png" width="49%" alt="Scheduler">
</picture>
</p>
<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/sys-light.png">
  <img src="docs/shots/en/sys-dark.png" width="49%" alt="System">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/en/language-light.png">
  <img src="docs/shots/en/language-dark.png" width="49%" alt="Language picker">
</picture>
</p>
<p align="center"><sub>WebUI preview (v1.0.0-beta.13, rendered with synthetic device data)</sub></p>

## The Five Presets

Switching presets updates CPU / GPU ceilings and floors, DDR / LLCC targets, tripwires, thermal tables, and preset-specific flags. **Extreme** keeps thermal protection active; **Overdrive** locks full clocks without backoff.

| Preset | LITTLE | Prime | CPU floor | GPU cap / floor | DDR | LLCC | Silicon / Skin trip | Soft thermal |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 (powersave) | 1555200 | 1958400 | auto | 389 MHz / 12 | 1353000 | 533000 | 98 / 58 °C | kernel |
| 均衡 (balanced) | 2400000 | 2841600 | auto | 660 MHz / 12 | 3187000 | 933000 | 105 / 62 °C | kernel |
| 性能 (performance) | 3321600 | 3993600 | 1555200 / 1958400 | level 2 / 6 | 4224000 | 1066000 | 112 / 74 °C | 28-scene module |
| 极限 (extreme) | 3532800 | 4320000 | 2400000 / 2841600 | 1100 MHz / 3 | 4761000 | 1211000 | 116 / 82 °C | 28-scene (fused) |
| 狂暴 (overdrive) | 3532800 | 4320000 | 3532800 / 4320000 | 1100 MHz / 0 | 4761000 | 1211000 | 120 / 90 °C | 28-scene + nolimit |

- **Power save / Balanced** default to kernel thermal control. **Performance / Extreme / Overdrive** deploy 28 scene thermal tables by default on `piano` devices when `/data/vendor/thermal/config` exists.
- The GPU column lists the **ceiling**. Overdrive pins both limits to level 0 by default. Check the live power levels and `max_gpuclk` on the System tab.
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

- **Battery life?** There are no comparable on-device runs for this build yet. Start with Balanced for daily use and step up as needed.
- **Why won’t thermal takeover enable?** Power save does not offer takeover; the other presets require `ro.product.device=piano` and `/data/vendor/thermal/config`.
- **Why does the GPU show 389 MHz?** On Balanced the GPU can idle at 389 MHz with a 660 MHz cap. Check `thermal_pwrlevel` and `max_gpuclk` for thermal limits.
- **Why can’t I switch presets after the temperature drops below the tripwire?** In normal mode, after stepping down, silicon and skin must stay at least `3 / 2 °C` below their tripwires for **15 seconds** (`6 / 3 °C` for 15 seconds after a full restore). You can also tap `clear_trip` on the Thermal tab to clear the cooldown lock.
- **What if switching off returns `err:restore_failed`?** Look for `restore_failed` in the log, check the affected node or thermal table and retry. Keep `/data/adb/.pianomax/` intact for the original table and saved settings.

## Known Limitations

- Overdrive enables `nolimit=1` by default, turning off both software tripwires in the guard daemon; only hardware thermal shutdown remains active. Never run heavy load while charging.
- In normal mode both tripwires rely on the guard reading sensors. Neither works while the system hangs, panics, or the guard is down.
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

1. **Preset switch.** `profile.sh` reads `presets.txt`, snaps each cluster to the nearest available frequency and saves both to `.target`. Moving off Overdrive, stepping down from Extreme to Performance, or returning to kernel control runs `restore.sh` first to clear leftover high-tier pins. With the master switch off it only saves the settings.
2. **Apply.** Under module control, `lib/apply.sh` writes `cpu_limits`, `scaling_max_freq`, `scaling_min_freq`, `sconfig=-1`, and GPU power levels, and clears `cooling_device(type=gpu)` and `thermal_pwrlevel` thermal latches. Kernel-governed presets (Power save / Balanced) only write ceilings and leave system limits alone.
3. **Guard.** `guard.sh` checks both ceilings roughly once a second. Under module control it enforces targets in both directions and clears GPU latches; under kernel control it only lowers values above the target and leaves lower system limits intact. It checks `scaling_max_freq`; idle `scaling_cur_freq` plays no part.
4. **Restore.** Original node values and modes for this boot live in `/dev/.pianomax-values/` (refused optional writes leave no stale snapshot). Restore clears spoofing, reverts thermal tables, restores services and ordinary nodes including `scaling_min_freq` in pass 1, and restores `scaling_max_freq` in pass 2. Persistent `settings` keys and thermal backups live under `/data/adb/.pianomax/` and are cleared upon success.

After a successful write, a positive ceiling read-back up to the larger of the saved ceiling and the reported hardware maximum is accepted. The HAL may clamp the request.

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
- **How is a reload checked?** The module compares installed files byte for byte, polls the timestamp and size of `decrypt.txt`, and checks that `init.svc.mi_thermald` reports `running`.
- **What if a destination file was missing?** First swap records per-file `.absent` markers so restore removes only module-added files. Existing third-party files are backed up with SHA-256 verification before replacement.

### Temperature Policy

| Group | Sensors | Tripwire (Power save / Balanced / Performance / Extreme / Overdrive) |
| --- | --- | --- |
| Silicon | Dynamically matched `cpu-*`, `cpuss-*`, `gpuss-*`, `fgpuss-*` (primary sensors balanced across little/prime/cpuss) | `98 / 105 / 112 / 116 / 120 °C` |
| Skin | Dynamically matched `quiet_therm`, `wifi_therm`, `display_therm`, `backlight_therm`, `charger1_therm`, `conn_therm*`, `xo-therm`, etc. (excluding `*bcl*` and PMIC; falls back to `board_sensor_temp`) | `58 / 62 / 74 / 82 / 90 °C` |

- **Step down.** In normal mode (`nolimit=0`), at either tripwire the guard first lowers any `scaling_min_freq` above the new cap, then drops each cluster to 92% of its base cap rounded down to an available frequency. After 20 seconds above the threshold the next step is 84%. A further hot sample at step two triggers a restore attempt.
- **Immediate restore.** Overshooting either tripwire by at least `10 °C`, losing valid CPU, GPU or skin input (5 consecutive invalid samples), or failing to write or verify a lower cap can skip both steps.
- **Recovery.** Silicon and skin must stay at least `3 / 2 °C` below their respective tripwires for **15 seconds** to climb one step. After a full restore, re-applying requires margins of `6 / 3 °C` for **15 seconds**. Invalid samples or a gap longer than 3 seconds reset the timer. Overdrive defaults to `nolimit=1`, skipping software backoff and trip checks.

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

- `control.sh snapshot` collects state. `control.sh set` validates and reads back each write. The WebUI polls a light snapshot and requests a full refresh on first load and after writes. Leaving an untouched input sends no `set` request.
- Local checks use Node.js 24, Python 3, Git and `unzip`. WebUI tests also need Playwright and Chromium. Fetch the tag and sign into GitHub CLI before checking the published asset.

```sh
bash build.sh                              # build release/PianoMax-<version>.zip
node tools/ci-check.mjs                    # sh -n, LF, manifest and zip checks
python3 tests/runtime.py                   # simulated nodes
node tests/web.cjs                         # WebUI regression tests
node tools/check-locales.mjs
node tests/gestures.cjs
node tools/release-gate.mjs v1.0.0-beta.13  # check versions and download URL
node tools/release-check.mjs               # compare local zip, tag and published asset
```

```text
module/
  module.prop
  banner.png          module card banner
  post-fs-data.sh     clear stale boot state
  service.sh          one-shot apply after boot
  boot-completed.sh   daemon self-heal
  tune.sh             apply / restore / status entry
  restore.sh          restore recorded values
  guard.sh            resident daemon
  status.sh           single-shot status collector
  piano_diag.sh       one-shot health check (read-only, 10 sections)
  action.sh           module card button
  uninstall.sh
  customize.sh
  lib/common.sh       paths, logging, write counters
  lib/safety.sh       writer lock, zone checks and thermal decisions
  lib/apply.sh        every tunable write (shared by tune and guard)
  lib/thermal.sh      table backup, swap and reload
  lib/export.sh       status export
  profile.sh          preset switching
  presets.txt         single source of truth for the five presets
  thermal/            per-preset tables (balanced / performance / extreme / overdrive)
  webroot/
    index.html
    locales/          145 locale dictionaries and their index
    control.sh        the WebUI's only control surface
```

</details>

## License

PolyForm Noncommercial License 1.0.0 ([LICENSE](LICENSE)). Free to use, modify and redistribute for personal, non-commercial purposes; any commercial use (paid ROMs, bundled commercial module packs) requires prior written permission. Required Notice: Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) in full before flashing. In short: this runs the device at high temperature and power points; you bear the risk.
