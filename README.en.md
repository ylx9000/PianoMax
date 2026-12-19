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
![platform](https://img.shields.io/badge/platform-Android%2016%20%2F%20HyperOS%203-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **Five presets** cover Power save / Balanced / Performance / Extreme / Overdrive. Fresh installs start on **Overdrive**, locking CPU at `3.53 / 4.32 GHz`, GPU at `1100 MHz`, DDR `4761 MHz`, LLCC `1211 MHz`, with 28-scene thermal override, `dynamic_tj=1105105`, and `nolimit` mode enabled.
- **Dual-channel active repin & GPU latch clearing**: the guard actively enforces both `cpu_limits` and `scaling_max_freq`, pins CPU/GPU minimum floors, locks `sconfig=-1`, and clears `cooling_device(type=gpu)` thermal latches.
- **Five-tab WebUI** with `nolimit` mode, Joyose suppression, CPU floor clocks, GPU `min_pwrlevel`, `cpuidle` disable, WALT `upmigrate`, and one-tap cooldown unlock. First-write snapshots are kept for clean restore.

> [!WARNING]
> Only the Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16 / HyperOS 3, KernelSU) is supported. `beta.10` fixes all issues found in real-device `OS3.0.308.0.WPYCNXM` logs and factory image analysis, passing local CI and WebUI regression checks; the fixed package still needs on-device verification. Read the [disclaimer](DISCLAIMER.en.md) before flashing.
>
> **Upgrading?** Turn off the master switch in the old WebUI and verify restoration if active; upgrading automatically clears stale `.restore_pending` / `.tripped` locks. Reboot and check the preset and thermal mode. See the [release notes](release/RELEASE-NOTES-beta.10.md).

## Download & Install

<div align="center">

