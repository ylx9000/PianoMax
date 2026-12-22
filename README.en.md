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

- **Power Saver / Balanced / Performance / Extreme / Overdrive**. Fresh installs start on **Balanced**. Overdrive requests matching CPU floors and ceilings of `3.53 / 4.32 GHz`, GPU level 0 (`1100 MHz`), DDR `4761 MHz` and LLCC `1211 MHz`, with no timer.
- **Stock thermal control stays active on all five presets.** The guard releases performance requests at a trip point and resumes the selected preset after a sustained cooldown.
- **PrismGlass WebUI**. Tap the theme button again while the wave is moving to send it back. The System tab includes log filters, a 10-section TXT export and email feedback.

> [!WARNING]
> Xiaomi Pad 8 Pro (`piano` / SM8750P, Android 16–17 / HyperOS 3–4, KernelSU) only. Sustained high clocks increase heat, power draw and battery wear. Firmware and hardware can limit actual clocks. Beta 14 awaits on-device testing. [Read the risk notice before installing](DISCLAIMER.en.md).
>
> **Upgrading**　Turn the old module off and confirm restoration first. Pending `.restore_pending` or `.applying` markers block upgrades. Upgrades retain a valid preset and rebuild its settings. **The module stays off after first-boot recovery.** Check the WebUI before enabling it. [Release notes in Chinese](release/RELEASE-NOTES-beta.14.md)

## Download & Install

<div align="center">

[![Download](https://img.shields.io/badge/Download-PianoMax--v1.0.0--beta.14.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.14/PianoMax-v1.0.0-beta.14.zip)

</div>

```text
KernelSU Manager → Modules → Install from storage → select the downloaded zip (do not extract or rename) → reboot
```

| Installation | After boot |
| --- | --- |
| Fresh install | Starts on Balanced and attempts to apply it after boot |
| Module upgrade | Retains a valid preset, restores previous changes and stays off for review |
| Detected system OTA build change | Rebuilds Balanced after successful recovery and stays off |

Open the **WebUI** to check status. The module card action button toggles the module immediately. If it is already off, leave it off before upgrading. See [Releases](https://github.com/ylx9000/PianoMax/releases) for previous versions.

## WebUI Preview

<p align="center">
  <a href="https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.14/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="Light and dark theme transitions"></a>
</p>
<p align="center"><a href="https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.14/PianoMax-beta.14-theme.mp4">Theme switching and repeated taps · MP4 · 7.9 s</a></p>

Open the WebUI from KernelSU. Five tabs cover performance, thermals, memory, scheduling and system settings. Glass effects have their own switch. Reduced motion skips the wave.

Choose Follow System, 简体中文, 繁體中文, English, 文言文 or Pirate Speak from the globe or the System tab. Removed Chinese and English variants map to the closest supported option. Other discontinued choices revert to Follow System. The screenshots and video use simulated data.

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

CPU, DDR and LLCC values are in kHz. GPU limits are level numbers. Lower levels mean higher clocks. Switching presets reloads their defaults, so check manual adjustments afterwards.

| Preset | LITTLE | Prime | CPU floor | GPU cap / floor levels | DDR | LLCC |
| --- | --- | --- | --- | --- | --- | --- |
| 省电 (powersave) | 1555200 | 1958400 | auto | 10 (389 MHz) / 12 | 1353000 | 533000 |
| 均衡 (balanced) | 2400000 | 2841600 | auto | 6 (660 MHz) / 12 | 3187000 | 933000 |
| 性能 (performance) | 3321600 | 3993600 | 1555200 / 1958400 | 2 / 6 | 4224000 | 1066000 |
| 极限 (extreme) | 3532800 | 4320000 | 2400000 / 2841600 | 0 (1100 MHz) / 3 | 4761000 | 1211000 |
| 狂暴 (overdrive) | 3532800 | 4320000 | 3532800 / 4320000 | 0 (1100 MHz) / 0 | 4761000 | 1211000 |

**Extreme or Overdrive?** Both request the same ceilings. Extreme leaves room for dynamic scaling. Overdrive raises the floors to match the peaks. The guard restores a floor only when the current ceiling permits it and pauses these writes during a GPU thermal limit.

## Thermal Protection

| Sensor | Default trip | Default recovery |
| --- | --- | --- |
| CPU or GPU | Either reaches 95 °C | Both at or below 90 °C |
| DDR | 90 °C | At or below 85 °C |
| Auxiliary sensors | 55 °C | At or below 52 °C |

Chip and auxiliary thresholds can be set to 85–95 °C and 45–55 °C. Recovery margins are 5 °C and 3 °C respectively. DDR stays at 90 °C. All readings must stay within recovery limits for 15 continuous seconds. These are PianoMax thresholds. Firmware may intervene earlier. Auxiliary sensors do not directly measure case temperature.

## FAQ

**Why are my clocks below target?** Compare requested and actual clocks in System, then check temperatures and `thermal_pwrlevel`. Run diagnostics in System to check the sensors. Missing CPU, GPU, DDR or auxiliary data prevents continued pinning.

**Why is the module off after upgrading?** First boot restores older settings and scenes. Look for `boot_recovery`. If you see `restore_failed`, `scene conflict` or `orphan scene`, keep the module off and preserve the log and `/data/adb/.pianomax/` for recovery.

**How do I share a report?** In System, open **Report a problem** to export TXT or choose **Email the developer** to open a draft. Review personal information and check the attachment before sending. If needed, attach the exported file from Downloads. Copy only uses visible log results. Raw logs can contain sensitive data.

## Living with Other Modules (Important)

Use a single performance module. Avoid overlapping writes to frequency, scheduler and thermal settings. The conflict scan cannot detect every modification.

## Known Limitations

Sensors and writable controls vary by firmware. Sustained performance, heat, email attachment access and recovery across firmware builds need on-device verification. Stop workloads and unplug charging if the display corrupts, the device overheats or it reboots. Turn the module off and verify restoration when stable.

<details>
<summary>Command line, recovery and local builds</summary>

These commands list presets, switch to Balanced, show status and restore settings respectively.

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

`module/presets.txt` defines the five presets. `lib/apply.sh`, `guard.sh` and `restore.sh` handle application, monitoring and restoration. The four files in `module/thermal/` identify legacy tables during recovery only.

Build with Node.js 24 and `node build.mjs`. Run `node tools/ci-check.mjs`, `python3 tests/runtime.py`, `node tests/web.cjs` and `node tests/gestures.cjs`. The last two require Playwright and Chromium.

</details>

## License

PolyForm Noncommercial License 1.0.0 ([LICENSE](LICENSE)). Free to use, modify and redistribute for personal, non-commercial purposes; any commercial use (paid ROMs, bundled commercial module packs) requires prior written permission. Required Notice: Copyright (c) 2026 ylx9000.

## Disclaimer

Read [DISCLAIMER.en.md](DISCLAIMER.en.md) in full before flashing. In short: this runs the device at high temperature and power points; you bear the risk.
