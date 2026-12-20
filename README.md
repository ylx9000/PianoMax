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

- **省电 / 均衡 / 性能 / 极限 / 狂暴**五个档位。新装默认**均衡**（内核温控），干净升级保留已选档位名与关机标志；显式选择**狂暴**后持续请求全核 `3.5328 / 4.320 GHz`、GPU `1100 MHz`（上下限均为 0 档）、DDR `4761 MHz`、LLCC `1211 MHz`，配合无逐级降档、`dynamic_tj=1105105` 与 28 场景热表接管，并保留温度越限、传感器无效及温控服务异常时的紧急还原。
- **十项策略同步维持 + GPU 秒清锁存**：守护进程约每秒检查两簇 CPU 上下限与调度器、GPU 上下限及 DDR / LLCC 共 10 项策略目标，发现偏差时在锁内重新读回并写回变动项；同时锁定 `sconfig=-1` 并主动清除 `cooling_device(type=gpu)` 热锁存。
- **五页签原生 WebUI**：提供无降档模式、Joyose 云控抑制、CPU 底频、GPU 最低档位、禁 CPU 深睡、WALT 上迁阈值、狂暴页 10 项策略目标与实时频率对照、日志筛选复制与私有诊断导出；所有修改节点（含权限锁）均保留首次快照以便还原，并内置 40 秒开机防环启保护与升级前恢复现场校验。

> [!WARNING]
> 仅支持小米平板 8 Pro（`piano` / SM8750P，Android 16–17 / HyperOS 3–4，KernelSU）。显式启用**狂暴档**会持续请求最高频率并改写 28 场景热表，显著提高表面温度、功耗与电池负担；虽保留温度越限（`120 / 90 °C`）、关键传感器读数无效与 `mi_thermald` 异常时的紧急还原，紧急阈值本身很高，不能当作安全工作温度。本版已对照 HyperOS 3（`OS3.0.3.0`–`OS3.0.309.0`）与 HyperOS 4（`OS4.0.4.0`–`OS4.0.6.0`）共 7 个国行官方镜像核验驱动、温区、热表与 DTB，并通过 CI、Linux 双 Shell 模拟回归、60 秒持续纠偏与 Chromium 离线 WebUI 回归，尚未在真机实测持续频率、温升、功耗与帧率。**刷入前必读[免责声明与风险告知](DISCLAIMER.md)。**
>
> **升级提示**　旧版若处于开启状态，必须先在 WebUI 关闭总开关并确认还原完成；若存在未完成还原、待重载或遗留不完整备份，安装脚本会拦截升级并保留原件。重启后请核对体检与温控服务状态。[本版变化和限制](release/RELEASE-NOTES-beta.11.md)

## 下载与安装

<div align="center">