[![Download](https://img.shields.io/badge/Download-PianoMax--v1.0.0--beta.10.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.10/PianoMax-v1.0.0-beta.10.zip)

</div>

```text
KernelSU Manager → Modules → Install from storage → select the downloaded zip (do not extract or rename) → reboot
```

Older versions are on [Releases](https://github.com/ylx9000/PianoMax/releases). Toggle via the KernelSU module card action button or configure in the **WebUI**.

## WebUI Preview

Open from the KernelSU module card. Five tabs (**performance, thermal, memory, scheduler, system**) with automatic dark/light theme, read-back verification ("applied" / "snapped" / "clamped" / "not written"), per-parameter `?` explanation sheets, and a live filterable audit log viewer.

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

Switching presets updates CPU / GPU ceilings and floors, DDR / LLCC targets, tripwires, thermal tables, and preset-specific flags. **Extreme** keeps thermal protection active; **Overdrive** locks full clocks without backoff.

| Preset | LITTLE | Prime | CPU floor | GPU cap / floor | DDR | LLCC | Silicon / Skin trip | Soft thermal |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 (powersave) | 1555200 | 1958400 | auto | 389 MHz / 12 | 1353000 | 533000 | 90 / 50 °C | kernel |
| 均衡 (balanced) | 2400000 | 2841600 | auto | 660 MHz / 12 | 3187000 | 933000 | 100 / 55 °C | kernel |
| 性能 (performance) | 3321600 | 3993600 | 1555200 / 1958400 | level 2 / 6 | 4224000 | 1066000 | 108 / 68 °C | 28-scene module |
| 极限 (extreme) | 3532800 | 4320000 | 2400000 / 2841600 | 1100 MHz / 3 | 4761000 | 1211000 | 112 / 78 °C | 28-scene (fused) |
| 狂暴 (overdrive) | 3532800 | 4320000 | 3532800 / 4320000 | 1100 MHz / 0 | 4761000 | 1211000 | 120 / 90 °C | 28-scene + nolimit |

- **Power save / Balanced** default to kernel thermal control. **Performance / Extreme** use the module tables by default only when `ro.build.version.incremental` matches `OS3.0.309.0.WPYCNXM` or `3.0.309.0.WPYCNXM`. Other builds keep system thermal control when you switch presets.
- The GPU column is a **cap**. Idle clocks drop on demand. Check `max_gpuclk` on the System tab for the effective ceiling.
- The example below selects Balanced. Substitute `powersave`, `performance` or `extreme` for the other presets. The last command restores saved values and switches the module off.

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

- **Battery life?** There are no comparable on-device runs for this build yet. Start with Balanced and step up as needed.
- **Why is thermal control still with the kernel on Performance?** Check `ro.build.version.incremental`. On an unrecognised build the module skips the table swap. A manual takeover returns `err:unsupported_rom`.
- **Why does the GPU show 389 MHz?** On Balanced the GPU can idle at 389 MHz with a 660 MHz cap. Check `thermal_pwrlevel` and `max_gpuclk` for thermal limits.
- **Why can’t I switch presets after the temperature drops below the tripwire?** On Balanced, dropping from 100 °C to 99 °C is only the start. After a normal step down, silicon must stay at or below 92 °C and skin at or below 50 °C for two minutes to climb one step. If either rises above that, the timer starts over.
- **What if switching off returns `err:restore_failed`?** Look for `restore_failed` in the log, check the affected node or thermal table and retry. Keep `/data/adb/.pianomax/` intact for the original table and saved settings.

## Known Limitations

- The module leaves the GPU thermal latch alone. System limits can bring either CPU or GPU caps below the preset, even on Extreme.
- Both tripwires rely on the guard reading sensors. Neither works while the system hangs or the guard is down.
- Heavy memory stress can still trigger kernel OOM on the 8 GB model. Background processes are reclaimed first. This module does not rewrite the launcher's or SystemUI's `oom_score_adj`, so the system's own adj calculation decides whether the launcher survives.
- Full-speed power draw is significantly higher; use the original charger.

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

1. **Preset switch.** `profile.sh` reads `presets.txt`, snaps each cluster to the nearest available frequency and saves both to `.target`. With the master switch off it only saves the settings.
2. **Apply.** `lib/apply.sh` writes `scaling_max_freq` on both clusters and `max_pwrlevel` on the GPU, leaving `cpu_limits` and GPU thermal latching untouched.
3. **Guard.** `guard.sh` checks both ceilings roughly once a second. With Balanced targeting `2841600` on the prime cluster, the guard lowers `3513600` and leaves `2400000` alone. It checks `scaling_max_freq`. Idle `scaling_cur_freq` readings play no part.
4. **Restore.** Original node values for this boot live in `/dev/.pianomax-values/`. Persistent `settings` keys and the thermal table go under `/data/adb/.pianomax/`. Successful restores clear the corresponding records.

Thermal limits can change between request, read-back and restore. The module tracks the last request per CPU cluster and retains observed lower external ceilings, including on restore. Two writers requesting the same value are indistinguishable.

If a damaged profile blocks protection recovery, a successful explicit shutdown rebuilds Balanced and clears custom governor and spoof selections. The protection latch and continuous cooldown still apply, so re-enabling can return `err:cooling`. Do not remove the latch manually.

### Thermal Table Swap

The active scenario determines which table `mi_thermald` reads. Previous on-device tests saw `thermal-cgame.conf` loaded for games and `thermal-normal.conf` on return to the default scenario. PianoMax replaces only the latter.

| Item | Value |
| --- | --- |
| Build | `OS3.0.309.0.WPYCNXM` (also recognised without the `OS` prefix) |
| Module source | `thermal/{balanced,performance,extreme}/thermal-normal.conf` |
| Destination | `/data/vendor/thermal/config/thermal-normal.conf` |
| Backup | `/data/adb/.pianomax/thermal/` |
| Reload | `setprop ctl.restart mi_thermald` |

- **Balanced table.** Balanced defaults to kernel control; on the supported build you can opt into module control with this table. Power save has no takeover option.
- **How is a reload checked?** The module compares the installed file byte for byte, polls the timestamp and size of `decrypt.txt` and checks that `init.svc.mi_thermald` reports `running`. A reload alone cannot tell you which scenario is active.
- **What if the destination was empty?** The first swap records `absent` and restore removes the module’s own table. An existing third-party file is backed up and checked against SHA-256 before restore. If another writer replaces the table in the meantime, that replacement stays in place.

### Temperature Policy

| Group | Sensors | Tripwire by preset |
| --- | --- | --- |
| Silicon | CPU clusters, GPU, recognised PMIC junction sensors | 90 / 100 / 105 / 105 °C |
| Skin | Valid readings from zones `57 58 59 60 63 64 65 66 67 68` | 50 / 55 / 62 / 75 °C |

- **Step down.** At either tripwire each cluster drops to 88% of its base cap, rounded down to an available frequency. After 15 seconds above the threshold the next step is 78% of the base. A further hot sample at step two triggers a restore attempt.
- **Immediate restore.** Overshooting either tripwire by at least 3 °C, losing valid CPU, GPU or skin input, or failing to write or verify a lower cap can skip both steps.
- **Recovery.** Silicon and skin must stay at least 8 / 5 °C below their respective tripwires for 120 seconds to climb one step. After a full restore, re-applying requires margins of 15 / 8 °C for 120 seconds. Invalid samples or a gap longer than 3 seconds reset the timer.

### Temperature Spoof (Default Off · Four Tiers)

| Tier | Framework | Kernel |
| --- | --- | --- |
| Off | Release the module’s override | Clear emulation set by the module |
| Lock only | `cmd thermalservice override-status 0` | Leave `emul_temp` alone |
| Normal | Same override | Report 25 °C on eligible CPU / GPU zones |
| Max | Same override | Extend to the remaining eligible compute zones |

- **Zone selection.** The module filters zones by `type`, reserving skin zones and independent CPU / GPU inputs. Battery, charger, BCL, PMIC and unrecognised types are excluded, so the count varies with firmware.
- **Side effects.** A framework override changes the thermal status apps see. Normal and Max also affect processes reading `thermal_zone*/temp` and lower the skin tripwire by 3 °C. Returning to kernel control clears those two tiers. Leave spoofing off and read the [disclaimer](DISCLAIMER.en.md).

### GPU Latch Mechanism (Earlier Measurements)

```text
/sys/class/thermal/cooling_device37  type=gpu  cur_state=4
  → thermal_pwrlevel=4
  → max_gpuclk=832000000
```

These [earlier readings](https://github.com/ylx9000/PianoMax/blob/v1.0.0-beta.7/README.en.md) show a ceiling of 832 MHz even if Extreme is selected. Find the device by `type=gpu` as numbers vary across kernels. The module leaves `cur_state` under system control.

### WebUI Control Surface & Development Layout

- `control.sh snapshot` collects state. `control.sh set` validates and reads back each write. The WebUI polls a light snapshot and requests a full refresh on first load and after writes. Leaving an untouched input sends no `set` request.
- Local checks use Node.js 24, Python 3, Git and `unzip`. WebUI tests also need Playwright and Chromium. Fetch the tag and sign into GitHub CLI before checking the published asset.

```sh
bash build.sh                              # build release/PianoMax-<version>.zip
node tools/ci-check.mjs                    # sh -n, LF, manifest and zip checks
python3 tests/runtime.py                   # simulated nodes
node tests/web.cjs                         # WebUI regression tests
node tools/release-gate.mjs v1.0.0-beta.10  # check versions and download URL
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
  piano_diag.sh       one-shot health check (read-only, eight sections)
  action.sh           module card button
  uninstall.sh
  customize.sh
  lib/common.sh       paths, logging, write counters
  lib/safety.sh       writer lock, zone checks and thermal decisions
  lib/apply.sh        every tunable write (shared by tune and guard)
  lib/thermal.sh      table backup, swap and reload
  lib/export.sh       status export
  profile.sh          preset switching
  presets.txt         single source of truth for the four presets
  thermal/            per-preset tables (balanced / performance / extreme)
  webroot/
    index.html
    control.sh        the WebUI's only control surface
```

</details>

## License

PolyForm Noncommercial License 1.0.0 ([LICENSE](LICENSE)). Free to use, modify and redistribute for personal, non-commercial purposes; any commercial use (paid ROMs, bundled commercial module packs) requires prior written permission. Required Notice: Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) in full before flashing. In short: this runs the device at high temperature and power points; you bear the risk.
