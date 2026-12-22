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

- **Power save / Balanced / Performance / Extreme / Overdrive**. Fresh installations start on **Balanced**. Selecting **Overdrive** enables **`nolimit=1`** by default and holds sustained targets of CPU `3.53 / 4.32 GHz`, GPU `1100 MHz` (level 0), DDR `4761 MHz`, and LLCC `1211 MHz` without a timer.
- **Dual-track thermal control, dual-channel repin & GPU latch clearing**: Power save and Balanced keep stock kernel thermal control (deferring GPU writes while thermally limited and reapplying once clear); Performance, Extreme, and Overdrive deploy 28 scene thermal tables (`manifest.v2` + `chattr +i`), enforce both `cpu_limits` and `scaling_max_freq` every second, hold `sconfig=-1`, and clear `cooling_device(type=gpu)` latches. Standard modes retain Silicon / Skin / DDR 90 °C three-way protection, plus an opt-in 4-tier 25 °C temperature spoof on the Thermal tab.
- **Five-tab PrismGlass WebUI**: day/night theme wave animation (tapping mid-wave reverses cleanly; tapping once visually covered relaunches outward), 5 streamlined locales, `nolimit` toggle, Joyose suppression, CPU/GPU floors, `cpuidle` disable, WALT governor & upmigrate tuning, one-tap cooldown unlock, ZRAM status & gentle reclaim, live log viewer, one-tap email feedback, and redacted 10-section diagnostic TXT export. First-write snapshots (including file modes) ensure clean restore alongside 40-second boot-loop protection and OTA thermal pre-unlock.

> [!WARNING]
> Only for Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16–17 / HyperOS 3–4, KernelSU). **Selecting Overdrive enables `nolimit=1` by default and disables the guard's software backoff and thermal tripwires.** Sustained high clocks significantly increase heat, power draw, and battery stress. Beta 14 still requires on-device validation. [Read the risk notice before installing](DISCLAIMER.en.md).
>
> **Upgrading**  Turn the module off and confirm restoration first. Pending `.restore_pending` or `.applying` markers abort overwrite upgrades to protect backups. Valid presets are preserved (Overdrive also keeps explicit `nolimit=0` and thermal policy choices). **The first boot after an upgrade restores first and stays off** until you verify state and re-enable in WebUI. [Release notes](release/RELEASE-NOTES-beta.14.md)

## Download & Install

<div align="center">

