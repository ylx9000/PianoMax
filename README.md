<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**小米平板 8 Pro（`piano` / SM8750P）专用 KernelSU 频控与温控调度模块（自带五页签原生 WebUI）**

[English](README.en.md) · 更新日志见 [CHANGELOG.md](CHANGELOG.md)

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/platform-Android%2016%E2%80%9317%20%2F%20HyperOS%203%E2%80%934-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **省电 / 均衡 / 性能 / 极限 / 狂暴**五档。新装默认**均衡**。主动选择**狂暴**后默认开启**无降档（`nolimit=1`）**，CPU 锁满 `3.53 / 4.32 GHz`、GPU 锁死 0 档（`1100 MHz`）、DDR `4761 MHz`、LLCC `1211 MHz`，不设倒计时。
- **双轨温控 + 四档 25 °C 温度伪装**。省电 / 均衡沿用原厂内核温控（GPU 受热限时自动延后并恢复）；性能 / 极限 / 狂暴部署 28 场景热表（`chattr +i`）并主动顶频、清除 GPU 热锁存；常规模式保留芯片 / 机身 / DDR 90 °C 三路保护，温控页提供默认关闭的四档 25 °C 温度伪装。
- **PrismGlass WebUI**。右上角点一下切换日夜，波纹走到一半再点一下，就从原处往回收。系统页可查日志、导出 10 节诊断 TXT，也可以给作者写邮件。

> [!WARNING]
> 仅支持小米平板 8 Pro（`piano` / SM8750P，Android 16–17 / HyperOS 3–4，KernelSU）。持续高频会显著增加发热、功耗和电池负担。实际频率受系统和硬件限制。Beta 14 待实机验证。[刷入前阅读风险告知](DISCLAIMER.md)。
>
> **升级提示**　旧版先关总开关并确认还原。存在 `.restore_pending` 或 `.applying` 时会中止安装。升级保留有效档位，按预设重建参数。**升级首启还原后保持关闭**，请在 WebUI 核对状态后再开启。[本版变化和升级说明](release/RELEASE-NOTES-beta.14.md)

## 下载与安装

<div align="center">

