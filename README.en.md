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

- **Four profiles** with separate CPU, GPU and bus targets. Fresh installs start on Balanced under system thermal control.
- **Temperature supervision** checks live readings and records protection state across restarts. The WebUI distinguishes targets, observed limits and failures.

> [!WARNING]
> For Xiaomi Pad 8 Pro (piano), Android 16 / HyperOS 3 with KernelSU. This beta has been tested with simulated devices only. Read [the risks](DISCLAIMER.en.md) first. Before upgrading from older builds, restore settings in the old version and verify your system settings. After flashing, reboot and check the WebUI. Keep a recovery path available.

## Download & Install

<div align="center">

[![Download](https://img.shields.io/badge/Download-PianoMax--v1.0.0--beta.8.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.8/PianoMax-v1.0.0-beta.8.zip)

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

Switching profiles replaces stored targets. Effective limits can be lower under system control.

| Preset | LITTLE | Prime | GPU cap | DDR | LLCC | Silicon trip | Skin trip | Soft thermal |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 (powersave) | 1555200 | 1958400 | 389 MHz | 1353000 | 533000 | 90 °C | 50 °C | kernel |
| 均衡 (balanced) | 2400000 | 2841600 | 660 MHz | 3187000 | 933000 | 100 °C | 55 °C | kernel |
| 性能 (performance) | 3072000 | 3513600 | 832 MHz | 4224000 | 1066000 | 105 °C | 62 °C | module |
| 极限 (extreme) | 3532800 | 4320000 | 1100 MHz | 4761000 | 1211000 | 105 °C | 75 °C | module |

[Historical measurements and design notes for beta.7](https://github.com/ylx9000/PianoMax/blob/v1.0.0-beta.7/README.en.md)

### Protection and restore

- Performance and Extreme request a custom thermal table only on OS3.0.309.0.WPYCNXM. Other firmware uses system control. The module only manages thermal-normal.conf and keeps recovery data in /data/adb/.pianomax. A reload signal cannot prove which scene is active.
- On threshold crossing the guard requests lower CPU ceilings, first 88% and then 78% of the target, rounded down. A severe excursion, missing critical readings, unavailable frequency steps or failed limits can trigger immediate rollback. Each recovery requires 120 seconds of continuous valid cooling. Writes are blocked during protection.
- GPU cooling limits are respected. Real clocks vary with workload. The optional temperature override can distort readings. Keep it off. Eligible sensors depend on the ROM. Emulation reduces the effective skin threshold by 3 °C.
- Restore reapplies saved settings and kernel values recorded during this boot. An incomplete restore needs a retry. Avoid other tuning modules. Before uninstalling, turn PianoMax off and verify system settings. Old versions cannot supply a snapshot of the original values.

### Example commands

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

## Local validation

Use Node.js 24, Python 3, Git and unzip. The WebUI test also needs Playwright and Chromium. Run release-check only after publication, with the release tag fetched and GitHub CLI authenticated.

```sh
node tools/ci-check.mjs
python3 tests/runtime.py
node tests/web.cjs
node tools/release-gate.mjs v1.0.0-beta.8
node tools/release-check.mjs
```

## License

PolyForm Noncommercial License 1.0.0 ([LICENSE](LICENSE)). Free to use, modify and redistribute for personal, non-commercial purposes; any commercial use (paid ROMs, bundled commercial module packs) requires prior written permission. Required Notice: Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) in full before flashing. In short: this runs the device at high temperature and power points; you bear the risk.