[![Download](https://img.shields.io/badge/Download-PianoMax--v1.0.0--beta.14.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.14/PianoMax-v1.0.0-beta.14.zip)

</div>

```text
KernelSU Manager → Modules → Install from storage → select the downloaded zip (do not extract or rename) → reboot
```

| Scenario | State after boot |
| --- | --- |
| Fresh install | Defaults to Balanced and applies after boot completes |
| Overwrite upgrade | Keeps valid preset & explicit opt-outs; restores on first boot and stays off |
| System OTA version change detected | Pre-unlocks thermal tables, restores cleanly, rebuilds Balanced, and stays off |

Older versions are on [Releases](https://github.com/ylx9000/PianoMax/releases). Open the **WebUI** to inspect state; the module card action button directly toggles the master switch.

## WebUI Preview

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="Day and night theme wave: blue ripple into dark, golden ripple into light"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">Watch full day/night wave demo · MP4 · 7.9 s</a></p>

Open the WebUI from KernelSU. The five tabs (**Performance, Thermals, Memory, Scheduler, System**) use a PrismGlass refractive dock and liquid switches, with a glass toggle on the System tab. Tapping the theme button radiates a blue wave into dark mode and a golden wave into light mode—tapping again mid-wave (`< 65%`) reverses from the current radius, while tapping once visually covered (`≥ 65%`) settles and launches a fresh outward wave. Reduced Motion switches immediately.

Tap the globe button or **Language** on the System tab to follow the system or choose among Simplified Chinese, Traditional Chinese, English, Classical Chinese, and Pirate Speak (legacy Chinese/English variants migrate automatically). Review live read-backs and the audit log after changing any parameter.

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
<p align="center"><sub>WebUI preview (v1.0.0-beta.14, rendered with synthetic device data)</sub></p>

## The Five Presets

Switching presets updates CPU / GPU ceilings and floors, default governor, DDR / LLCC targets, tripwires, thermal tables, and preset-specific flags. **Performance** defaults to `walt` so `policy*/walt/*` dynamic scaling stays active; **Extreme** pins full ceilings while keeping three-way thermal protection; **Overdrive** locks full clocks without backoff.

| Preset | LITTLE (kHz) | Prime (kHz) | CPU floor | Default gov | GPU cap / floor | DDR (kHz) | LLCC (kHz) | Silicon / Skin trip | Soft thermal |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 (powersave) | 1555200 | 1958400 | auto | stock | 10 (389 MHz) / 12 | 1353000 | 533000 | 98 / 58 °C | kernel |
| 均衡 (balanced) | 2400000 | 2841600 | auto | stock | 6 (660 MHz) / 12 | 3187000 | 933000 | 105 / 62 °C | kernel |
| 性能 (performance) | 3321600 | 3993600 | 1555200 / 1958400 | `walt` | 2 / 6 | 4224000 | 1066000 | 112 / 74 °C | 28-scene module |
| 极限 (extreme) | 3532800 | 4320000 | 2400000 / 2841600 | `performance` | 0 (1100 MHz) / 3 | 4761000 | 1211000 | 116 / 82 °C | 28-scene (fused) |
| 狂暴 (overdrive) | 3532800 | 4320000 | 3532800 / 4320000 | `performance` | 0 (1100 MHz) / 0 | 4761000 | 1211000 | 120 / 90 °C | 28-scene + nolimit |

- **Power save / Balanced** default to kernel thermal control, deferring GPU level writes during active thermal limits and reapplying automatically once cleared. **Performance / Extreme / Overdrive** deploy 28 scene thermal tables on `piano` when `/data/vendor/thermal/config` is present.
- Lower GPU level numbers mean higher clocks (level 0 = `1100 MHz`). Overdrive pins both GPU limits to level 0 by default; check live power levels and `max_gpuclk` on the System tab.
- The example below selects Balanced. Substitute `powersave`, `performance`, `extreme`, or `overdrive` for other presets. The final command restores saved values and turns the module off.

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

## Living with Other Modules (Important)

**Use PianoMax as your only performance module.** Another daemon can overwrite a node immediately after the WebUI reads it back, and on restore PianoMax can only put back the value it recorded before its own first write. The built-in conflict scan on the System tab provides hints only.

| Conflicting module type | Typical change | Symptom |
| --- | --- | --- |
| Performance daemons and game boosters | Write `scaling_max_freq` or `cpu_limits` | The two daemons keep moving the ceiling in opposite directions |
| Thermal masking scripts | Disable battery / charger / BCL zones | PianoMax leaves these zones alone and cannot undo another script's changes |
| `mi_thermald` killers | Kill or replace the service | Reload verification fails and the guard attempts to restart the service and restore settings |
| GPU clock lockers | Write `max_pwrlevel` or cooling devices | The preset, effective cap and current clock can all disagree |
| Scheduler modules (sched / walt / uclamp) | Write the same nodes | Both UIs can show stale values |
| Memory tuning (`min_free_kbytes` / LRU) | Write the same `/proc` nodes | Final values depend on boot order |

If coexistence is unavoidable, disable the frequency and thermal portions of the other module first.

## FAQ

- **Battery life?** There are no comparable on-device runs for this build yet. Start with Balanced for daily use and step up as needed.
- **Why won't thermal takeover enable?** Power save does not offer takeover; the other presets require `ro.product.device=piano` and `/data/vendor/thermal/config`.
- **Why does the GPU show 389 MHz?** Distinguish live clock from ceiling. Balanced can idle at 389 MHz with a 660 MHz cap; check `thermal_pwrlevel` and `max_gpuclk` for thermal limits.
- **Why can't I switch presets after temperatures drop below the tripwire?** In normal mode (`nolimit=0`), after stepping down, silicon and skin must stay at least `3 / 2 °C` below their tripwires for **15 seconds** (`6 / 3 °C` and DDR `≤ 84 °C` for 15 seconds after a full restore). Once cool, you can also clear the cooldown lock on the Thermal tab.
- **Why is the master switch off after upgrading?** Overwrite upgrades schedule a first-boot restore (`boot_recovery` in logs) and remain off so you can verify state before re-enabling.
- **What if switching off returns `err:restore_failed`?** Search the log for `restore_failed`, inspect the affected node or thermal table, and retry restore. Keep `/data/adb/.pianomax/` intact for original backups.
- **How do I report an issue?** Open **System → Feedback** to export the 10-section diagnostic TXT or tap **Email the author** (attaches the TXT when supported, or falls back to a redacted inline log summary). Review the draft before sending.

## Known Limitations

- Overdrive enables `nolimit=1` by default, turning off Silicon / Skin / DDR software tripwires in the guard daemon; only hardware thermal shutdown remains active. Never run heavy load while charging.
- In normal mode all software protections rely on the guard reading sensors; none work while the system hangs, panics, or the guard is down.
- Heavy memory stress can still trigger kernel OOM on the 8 GB model. Background processes are reclaimed first; this module does not modify launcher or SystemUI `oom_score_adj`.
- Sensor names, permissions, and nodes can vary across firmware builds. Full-speed power draw rises markedly; use the original charger and adequate active cooling.

---

<details>
<summary>Technical Architecture & Details (Specs, CPU Caps, WALT Scheduler, 28-Scene Thermal Swap, Three-Way Protection, Spoofing, GPU Latch, Layout)</summary>

### Specification

| Unit | Ceiling | Note |
| --- | --- | --- |
| CPU LITTLE | 3532800 kHz | `policy0`, 6 cores, 16 OPPs |
| CPU prime | 4320000 kHz | `policy6`, 2 cores, 16 OPPs |
| GPU | 1100 MHz | level 0, subject to `thermal_pwrlevel` |
| DDR | 4761000 kHz | `memlat` / `bwmon` votes (safe bidirectional clamp) |
| LLCC | 1211000 kHz | `memlat` / `bwmon` votes (upward-only `max_freq` clamp) |

### How Caps Are Maintained & Restored

1. **Preset switch (`profile.sh`).** Reads `presets.txt`, snaps both clusters to available frequencies, and saves `.target`. Moving off Overdrive, stepping down from Extreme to Performance, or returning to kernel control runs `restore.sh` first to clear leftover pins. With the master switch off it only saves settings.
2. **Apply (`lib/apply.sh`).** Under module control it writes `cpu_limits`, `scaling_max_freq`, `scaling_min_freq`, `sconfig=-1`, `dynamic_tj=1105105`, and GPU levels, quiets `metis`/`migt`/`glk`/`mi_game`, disables `perfmgr_enable` and `core_ctl`, and clears `cooling_device(type=gpu)` and `thermal_pwrlevel` latches. Kernel-governed presets (Power save / Balanced) only write ceilings and respect stock thermal limits.
3. **WALT scheduler details.** `/proc/sys/walt/sched_boost` uses a single refcount vote (`1` on apply with a flag, `-1` on restore, never stored in regular snapshots); `sched_upmigrate` / `sched_downmigrate` (and `group` variants) obey the kernel `down <= up` invariant in both directions (lower `down` first when decreasing, raise `up` first when increasing or restoring); Performance defaults to `walt` so `policy*/walt/*` tunables apply, and non-universal WALT sysctls use optional writes to avoid false failures across builds.
4. **Guard (`guard.sh`).** Polls roughly once per second. Under module control it enforces targets in both directions with zero redundant writes in steady state and clears GPU latches; under kernel control it only lowers ceilings above target and applies deferred GPU limits once thermal throttling clears. It checks `scaling_max_freq`; idle `scaling_cur_freq` is ignored.
5. **Restore (`restore.sh`).** Original boot-time node values and permissions are stored in `/dev/.pianomax-values/` (refused optional writes leave no dirty snapshots). Restore runs in strict order: clear spoof → revert 28 scene thermal tables → release `sched_boost` vote → restore GPU pair and WALT `up` before `down` → restore services and ordinary nodes (`scaling_min_freq`) → restore `scaling_max_freq` last. Persistent `settings` and thermal backups live in `/data/adb/.pianomax/` and are removed after verified restore.

### 28-Scene Thermal Table Swap

`mi_thermald` loads different `thermal-*.conf` files per active scene. PianoMax deploys the selected preset table across the 28 scene files in `T_SCENES` (covering all 23 China stock scene tables across HyperOS 3/4 plus common mapped tables; `thermal-boost.conf` is untouched), records checksums in `manifest.v2`, and applies `chattr +i` to prevent cloud overwrites.

| Item | Value |
| --- | --- |
| Requirement | `ro.product.device=piano` and `/data/vendor/thermal/config` present |
| Module source | `thermal/{balanced,performance,extreme,overdrive}/thermal-normal.conf` |
| Destination | `/data/vendor/thermal/config/` (28 scene files) |
| Backup | `/data/adb/.pianomax/thermal/` (with `manifest.v2`) |
| Reload | `setprop ctl.restart mi_thermald` |

- **Balanced table.** Balanced defaults to kernel control; you can opt into module control with this table manually. Power save has no takeover option.
- **Reload check.** Compares deployed files byte-for-byte, polls `decrypt.txt` updates or `mi_thermald` PID turnover, and verifies `init.svc.mi_thermald=running`.
- **Missing & foreign file protection.** Records `.absent` markers for files absent before swap so restore removes only module-added files; existing files are backed up with SHA-256 verification before replacement.

### Three-Way Temperature Policy (Silicon / Skin / DDR)

| Group | Sensors | Default tripwire (Power save / Balanced / Performance / Extreme / Overdrive) | Recovery (15 s sustained) |
| --- | --- | --- | --- |
| Silicon | Dynamically matched `cpu-*`, `cpuss-*`, `gpuss-*`, `fgpuss-*` (balanced primary sensors reserved) | `98 / 105 / 112 / 116 / 120 °C` (tunable `85–120 °C`) | `3 °C` below trip (backoff) / `6 °C` (restore) |
| DDR | Dynamically matched `ddr` / `ddr-*` | `90 °C` (fixed; missing reading blocks apply) | `≤ 84 °C` |
| Skin / aux | Dynamically matched `quiet_therm`, `wifi_therm`, `display_therm`, `backlight_therm`, `charger1_therm`, `conn_therm*`, `xo-therm`, etc. (excluding `*bcl*` and PMIC; falls back to `board_sensor_temp`) | `58 / 62 / 74 / 82 / 90 °C` (tunable `45–90 °C`) | `2 °C` below trip (backoff) / `3 °C` (restore) |

- **Graded backoff & hard fuse.** In normal mode (`nolimit=0`), crossing silicon or skin tripwires lowers any `scaling_min_freq` above the new cap and drops ceilings to `92%` of base, then `84%` after 20 s, then full restore. Overshooting by `≥ 10 °C`, DDR reaching `90 °C`, or 5 consecutive invalid samples triggers an immediate restore.
- **No-throttling mode.** Overdrive defaults to `nolimit=1`, bypassing software backoff and tripwires; toggleable at any time on the Thermal tab.

### Temperature Spoof (Default Off · Four Tiers)

| Tier | Framework | Kernel |
| --- | --- | --- |
| Off | Release the module's override | Clear emulation written by the module |
| Lock only | `cmd thermalservice override-status 0` | Leave `emul_temp` untouched |
| Normal | Same override | Write `25 °C` to eligible CPU / GPU zones |
| Max | Same override | Extend to remaining eligible compute zones |

- **Zone selection.** Filters zones dynamically by `type`, preserving skin zones and independent primary CPU / GPU sensors. Battery, charger, BCL, PMIC, and unrecognised zones are never spoofed.
- **Side effects.** Framework lock alters thermal status seen by apps; Normal and Max also affect processes reading `thermal_zone*/temp`. Returning to kernel control clears both tiers. See [DISCLAIMER.en.md](DISCLAIMER.en.md).

### GPU Latch Mechanism

```text
/sys/class/thermal/cooling_device37  type=gpu  cur_state=4   # indices vary across kernels; located by type=gpu
  → thermal_pwrlevel=4
  → max_gpuclk=832000000
```

Because `cooling_device` indices vary across kernels, the module discovers and caches the node by `type=gpu`. Under module control, the guard actively clears `cur_state` and `thermal_pwrlevel` to lift the latch; kernel-governed presets leave it untouched.

### WebUI Control Surface, Build & Module Layout

- `control.sh snapshot` collects state and `control.sh set` validates and reads back every write. The WebUI polls a light snapshot and fetches full state on load and after writes.
- Local builds and checks require Node.js 18+, Python 3, Git, and `unzip`; WebUI regression tests also require Playwright and Chromium.

```sh
node build.mjs                             # build release/PianoMax-<version>.zip
node tools/ci-check.mjs                    # sh -n, LF, 5-locale & byte-exact zip checks
python3 tests/runtime.py                   # 49 simulated-node backend integration tests
node tests/web.cjs                         # WebUI Chromium regression
node tests/gestures.cjs                    # gesture, 5-locale & day/night wave tests
node tools/release-gate.mjs v1.0.0-beta.14 # verify version, update.json & release notes
```

```text
module/
  module.prop
  banner.png          module card banner
  post-fs-data.sh     boot-loop guard, OTA thermal pre-unlock & cold-boot GPU ladder
  service.sh          boot recovery check & one-shot apply
  boot-completed.sh   KernelSU / APatch daemon watchdog
  tune.sh             on / off / apply / restore / status entry
  restore.sh          ordered restore of recorded values & permissions
  guard.sh            resident daemon (sampling, repin, backoff, DDR fuse)
  status.sh           single-shot state & sensor collector
  piano_diag.sh       read-only 10-section diagnostic sweep
  action.sh           module card quick master toggle
  uninstall.sh        automatic restore & cleanup before removal
  customize.sh        install checks, config migration & first-boot restore marker
  lib/common.sh       paths, logging, atomic writes & state rebuild
  lib/safety.sh       writer lock, dynamic zone classification & thermal decisions
  lib/apply.sh        all kernel, WALT, GPU, bus & thermal zone writes
  lib/thermal.sh      28-scene thermal backup, manifest.v2 swap & reload check
  lib/export.sh       10-section diagnostic export & privacy redaction
  lib/mail.sh         one-tap email draft composer with attachment/inline fallback
  profile.sh          five-preset switcher
  presets.txt         single source of truth for the five presets
  thermal/            per-preset tables (balanced / performance / extreme / overdrive)
  webroot/
    index.html        PrismGlass 5-tab WebUI
    locales/          5 streamlined locale dictionaries (364 keys) & index
    control.sh        the WebUI's only control surface & audit entry
```

</details>

## License

PolyForm Noncommercial License 1.0.0 ([LICENSE](LICENSE)). Free to use, modify and redistribute for personal, non-commercial purposes; any commercial use (paid ROMs, bundled commercial module packs) requires prior written permission. Required Notice: Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) in full before flashing. In short: this runs the device at high temperature and power points; you bear the risk.
