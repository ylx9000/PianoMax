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
![platform](https://img.shields.io/badge/platform-Android%2016%20%2F%20HyperOS%203-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **四个档位**提供不同的 CPU、GPU 和总线目标，新装默认均衡，由系统管理温控。
- **温度保护**检查实际读数，守护重启后保留降档与冷却状态。WebUI 区分目标上限、实际读数和操作失败。

> [!WARNING]
> 仅适用于小米平板 8 Pro（piano），Android 16 / HyperOS 3，KernelSU。本版仅通过模拟设备测试，刷入前请先读[风险说明](DISCLAIMER.md)，确认具备恢复能力。升级前先用旧版恢复参数并核对系统设置，安装后重启并检查 WebUI。

## 下载与安装

<div align="center">

[![下载最新版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-PianoMax--v1.0.0--beta.8.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.8/PianoMax-v1.0.0-beta.8.zip)

</div>

```text
KernelSU 管理器 → 模块 → 从本地安装 → 选择下载到的 zip（文件名带版本号，不要解压或改名）→ 重启
```

历史版本见 [Releases](https://github.com/ylx9000/PianoMax/releases)。安装后可通过模块卡片动作按钮开关，或直接打开模块 **WebUI** 调节。

## WebUI 实机界面

从 KernelSU 模块卡片打开，包含 **性能、温控、内存、调度、系统** 五个页签，支持明暗主题自适应、写入后真实回读状态（「已生效」「被钳制」「未写入」）、参数说明弹层（`?`）与实时审计日志过滤。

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
<img src="docs/shots/mem-dark.png" width="32%" alt="内存页">
<img src="docs/shots/sched-dark.png" width="32%" alt="调度页">
<img src="docs/shots/sys-dark.png" width="32%" alt="系统页">
</p>
<p align="center"><sub>WebUI 界面示意（截自早期版本）</sub></p>

## 四个档位

切档会重置档位目标。手动修改的 CPU 上限和绊线保存在本地，重新应用会读取这些值。系统可能进一步降低上限。

| 档位 | 小核 | 大核 | GPU 上限 | DDR | LLCC | 芯片绊线 | 机身绊线 | 软温控 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 | 1555200 | 1958400 | 389 MHz | 1353000 | 533000 | 90 °C | 50 °C | 交还内核 |
| 均衡 | 2400000 | 2841600 | 660 MHz | 3187000 | 933000 | 100 °C | 55 °C | 交还内核 |
| 性能 | 3072000 | 3513600 | 832 MHz | 4224000 | 1066000 | 105 °C | 62 °C | 模块接管 |
| 极限 | 3532800 | 4320000 | 1100 MHz | 4761000 | 1211000 | 105 °C | 75 °C | 模块接管 |

[beta.7 历史实测与技术说明（仅适用于旧版）](https://github.com/ylx9000/PianoMax/blob/v1.0.0-beta.7/README.md)

### 保护与恢复

- 性能和极限档在 OS3.0.309.0.WPYCNXM 上请求模块热表，其他固件退回系统温控。模块只管理 thermal-normal.conf，持久恢复数据位于 /data/adb/.pianomax。检测到服务重载也不能证明当前场景使用哪张表。
- 温度越线后，守护依次尝试基准上限的 88% 和 78%，向下对齐到可用频点。严重越线、关键组失联、频点缺失或降档失败可直接触发恢复。每次恢复都需要连续 120 秒的有效冷却。保护期间拒绝切档和手动调参。
- GPU 遵循系统冷却限制。瞬时频率随负载变化。温度伪装会影响系统或应用判断，建议保持关闭。可用温区取决于 ROM，内核伪装会把机身有效绊线收紧 3°C。
- 关闭时恢复已记录的系统设置和本次开机保存的节点原值。恢复未完成时请查看日志并重试，卸载前先关闭并核对结果。旧版无法提供安装前的快照。避免与其他调度和温控模块混用。

### 命令示例

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

## 本地验证

使用 Node.js 24、Python 3、Git 和 unzip。WebUI 测试还需要 Playwright 和 Chromium。发布完成后，获取对应标签并登录 GitHub CLI，再运行 release-check。

```sh
node tools/ci-check.mjs
python3 tests/runtime.py
node tests/web.cjs
node tools/release-gate.mjs v1.0.0-beta.8
node tools/release-check.mjs
```

## 许可

PolyForm Noncommercial License 1.0.0（[LICENSE](LICENSE)）。个人学习、研究、自用等非商业目的可自由使用、修改与再分发；未经作者另行书面授权不得用于任何商业目的（含付费 ROM、商业模块合集）。Required Notice: Copyright (c) 2026 ylx9000。

## 免责声明

刷入前请完整阅读 [DISCLAIMER.md](DISCLAIMER.md)。简单说：这会把设备跑在温度和功耗都很高的工作点上，损坏风险由使用者承担。