[![下载最新版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-PianoMax--v1.0.0--beta.14.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.14/PianoMax-v1.0.0-beta.14.zip)

</div>

```text
KernelSU 管理器 → 模块 → 从本地安装 → 选择下载到的 zip（文件名带版本号，不要解压或改名）→ 重启
```

| 情况 | 启动后的状态 |
| --- | --- |
| 首次安装 | 默认「均衡」，启动完成后尝试应用 |
| 覆盖升级模块 | 保留有效档位，首启还原并保持关闭，核对后再开启 |
| 检测到系统 OTA 版本变化 | 还原成功后重建「均衡」，保持关闭 |

只想查看状态时请打开 **WebUI**。模块卡片上的动作按钮会直接切换总开关。升级前若已关闭模块，不必为了升级重新开启。历史版本见 [Releases](https://github.com/ylx9000/PianoMax/releases)。

## WebUI 界面预览

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="日夜切换，入夜为蓝色波纹，转亮为金色波纹"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">日夜切换与连续点按 · MP4 · 7.9 秒</a></p>

从 KernelSU 模块卡片打开 WebUI。**性能、温控、内存、调度、系统**五页签，系统页可独立关闭液态玻璃。开启系统「减弱动态效果」后，主题直接切换。

点右上角地球图标或系统页「语言」，可跟随系统，也可以选简体中文、繁體中文、English、文言文、Pirate Speak。旧版已移除的语言会映射至相近的中文或英文选项，其余回到跟随系统。以下截图和视频均用模拟数据渲染。

<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/perf-light.png">
  <img src="docs/shots/perf-dark.png" width="49%" alt="性能页">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/thermal-light.png">
  <img src="docs/shots/thermal-dark.png" width="49%" alt="温控页">
</picture>
</p>
<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/mem-light.png">
  <img src="docs/shots/mem-dark.png" width="49%" alt="内存页">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/sched-light.png">
  <img src="docs/shots/sched-dark.png" width="49%" alt="调度页">
</picture>
</p>
<p align="center">
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/sys-light.png">
  <img src="docs/shots/sys-dark.png" width="49%" alt="系统页">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/shots/language-light.png">
  <img src="docs/shots/language-dark.png" width="49%" alt="语言选择">
</picture>
</p>
<p align="center"><sub>WebUI 界面示意（v1.0.0-beta.14，基于模拟设备数据渲染）</sub></p>

## 五个档位

CPU、DDR、LLCC 单位为 kHz。GPU 上限与底频用档位表示，数字越小，频率越高。每次切档会重载预设，手动调整的参数请在切档后重新核对。

| 档位 | 小核 | 大核 | CPU 底频 | GPU 上限档 / 底频档 | DDR | LLCC |
| --- | --- | --- | --- | --- | --- | --- |
| 省电 | 1555200 | 1958400 | 自动 | 10 (389 MHz) / 12 | 1353000 | 533000 |
| 均衡 | 2400000 | 2841600 | 自动 | 6 (660 MHz) / 12 | 3187000 | 933000 |
| 性能 | 3321600 | 3993600 | 1555200 / 1958400 | 2 / 6 | 4224000 | 1066000 |
| 极限 | 3532800 | 4320000 | 2400000 / 2841600 | 0 (1100 MHz) / 3 | 4761000 | 1211000 |
| 狂暴 | 3532800 | 4320000 | 3532800 / 4320000 | 0 (1100 MHz) / 0 | 4761000 | 1211000 |

**极限和狂暴有什么区别？** 两档上限相同且均部署 28 场景热表。极限留出动态调频空间并保留芯片 / 机身 / DDR 保护保险丝；狂暴将底频锁满并默认开启无降档（`nolimit=1`），守护跳过降档与过温还原并持续双通道顶频与秒清 GPU 热锁存（可在温控页手动关闭无降档）。省电与均衡档沿用原厂内核温控，GPU 受热限时延后补写并在解除后自动恢复。

## 温度保护

| 读数 | 默认触发值 | 默认恢复条件 |
| --- | --- | --- |
| 芯片（CPU / GPU） | 随档位预设（98–120 °C，可调 85–120 °C） | 低于阈值 3 °C（降档）/ 6 °C（还原） |
| DDR | 90 °C（固定） | 不高于 84 °C |
| 机身 / 辅助温区 | 随档位预设（58–90 °C，可调 45–90 °C） | 低于阈值 2 °C（降档）/ 3 °C（还原） |

常规模式（`nolimit=0`）下芯片或机身越线先分级降档（92% → 84% → 还原），DDR 越线立即释放底频，温度满足恢复条件并连续保持 15 秒即自动回升，也可在温控页一键解除冷却锁。**狂暴档默认开启无降档（`nolimit=1`），开启时上述软件保护均被跳过**；硬件级电池 / 充电 / BCL / PMIC 保护温区始终不参与修改。

## 常见问题

**选了狂暴，为什么没有满频？** 先看系统页的目标与实际回读，再看温控页和 `thermal_pwrlevel`。原厂温控、供电和驱动都可能限制上限。若提示温度读数不完整，请在系统页运行体检，检查 CPU、GPU、DDR 及辅助温区。缺少必要读数时不继续锁频。

**升级后总开关怎么关了？** 旧版可能留有系统设置或场景备份。首启先还原，成功后日志可见 `boot_recovery`。若出现 `restore_failed`、`scene conflict`、`orphan scene`，保持关闭，保留日志和 `/data/adb/.pianomax/`，不要删备份或重复应用。

**如何反馈？** 系统页 → 反馈问题 → 导出完整诊断日志 TXT，或点「给作者写邮件」。优先写入下载目录。请核对草稿正文、附件及隐私信息，邮件由你手动发送。附件没带上时可从下载目录手动添加。复制日志只复制当前筛选结果，原始日志可能含个人信息。

## 与其他模块同装（重要）

建议将 PianoMax 作为唯一的性能模块使用。不要与修改调频、热表、系统温控服务或调度器的模块同时启用。系统页冲突扫描只能提供线索。

## 已知限制

不同固件提供的温区名称、权限与节点可能不同。未在实机确认持续帧率、热稳定性、邮件客户端附件权限及跨固件还原。出现花屏、异常发热或重启时请停止负载并断开充电，待设备稳定后关闭模块并核对还原结果。

<details>
<summary>命令行、还原与本地构建</summary>

依次为列出档位、切到均衡、查看状态、还原并关闭。

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

`module/presets.txt` 保存五档目标，`lib/apply.sh` 应用参数，`lib/thermal.sh` 管理 28 场景热表（`manifest.v2`），`guard.sh` 采样、顶频与保护，`restore.sh` 还原。

使用 Node.js 24 运行 `node build.mjs`。发布前运行 `node tools/ci-check.mjs`、`python3 tests/runtime.py`、`node tests/web.cjs`、`node tests/gestures.cjs`。后两项需要 Playwright 与 Chromium。发布标签与 `module.prop`、`update.json` 必须一致。

</details>

## 许可

PolyForm Noncommercial License 1.0.0（[LICENSE](LICENSE)）。个人学习、研究、自用等非商业目的可自由使用、修改与再分发；未经作者另行书面授权不得用于任何商业目的（含付费 ROM、商业模块合集）。Required Notice: Copyright (c) 2026 ylx9000。

## 免责声明

刷入前请完整阅读 [DISCLAIMER.md](DISCLAIMER.md)。简单说：这会把设备跑在温度和功耗都很高的工作点上，损坏风险由使用者承担。