[![下载最新版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-PianoMax--v1.0.0--beta.11.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.11/PianoMax-v1.0.0-beta.11.zip)

</div>

```text
KernelSU 管理器 → 模块 → 从本地安装 → 选择下载到的 zip（文件名带版本号，不要解压或改名）→ 重启
```

历史版本见 [Releases](https://github.com/ylx9000/PianoMax/releases)。安装后可通过模块卡片动作按钮开关，或直接打开模块 **WebUI** 调节。

## WebUI 界面预览

从 KernelSU 模块卡片打开，包含 **性能、温控、内存、调度、系统** 五个页签，采用单通道 SVG 液态玻璃底栏（静息胶囊与浮起水滴双层 GPU 交叉渐变、零回流动效）、全站光学折射液态开关与系统页「液态玻璃」及「减少动态效果」选项，支持明暗主题自适应、窄屏排版、狂暴页 10 项策略目标与实时频率对照、写入后真实回读状态（「已生效」「已对齐」「被钳制」「未写入」）、系统页区分待还原/待重载/普通关闭、参数说明弹层（`?`）与日志筛选复制。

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

## 五个档位

每次切档统一提交 CPU / GPU 上下限、调度器、DDR / LLCC 频率、两条绊线、软温控热表及专属调优开关。**极限**档保留分级降档与冷却回升；**狂暴**档无倒计时、不做常规逐级降档，仅保留紧急还原。

| 档位 | 小核 | 大核 | CPU 底频 | GPU 上限 / 最低档 | DDR | LLCC | 芯片 / 机身绊线 | 软温控 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 | 1555200 | 1958400 | 自动 | 389 MHz / 12 | 1353000 | 533000 | 90 / 50 °C | 交还内核 |
| 均衡 | 2400000 | 2841600 | 自动 | 660 MHz / 12 | 3187000 | 933000 | 100 / 55 °C | 交还内核 |
| 性能 | 3321600 | 3993600 | 1555200 / 1958400 | 2 档 / 6 | 4224000 | 1066000 | 108 / 68 °C | 28 场景接管 |
| 极限 | 3532800 | 4320000 | 2400000 / 2841600 | 1100 MHz / 3 | 4761000 | 1211000 | 112 / 78 °C | 28 场景接管（分级调节） |
| 狂暴 | 3532800 | 4320000 | 3532800 / 4320000 | 1100 MHz / 0 | 4761000 | 1211000 | 120 / 90 °C | 28 场景 + 持续目标 |

- **省电 / 均衡**默认交还内核；**性能 / 极限 / 狂暴**在 `piano` 且存在 `/data/vendor/thermal/config` 时默认部署 28 场景热表。
- GPU 一列为**上限值**。空载降至低频属正常按需调频行为，实际硬顶看系统页的 `max_gpuclk`；狂暴页单独展示 10 项策略读数对照与实时频率。
- 命令行以切到均衡档为例，其余档位可替换为 `powersave` / `performance` / `extreme` / `overdrive`。最后一条会还原并关闭模块。

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

## 与其他模块同装（重要）

**建议将 PianoMax 作为唯一的性能模块使用。** 两个模块都写同一个节点，WebUI 刚回读到的值，下一秒就可能被另一个守护改掉。关闭时也只能还原到 PianoMax 第一次写这个节点之前的值。

| 冲突模块类型 | 典型改动 | 冲突表现 |
| --- | --- | --- |
| 性能守护类（各类「游戏加速」「性能模式」模块） | 改写 `scaling_max_freq` 或 `cpu_limits` | 一边抬升一边压低，两簇上限来回跳 |
| 温控屏蔽类 | 将电池 / 充电 / BCL 温区设为 `disabled` | 这些温区不在 PianoMax 的接管范围内，关掉本模块也不会替它们还原 |
| `mi_thermald` 灭杀类 | 终止 `mi_thermald` 或以空脚本替换 | 模块无法确认热表重载，守护会尝试重启服务并还原参数 |
| GPU 锁频类 | 写 `max_pwrlevel` 或冷却设备 | 设定档位、实际硬顶与瞬时频率对不上 |
| 调度器调参类（sched / walt / uclamp） | 写入同名节点 | 双方 WebUI 都可能显示上一次写入的旧值 |
| 内存参数类（min_free_kbytes / LRU 调优） | 写入同一批 `/proc` 节点 | 最终值取决于模块启动顺序 |

确需共存时，请先在对方模块中关闭频率 / 温控部分，仅保留不重叠的功能。

## 常见问题

- **续航影响多大？** 本版还没有同机同负载的对照数据。新装默认均衡档，按需升档。
- **为什么软温控无法打开？** 省电档不提供接管选项；其余档位需设备为 `piano` 且存在 `/data/vendor/thermal/config`。
- **为什么 GPU 显示 389 MHz？** 先分清当前频率与上限。均衡档空载跑在 389 MHz，上限仍可能是 660 MHz。判断有没有被热限压住，还要看 `thermal_pwrlevel` 与 `max_gpuclk`。
- **已经低于绊线，怎么还不能切档？** 常规模式下，降档后芯片 / 机身需分别低于绊线至少 `5 / 3 °C` 并连续保持 **20 秒**（整机还原后为 `10 / 5 °C` 连续 20 秒）才回升；也可在温控页点击 `clear_trip` 一键解除冷却锁。
- **关掉总开关提示 `err:restore_failed` 或显示「待重载」怎么办？** 系统页会区分待还原、待重载与普通关闭。先在日志或私有 `exports/` 完整诊断里核对失败项，不要删除 `/data/adb/.pianomax/` 中的原热表备份、清单或保护标记。

## 已知限制

- 狂暴档默认开启无降档模式（`nolimit=1`），不做常规逐级降档，仅在温度越限（`120 / 90 °C`）、关键传感器读数无效或 `mi_thermald` 异常时请求紧急还原；阈值本身很高且机身传感器未做表面温度标定，严禁边充电边高负载运行。
- 所有软件绊线与紧急还原都依赖守护进程读温度。系统卡死、内核崩溃或守护停跑期间软件保护不起作用；驱动、供电和硬件热限制仍决定实际频率。
- 8 GB 内存运行重度内存测试仍可能触发内核 OOM。后台进程会优先被系统回收。本模块不修改桌面与 SystemUI 的 `oom_score_adj`，桌面是否被回收由系统默认机制决定。
- 满频功耗显著上升，建议使用原装充电器并配置充分散热条件。

---

<details>
<summary>展开技术原理与实测细节（参数规格、上限维持、热表替换、温度伪装、GPU 锁存与模块结构）</summary>

### 参数

| 单元 | 值 | 说明 |
| --- | --- | --- |
| CPU 小核 | 3532800 kHz | policy0，6 核，16 档 |
| CPU 大核 | 4320000 kHz | policy6，2 核，16 档 |
| GPU | 1100 MHz | 还受 `thermal_pwrlevel` 限制 |
| DDR | 4761000 kHz | memlat 投票 |
| LLCC | 1211000 kHz | memlat 与 bwmon 投票 |

### 上限是怎么维持的

1. **切档。** `profile.sh` 读 `presets.txt`，把两簇频率对齐到内核给出的频点，统一提交档位开关、底频、调度器与总线配置（中断后下次启动先恢复并保持关闭）。从狂暴切至其他档位、从极限降至性能或返回内核档时，先调用 `restore.sh` 清理高档位遗留锁定。总开关关闭时只存参数，干净升级保留已选档位名与关机标志（不迁移手调值）。
2. **应用。** 模块接管时，`lib/apply.sh` 同步写入 `cpu_limits`、`scaling_max_freq`、`scaling_min_freq`、`sconfig=-1` 与 GPU 档位，并主动清除 `cooling_device(type=gpu)` 与 `thermal_pwrlevel` 热锁存；内核温控档（省电 / 均衡）仅写上限并保留系统热限。
3. **守护。** `guard.sh` 约每秒检查一次运行目标。狂暴档在发现两簇 CPU 上下限与调度器、GPU 上下限或 DDR / LLCC 共 10 项策略目标发生偏差时，重新读回档位和目标并在写锁内写回变动项；常规档位双向维持目标上下限并清除 GPU 锁存；内核温控档仅在读数高于目标时往下压，读数更低时保留系统热限。
4. **还原。** 本次开机写过的节点原值与原权限记在 `/dev/.pianomax-values/`（拒写节点不留脏快照）。写锁支持检测未回收的僵尸写进程，自动恢复重试按单调时钟退避（约 30 / 60 / 120 秒，最多 3 次）。还原按先清伪装、再恢复热表、第一遍还原服务与 `scaling_min_freq` 等普通节点、第二遍还原 `scaling_max_freq` 的顺序执行；刷新率等 `settings` 项与热表另存到 `/data/adb/.pianomax/`，仅在确认完成后清理对应记录。

热限制可能在申请、回读、还原之间变化。若上限回读处于 `[1, 原值]` 区间内即视为还原完成。

如果保护期间工作配置损坏，主动关闭并完成还原后会重建均衡配置，清掉自定义调度器和温度伪装选择。保护标志仍然保留，重新开启时可能返回 `err:cooling`，请等待连续有效冷却。切勿手动清除保护标志。

### 热表替换

`mi_thermald` 按当前场景加载不同的 `thermal-*.conf`。PianoMax 将选定档位的热表同步部署至 `T_SCENES` 所列的 28 张场景文件（覆盖 HyperOS 3/4 全部 23 张国行原厂场景表及常见映射表，不触碰非 `thermalopenssl.h` 加密的 `thermal-boost.conf`），并对每个已部署文件施加 `chattr +i` 防云控回写。

| 项 | 值 |
| --- | --- |
| 适用条件 | `ro.product.device=piano` 且存在 `/data/vendor/thermal/config`（取消单一固件增量号限制） |
| 模块内 | `thermal/{balanced,performance,extreme,overdrive}/thermal-normal.conf` |
| 部署位置 | `/data/vendor/thermal/config/`（28 张场景文件） |
| 备份位置 | `/data/adb/.pianomax/thermal/` |
| 重载 | `setprop ctl.restart mi_thermald` |

- **均衡表。** 均衡档默认交还内核；手动打开软温控接管时使用该表，省电档不提供接管选项。
- **怎么确认重载？** 写入后逐字节比对文件，轮询 `decrypt.txt` 的修改时间与大小，或核查 `mi_thermald` PID 变化与 `init.svc.mi_thermald` 运行状态。缺少重载证据时保留备份并将状态标为「待重载」。
- **原件与冲突保护。** 首次换表逐文件记录原件与 `.absent` 缺席清单，还原前逐项检查外部改动；旧单表备份、缺失记录、未完成恢复与外部改动会拦截冲突操作，不会强行覆盖或删除第三方文件。

### 温度策略

| 组 | 传感器 | 绊线（省电 / 均衡 / 性能 / 极限 / 狂暴） |
| --- | --- | --- |
| 芯片 | 按真实名动态识别 `cpu-*`、`cpuss-*`、`gpuss-*` 与可识别 PMIC 结温 | `90 / 100 / 108 / 112 / 120 °C` |
| 机身 | 动态识别 `quiet_therm`、`wifi_therm`、`display_therm`、`backlight_therm`、`charger1_therm`、`conn_therm*`、`xo-therm` 等（排除 `*bcl*` 与 PMIC） | `50 / 55 / 68 / 78 / 90 °C` |

- **降档。** 常规模式（`nolimit=0`）下，任一组触线时先按需下调高于新上限的 `scaling_min_freq`，再将两簇上限取基准的 88% 并向下对齐可用频点。过了 15 秒仍越线，再取基准的 78%。第二级仍越线就尝试整体还原。
- **直接还原。** 任一组高出绊线 `6 °C` 及以上、CPU / GPU / 机身缺一组有效输入（连续 5 次采样无效），或降档写入、回读失败，都可以跳过前两级。
- **回升。** 降档后芯片 / 机身分别要比绊线低至少 `5 / 3 °C`，连续保持 **20 秒**升一级。整体还原后要求低至少 `10 / 5 °C`，连续保持 **20 秒**才重新应用。读数失效或采样中断超过 3 秒，冷却重新计时。狂暴档默认 `nolimit=1`，不做常规逐级降档，但仍保留越限、关键传感器失效与 `mi_thermald` 异常时的紧急还原。

### 温度伪装（默认关闭 · 四档）

| 档位 | 框架层 | 内核层 |
| --- | --- | --- |
| 关闭 | 解除本模块的框架锁 | 清除本模块写过的伪装 |
| 仅框架锁 | `cmd thermalservice override-status 0` | 不写 `emul_temp` |
| 普通 | 同上 | 可伪装的 CPU / GPU 温区写 25 °C |
| 极致 | 同上 | 扩大到其余允许伪装的计算温区 |

- **温区筛选。** 每次按温区 `type` 动态筛选，跳过机身温区与留给 CPU / GPU 采样的温区；电池、充电、BCL、PMIC 与无法识别的类型均不列入伪装范围，实际数量随固件而变。
- **副作用。** 框架锁会影响应用读到的热状态。普通 / 极致还会影响读取 `thermal_zone*/temp` 的进程。交还内核时清掉这两档设置。建议保持关闭，详见[免责声明与风险告知](DISCLAIMER.md)。

### GPU 锁存机制

```text
/sys/class/thermal/cooling_device37  type=gpu  cur_state=4   # 编号跨内核会变，按 type=gpu 查找
  → thermal_pwrlevel=4
  → max_gpuclk=832000000
```

上面是实测中观察到的锁存示例。`cooling_device` 编号跨内核不稳定，模块按 `type=gpu` 动态定位并缓存路径。在模块接管模式下，守护进程会主动将该节点 `cur_state` 与 `thermal_pwrlevel` 清零以解除热锁存；返回内核温控档后停止干预。

### WebUI 控制面与开发布局

- `control.sh snapshot` 取回状态，`control.sh set` 逐项校验并回读；完整诊断导出写入模块私有 `exports/` 目录，达到 20 份时停止导出（分享前请自行脱敏）。平时走轻量轮询，后台页面降低轮询频率，首次打开和写入后拉取全量快照。
- 本地使用 Node.js 24、Python 3、Git 与 `unzip`。Linux 模拟回归需在普通用户隔离环境运行（不可挂载 Android 设备节点）；WebUI 回归另需 Playwright / Chromium（可通过 `CHROMIUM` 指定浏览器路径）。

```sh
node build.mjs                             # 打包到 release/PianoMax-<version>.zip
node tools/ci-check.mjs                    # sh -n、LF、打包清单与 zip 自检
python3 tests/runtime.py                   # 模拟设备节点（32 项）
python3 tests/sustained.py                 # 60 秒 10 项持续纠偏测试
python3 tests/faults.py                    # 17 组故障与边界观测
node tests/web.cjs                         # WebUI 回归测试
node tests/viewports.cjs                   # 四尺寸视口与主题观测
node tools/release-gate.mjs v1.0.0-beta.11 # 发版前核对版本号与下载地址
node tools/release-check.mjs               # 发布后比对本地包 / tag / 线上资产
```

```text
module/
  module.prop
  banner.png          模块卡片的横幅图
  post-fs-data.sh     清理上次开机的状态缓存与写锁
  service.sh          开机后应用一次
  boot-completed.sh   守护进程自愈
  tune.sh             apply / restore / status 入口
  restore.sh          逐项还原记录的原值
  guard.sh            守护进程
  status.sh           一次取回全部状态
  piano_diag.sh       一键体检（只读，八节诊断）
  action.sh           模块卡片的按钮
  uninstall.sh
  customize.sh
  lib/common.sh       路径、日志、写入计数
  lib/safety.sh       写锁、温区分类、降档与紧急还原判定
  lib/apply.sh        全部调参写入（tune 与 guard 共用一份）
  lib/thermal.sh      热表备份、清单校验、替换与重载
  lib/export.sh       状态与私有诊断导出
  profile.sh          预设切换
  presets.txt         五个预设的唯一真值表
  thermal/            各预设的热表（balanced / performance / extreme / overdrive）
  webroot/
    index.html
    control.sh        WebUI 的唯一控制面
```

</details>

## 许可

PolyForm Noncommercial License 1.0.0（[LICENSE](LICENSE)）。个人学习、研究、自用等非商业目的可自由使用、修改与再分发；未经作者另行书面授权不得用于任何商业目的（含付费 ROM、商业模块合集）。Required Notice: Copyright (c) 2026 ylx9000。

## 免责声明

刷入前请完整阅读 [DISCLAIMER.md](DISCLAIMER.md)。简单说：这会把设备跑在温度和功耗都很高的工作点上，损坏风险由使用者承担。
