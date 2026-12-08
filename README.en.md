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

- **Holds real ceilings under load**: Combines `cpu_limits`, GPU `cooling_device` unlatching, a 1 Hz ceiling guard daemon, and encrypted `/odm/etc` thermal table replacement to prevent stock throttling from dropping Prime cores to `1.78 GHz` within 20s or latching GPU at `660 MHz`.
- **Keeps hardware safety intact**: Only compute thermal zones are controlled; **battery, charger, BCL current limits, and PMIC junction protection remain factory**. Never kills `mi_thermald` (avoiding level-triggered `tsens` interrupt storms).
- **Ready out of the box**: Four presets (**Power save / Balanced / Performance / Extreme**), independent silicon & skin tripwires with staged back-off, optional 4-tier temperature spoofing (off by default), and a native WebUI with read-back verification.

> [!WARNING]
> Only the Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16 / HyperOS 3, KernelSU) is supported. A device check aborts every script on anything else, so nothing is modified.
> **Upgrading:** from the original `v1.0.0-beta`, remove the old module in KernelSU Manager first. From `v1.0.0-beta.4` / `beta.5` and later betas, flashing over the top works directly.

## Download & Install

<div align="center">

[![Download](https://img.shields.io/badge/Download-PianoMax--v1.0.0--beta.6.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.6/PianoMax-v1.0.0-beta.6.zip)

</div>

```text
KernelSU Manager → Modules → Install from storage → select the downloaded zip (do not extract or rename) → reboot
```

Older versions are on [Releases](https://github.com/ylx9000/PianoMax/releases). Toggle via the KernelSU module card action button or configure in the **WebUI**.

## WebUI Preview

Open from the KernelSU module card. Five tabs (**performance, thermal, memory, scheduler, system**) with automatic dark/light theme, read-back verification ("applied" / "clamped" / "not written"), per-parameter `?` explanation sheets, and a live filterable audit log viewer.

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

## The Four Presets

Switching applies a complete set of CPU / GPU / bus ceilings plus two thermal tripwires. Sliders remain adjustable afterwards until the next preset switch or re-apply.

| Preset | LITTLE | Prime | GPU cap | DDR | LLCC | Silicon trip | Skin trip | Soft thermal |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 (powersave) | 1555200 | 1958400 | 389 MHz | 1353000 | 533000 | 90 °C | 50 °C | kernel |
| 均衡 (balanced) | 2400000 | 2841600 | 660 MHz | 3187000 | 933000 | 100 °C | 55 °C | module |
| 性能 (performance) | 3072000 | 3513600 | 832 MHz | 4224000 | 1066000 | 105 °C | 62 °C | module |
| 极限 (extreme) | 3532800 | 4320000 | 1100 MHz | 4761000 | 1211000 | 105 °C | 75 °C | module |

- Every frequency snaps to a kernel-offered OPP ladder; preset switches include a 15-second thermal grace period before evaluating back-off.
- **Powersave** hands soft thermal control back to the kernel. The GPU column is a **cap** (idle clocks drop via `msm-adreno-tz`; verify `max_gpuclk` in WebUI).
- Shell usage:

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh powersave|balanced|performance|extreme"
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/tune.sh status|apply|restore"
```

## Living with Other Modules (Important)

PianoMax writes `cpu_limits`, `scaling_max_freq`, `scaling_governor`, thermal zone `mode`, GPU pwrlevel and cooling devices, DDR / LLCC `min_freq`, scheduler (`sched` / `walt`), memory (`min_free` / `extfrag` / `compaction`), and I/O tunables. **Treat PianoMax as the only performance module on the device:**

| Conflicting module type | Typical change | Symptom |
| --- | --- | --- |
| Performance-daemon modules ("game booster", "performance mode") | Also write cpu_limits / scaling_max_freq, or ship their own daemon | Two daemons contend for the ceiling; frequencies oscillate and no reading can be trusted |
| Thermal-masking scripts ("unplug thermal") | Disable battery / charger / BCL zones as well | PianoMax deliberately keeps hardware protection zones armed; once the other module disables them, the only remaining line of defence is the kernel critical trip, and a PMIC overtemperature means a black screen |
| mi_thermald killers | Replace mi_thermald with an empty script or kill it | tsens on this SoC is level-triggered: with nobody clearing the interrupt status the CPU services thousands of interrupts per second and the whole system stalls. PianoMax competes with the daemon instead of killing it |
| One-shot GPU clock "lockers" | Write thermal_pwrlevel / max_pwrlevel once at boot | msm-adreno-tz re-latches and the write decays within seconds; concurrent writers make the latch state unpredictable |
| Scheduler-tuning modules (sched / walt / uclamp) | Write the same nodes | Last writer wins; both UIs may show values that are not in force |
| Memory-tuning modules (min_free_kbytes / LRU) | Write the same /proc nodes | Same double-write situation; the winner depends on boot order |

If coexistence is unavoidable, disable the frequency and thermal portions of the other module first.

## FAQ

- **Battery life?** Extreme idles at roughly 1-2x the stock power draw; powersave and balanced are close to stock. Start on balanced.
- **Does this disable thermal protection?** Only the kernel governor on compute zones. Battery, charger, BCL and PMIC zones stay armed and `mi_thermald` keeps running. Temperature spoofing is a separate four-tier switch, off by default; while it is off, no node is touched.
- **Why does the GPU show 389 MHz?** Idle. The GPU has its own governor and only reaches the cap under load. Check `max_gpuclk` / `max_pwrlevel` to verify the cap.
- **Another performance module is installed: which one takes effect?** Whichever writes last. Running both is not supported.
- **Preset names changed after updating?** The beta names are now Power save / Balanced / Performance / Extreme. Old state files are recognised automatically; selecting a preset once completes the migration.

## Known Limitations

- `msm-adreno-tz` re-latches the GPU at any time; the daemon re-releases it every second and readings dip briefly right after a re-latch.
- On Extreme, sustained full load reaches the 105 °C silicon tripwire within 4–8 seconds. This follows from the thermal limits of the chassis; use Performance for sustained loads.
- Heavy memory stress can still trigger kernel OOM on the 8 GB model. Background processes are reclaimed first. This module does not rewrite the launcher's or SystemUI's `oom_score_adj`, so the system's own adj calculation decides whether the launcher survives.
- Full-speed power draw is significantly higher; use the original charger.

---

<details>
<summary>Technical Architecture & Measured Internals (Specs, Four Channels, Thermal Table Swap, Spoofing, GPU Latch, Layout)</summary>

### Specification

| Unit | Value | Note |
| --- | --- | --- |
| CPU LITTLE | 3532800 kHz | policy0, 6 cores, 16 OPPs |
| CPU prime | 4320000 kHz | policy6, 2 cores, 16 OPPs |
| GPU | 1100 MHz | requires thermal_pwrlevel 0 |
| DDR | 4761000 kHz | memlat and bwmon votes |
| LLCC | 1211000 kHz | memlat and bwmon votes |

### Four Channels, Not One

1. **cpu_limits is a command channel.** `/sys/devices/virtual/thermal/thermal_message/cpu_limits` always reads back empty, but a write there is the ceiling. Writing `scaling_max_freq` alone is overwritten by `mi_thermald` within two seconds; `cpu_limits` is not.
2. **Disabling a zone only stops the kernel.** Setting compute zones to `disabled` stops the kernel thermal governor from raising its cooling devices. `mi_thermald` is a userspace daemon writing `cpu_limits` directly and does not consult zone modes.
3. **The daemon is the third channel.** `guard.sh` reads the real ceiling every second and rewrites `cpu_limits` whenever it falls below the target. Measured on this device: without the guard, the ceiling slides from 3532800 to 1785600 within 20 seconds of disabling zones.
4. **Replacing the table is the fourth.** `mi_thermald` decides from an AES-encrypted thermal policy table in `/odm/etc`, not `/vendor/etc`. `lib/thermal.sh` swaps and reloads it.

### Thermal Table Swap

| Item | Value |
| --- | --- |
| Vendor location | `/odm/etc/thermal*.conf` (49 tables, one per scenario) |
| Deployed location | `/data/vendor/thermal/config/` |
| Encryption | AES-128-CBC, key = IV = `thermalopenssl.h` |
| Takes effect | overwrite the file, then restart the daemon (`setprop ctl.restart mi_thermald`) |
| Config dir | `0771 root:system`; `chattr -i` before writing, `+i` after so cloud control cannot revert it |

- The module ships three tables under `thermal/` (Balanced / Performance / Extreme; Power save hands policy back to the kernel).
- **Scene tables coexist**: `/sys/class/thermal/thermal_message/sconfig` (-1 default) switches to `thermal-cgame.conf` on 1 during gameplay and back to `thermal-normal.conf` on -1 (verified via `decrypt.txt` nanosecond mtime). Our table only occupies `thermal-normal.conf`; the other 48 scene tables stay factory.
- **Restore & verification**: Before the first swap, `/odm/etc` vendor tables are snapshotted into `.thermal_orig/` (skipping any file byte-identical to a shipped preset). Swaps poll `/data/vendor/thermal/decrypt.txt` nanosecond mtime (`thermal: daemon reloaded (table extreme stamped)` vs `thermal: no reload detected after restart`), and `piano_diag.sh` cross-checks `.thermal_mode` against deployed md5.

### Temperature Policy

| Family | Sensors | Tripwire (per preset) | Why |
| --- | --- | --- | --- |
| Silicon | CPU clusters, GPU, PMIC junction | 90 / 100 / 105 °C | full-load steady state is 90-105; shutdown is around 110 |
| Skin | quiet_therm, battery, charger, panel | 50 / 55 / 62 / 75 °C | hand feel and battery longevity |

Crossing a tripwire stages down: 88% of preset base → 78% → full factory restore with assertion paused. Once cooled for two minutes, one stage is restored every two minutes. `mi_thermald` is never killed because `tsens` is level-triggered and stopping it causes thousands of unhandled interrupts per second.

### Temperature Spoof (Default Off · Four Tiers)

| Tier | What it does | Zones | Sensors still real |
| --- | --- | --- | --- |
| Off | Touches nothing, releases the framework lock | 0 | all 57 |
| Lock only | `cmd thermalservice override-status 0` only | 0 | all 57 |
| Normal | framework lock + CPU/GPU clusters at 25 °C | 28 | 29 (DSP, storage, camera, video, PMIC junctions; chassis zones stay real) |
| Max | framework lock + every spoofable zone at 25 °C | 48 | 9 (8 PMIC junctions + battery) |

- **Two mechanisms**: Framework layer (`cmd thermalservice override-status 0` for in-game quality / Unity Adaptive Performance / `PowerManager.getThermalStatus`) and Kernel layer (`emul_temp` = 25000, mode 0200 write-only).
- **Never spoofed on any tier**: battery, charger, BCL current limit, PMIC junction (69–76, eight zones), wireless charging (77), and the 10 discrete chassis zones **57 58 59 60 63 64 65 66 67 68** (61 and 62 are outside the chassis set; 62 is `cpu_therm`).
- **Tiers & side effects**: At Max, only 9 real sensors remain (measured: only `pmih010x_lite_tz` / zone 71 runs warm; the rest sit in the 30s °C against 105 °C). `mi_thermald`'s `VIRTUAL-SENSOR` aggregates `cpu_therm` (weight 8) and sits at 25000 while `emul` is up. Any `emul` tier tightens the chassis tripwire by 3 °C; WebUI masks unobservable sensors as `—`; Powersave degrades any `emul` tier to `Lock only` and logs it. Tier switches and factory restores are idempotent. See [DISCLAIMER.en.md](DISCLAIMER.en.md).

### GPU Latch Mechanism (Measured)

```text
/sys/class/thermal/cooling_device37  type=gpu  cur_state=4
  → thermal_pwrlevel=4
  → max_gpuclk=832000000
```

Writing `thermal_pwrlevel`, `max_pwrlevel`, or `max_gpuclk` silently fails while latched. `cooling_device*/cur_state` (found by `type=gpu`) must be set to `0` before writing `devfreq/max_freq`. Measured: `cur_state 6 → 0` restores `max_gpuclk` from 660 MHz to 1100 MHz immediately.

### WebUI Control Surface & Development Layout

- `control.sh snapshot` returns 65 values in one process (48 in ~462 ms light poll; ~1989 ms full poll); `control.sh set` whitelists, bounds-checks, and reads back every write. Logs support level filtering (`all / action / back-off / spoof / fault`), 2s live tail, and `ui-action` audit lines.

```sh
bash build.sh                  # packages release/PianoMax-<version>.zip
node tools/release-check.mjs   # pre-publish check: local zip / tag / published asset (6 checks)
```

```text
module/
  module.prop
  banner.png          module card banner
  post-fs-data.sh     cold-boot GPU window
  service.sh          one-shot apply after boot
  boot-completed.sh   daemon self-heal
  tune.sh             apply / restore / status entry
  restore.sh          factory restore
  guard.sh            resident daemon
  status.sh           single-shot status collector
  piano_diag.sh       one-shot health check (read-only, eight sections)
  action.sh           module card button
  uninstall.sh
  customize.sh
  lib/common.sh       paths, logging, write counters
  lib/apply.sh        every tunable write (shared by tune and guard)
  lib/thermal.sh      encrypted mi_thermald table swap (see "Fourth channel")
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
