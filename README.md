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

- **省电 / 均衡 / 性能 / 极限 / 狂暴**五档。新装默认**均衡**。主动选择**狂暴**后默认开启**无降档（`nolimit=1`）**，持续锁定 CPU `3.53 / 4.32 GHz`、GPU `1100 MHz`（0 档）、DDR `4761 MHz`、LLCC `1211 MHz`，不设倒计时。
- **双轨温控 + 双通道主动顶频 + GPU 秒清锁存**：省电 / 均衡沿用原厂内核温控（GPU 受热限时自动延后并待解除后补写）；性能 / 极限 / 狂暴部署 28 场景热表（`manifest.v2` + `chattr +i`），守护进程每秒双向校验 `cpu_limits` 与 `scaling_max_freq`、维持 `sconfig=-1` 并主动清除 `cooling_device(type=gpu)` 热锁存；常规模式保留芯片 / 机身 / DDR 90 °C 三路保护，温控页提供默认关闭的四档 25 °C 温度伪装。
- **五页签 PrismGlass WebUI**：支持日夜切换波纹动效（中途点按反向收拢，视觉铺满后再次点按直接重新外推）、5 套精简语言、无降档开关、Joyose 云控抑制、CPU/GPU 底频、禁 CPU 深睡、WALT 调速与大核上迁阈值、一键解除冷却锁、ZRAM 实况与温和整理、在线日志、一键邮件反馈与 10 节脱敏诊断包导出；所有修改节点（含权限锁）均保留首次快照，自带 40 秒开机防环启与跨 OTA 热表预解锁保护。

> [!WARNING]
> 仅支持小米平板 8 Pro（`piano` / SM8750P，Android 16–17 / HyperOS 3–4，KernelSU）。**主动选择狂暴默认开启 `nolimit=1`，关闭模块的软件降档与过温跳闸。** 持续高频会大幅提高温度、功耗与电池负担。Beta 14 待实机验证。[刷入前阅读风险告知](DISCLAIMER.md)。
>
> **升级提示**　建议先关闭总开关并确认还原。存在 `.restore_pending` 或 `.applying` 时会中止覆盖安装以保护备份。升级保留有效档位（狂暴档同时保留显式关闭无降档与温控归属的选择），**升级后首次启动会先还原再保持关闭**，请在 WebUI 核对状态后再开启。[本版变化和升级说明](release/RELEASE-NOTES-beta.14.md)

## 下载与安装

<div align="center">

[![下载最新版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-PianoMax--v1.0.0--beta.14.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.14/PianoMax-v1.0.0-beta.14.zip)

</div>

```text
KernelSU 管理器 → 模块 → 从本地安装 → 选择下载到的 zip（文件名带版本号，不要解压或改名）→ 重启
```

| 场景 | 启动后的状态 |
| --- | --- |
| 首次安装 | 默认「均衡」，启动完成后自动尝试应用 |
| 覆盖升级模块 | 保留有效档位与显式配置，首启先还原并保持关闭，核对后再开启 |
| 检测到系统 OTA 版本变化 | 预解锁热表并还原成功后重建「均衡」，保持关闭 |

历史版本见 [Releases](https://github.com/ylx9000/PianoMax/releases)。只想查看状态时请打开 **WebUI**；模块卡片上的动作按钮会直接切换总开关。

## WebUI 界面预览

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="日夜切换，入夜为蓝色波纹，转亮为金色波纹"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">点击查看完整日夜切换演示 · MP4 · 7.9 秒</a></p>

从 KernelSU 模块卡片打开 WebUI。**性能、温控、内存、调度、系统**五页签使用 PrismGlass 三通道折射底栏与液态开关，系统页可独立关闭玻璃效果。点击右上角主题按钮按坐标向外扩散切换日夜（入夜为蓝色波纹、转亮为金色波纹），扩散中途（`< 65%`）再点一次从当前半径反向收拢，接近铺满（`≥ 65%`）再点则直接结算并重新向外推出新一轮波纹；开启系统「减弱动态效果」时直接切换。

点右上角地球图标或系统页「语言」，可跟随系统，或在简体中文、繁體中文、English、文言文、Pirate Speak 之间切换（旧版中文/英文变体自动平滑迁移）。修改参数后可即时核对节点回读与审计日志。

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

每次切档一并更新 CPU / GPU 上限与底频、调速器、DDR / LLCC 频率、温控绊线、软温控热表及专属调优开关。**性能**档默认 `walt` 调速器以激活 `policy*/walt/*` 动态升频；**极限**档锁满上限并保留三路保护保险丝；**狂暴**档一键全锁无降档。

| 档位 | 小核 (kHz) | 大核 (kHz) | CPU 底频 | 默认调速器 | GPU 上限 / 最低档 | DDR (kHz) | LLCC (kHz) | 芯片 / 机身绊线 | 软温控 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 | 1555200 | 1958400 | 自动 | 随内核 | 10 (389 MHz) / 12 | 1353000 | 533000 | 98 / 58 °C | 交还内核 |
| 均衡 | 2400000 | 2841600 | 自动 | 随内核 | 6 (660 MHz) / 12 | 3187000 | 933000 | 105 / 62 °C | 交还内核 |
| 性能 | 3321600 | 3993600 | 1555200 / 1958400 | `walt` | 2 / 6 | 4224000 | 1066000 | 112 / 74 °C | 28 场景接管 |
| 极限 | 3532800 | 4320000 | 2400000 / 2841600 | `performance` | 0 (1100 MHz) / 3 | 4761000 | 1211000 | 116 / 82 °C | 28 场景接管（保留保险丝） |
| 狂暴 | 3532800 | 4320000 | 3532800 / 4320000 | `performance` | 0 (1100 MHz) / 0 | 4761000 | 1211000 | 120 / 90 °C | 28 场景 + 无降档 |

- **省电 / 均衡**默认交还内核，GPU 处于热限制时延后应用并在解除后自动补写；**性能 / 极限 / 狂暴**在 `piano` 且存在 `/data/vendor/thermal/config` 时默认部署 28 场景热表。
- GPU 一列中数字越小频率越高，0 档为 `1100 MHz`。狂暴档默认将上下限同时锁在 0 档，可在系统页核对实际档位与 `max_gpuclk`。
- 命令行以切到均衡档为例，其余档位可替换为 `powersave` / `performance` / `extreme` / `overdrive`。最后一条会还原并关闭模块。

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/profile.sh balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh status"
su -c "sh /data/adb/modules/pianomax/tune.sh restore"
```

## 与其他模块同装（重要）

**建议将 PianoMax 作为唯一的性能模块使用。** 两个模块同时写同一个节点时，WebUI 刚回读到的值下一秒就可能被另一个守护改掉；关闭时也只能还原到 PianoMax 第一次写该节点之前的值。系统页内置的冲突扫描仅提供线索。

| 冲突模块类型 | 典型改动 | 冲突表现 |
| --- | --- | --- |
| 性能守护类（各类「游戏加速」「性能模式」模块） | 改写 `scaling_max_freq` 或 `cpu_limits` | 一边抬升一边压低，两簇上限来回跳 |
| 温控屏蔽类 | 将电池 / 充电 / BCL 温区设为 `disabled` | 这些温区不在 PianoMax 的接管范围内，关掉本模块也不会替它们还原 |
| `mi_thermald` 灭杀类 | 终止 `mi_thermald` 或以空脚本替换 | 模块无法确认热表重载，守护会尝试重启服务并还原参数 |
| GPU 锁频类 | 写 `max_pwrlevel` 或冷却设备 | 设定档位、实际硬顶与瞬时频率对不上 |
| 调度器调参类（sched / walt / uclamp） | 写入同名节点 | 双方 WebUI 都可能显示上一次写入的旧值 |
| 内存参数类（min_free_kbytes / LRU 调优） | 写入同一批 `/proc` 节点 | 最终值取决于模块启动顺序 |

确需共存时，请先在对方模块中关闭频率与温控部分，仅保留不重叠的功能。

## 常见问题

- **续航影响多大？** 本版还没有同机同负载的对照数据。日常建议先用均衡档，按需升档。
- **为什么软温控无法打开？** 省电档不提供接管选项；其余档位需设备为 `piano` 且存在 `/data/vendor/thermal/config`。
- **为什么 GPU 显示 389 MHz？** 先分清当前瞬时频率与上限。均衡档空载跑在 389 MHz，上限仍可能是 660 MHz。判断是否被热限压住，请核对 `thermal_pwrlevel` 与 `max_gpuclk`。
- **已经低于绊线，怎么还不能切档？** 常规模式（`nolimit=0`）下，降档后芯片 / 机身需分别低于绊线至少 `3 / 2 °C` 并连续保持 **15 秒**（整机还原后为 `6 / 3 °C` 且 DDR 不高于 `84 °C` 连续 15 秒）才回升；也可在温度安全后于温控页点击「解除冷却锁并重新应用」。
- **升级后总开关怎么变成关闭了？** 覆盖升级会自动安排首启先还原旧版残留配置再保持关闭，日志可见 `boot_recovery`。确认状态正常后在 WebUI 重新打开即可。
- **关掉总开关提示 `err:restore_failed` 怎么办？** 在日志里搜索 `restore_failed`，核对失败的节点或热表后再重试还原。切勿删除 `/data/adb/.pianomax/`，原热表和刷新率等持久化备份都在里面。
- **如何向作者反馈问题？** 系统页 → 反馈问题 → 导出完整诊断日志 TXT 或点击「给作者写邮件」（优先附加完整 TXT，邮件客户端不支持附件时自动改为正文内联脱敏摘要）。发送前请自行检查内容。

## 已知限制

- 狂暴档默认开启无降档模式（`nolimit=1`），会关闭守护进程的芯片 / 机身 / DDR 软件保护，此时仅依赖芯片自身的硬件级高温断电保护；严禁边充电边高负载运行。
- 常规模式下三条软件保护依赖守护进程读传感器。系统卡死、内核崩溃或守护停跑期间，软件保护均不起作用。
- 8 GB 内存运行重度内存压力测试仍可能触发内核 OOM。后台进程会优先被系统回收；本模块不修改桌面与 SystemUI 的 `oom_score_adj`。
- 不同固件提供的温区名称、权限与节点可能存在差异，满频功耗显著上升，建议使用原装充电器并配合充分散热条件。

---

<details>
<summary>展开技术原理与架构细节（硬件规格、上限维持、WALT 调度、28 场景热表、三路温控、温度伪装、GPU 锁存与目录结构）</summary>

### 硬件规格参数

| 单元 | 上限值 | 说明 |
| --- | --- | --- |
| CPU 小核 | 3532800 kHz | `policy0`，6 核，16 档 |
| CPU 大核 | 4320000 kHz | `policy6`，2 核，16 档 |
| GPU | 1100 MHz | 0 档，受 `thermal_pwrlevel` 约束 |
| DDR | 4761000 kHz | `memlat` / `bwmon` 投票（双向安全钳制） |
| LLCC | 1211000 kHz | `memlat` / `bwmon` 投票（只抬不降 `max_freq`） |

### 上限是如何维持与还原的

1. **切档（`profile.sh`）。** 读取 `presets.txt`，将两簇频率对齐到内核可用频点后写入 `.target`。从狂暴切至其他档位、从极限降至性能或返回内核档时，先执行 `restore.sh` 清理高档位遗留锁定。总开关关闭时仅保存配置。
2. **应用（`lib/apply.sh`）。** 模块接管时同步写入 `cpu_limits`、`scaling_max_freq`、`scaling_min_freq`、`sconfig=-1`、`dynamic_tj=1105105` 与 GPU 档位，静默 `metis`/`migt`/`glk`/`mi_game`，关闭 `perfmgr_enable` 与 `core_ctl`，并主动清除 `cooling_device(type=gpu)` 与 `thermal_pwrlevel` 热锁存；内核温控档（省电 / 均衡）仅写上限并尊重系统热限。
3. **WALT 调度细节。** `/proc/sys/walt/sched_boost` 采用单次引用计数投票（开启写 `1` 记标志、关闭写 `-1` 退票，不进普通快照）；`sched_upmigrate` / `sched_downmigrate`（含 `group`）按方向严格遵守内核 `down <= up` 约束（下调先降 `down`、上调与还原先升 `up`）；性能档默认 `walt` 调速器使 `policy*/walt/*` 生效，非通用 WALT sysctl 统一走可选写入避免跨版本误报。
4. **守护（`guard.sh`）。** 约每秒轮询一次。模块接管时双向维持目标上下限、稳态零冗余写并清除 GPU 锁存；内核温控档仅在读数高于目标时下压，GPU 热限解除后自动补写延后的档位。这里比对的是 `scaling_max_freq`，空载 `scaling_cur_freq` 不参与判定。
5. **还原（`restore.sh`）。** 本次开机改过的节点原值与原权限保存在 `/dev/.pianomax-values/`（拒写的可选节点不留脏快照）。还原按「清伪装 → 还原 28 场景热表 → 退 `sched_boost` 票 → GPU 合法序与 WALT `up` 先于 `down` → 服务与 `scaling_min_freq` 等普通节点 → 最后恢复 `scaling_max_freq`」的顺序执行；刷新率等 `settings` 项与热表备份持久化在 `/data/adb/.pianomax/`，全部还原成功后清理。

### 28 场景热表替换

`mi_thermald` 按当前场景加载不同的 `thermal-*.conf`。PianoMax 将选定档位的热表同步部署至 `T_SCENES` 所列的 28 张场景文件（覆盖 HyperOS 3/4 全部 23 张国行原厂场景表及常见映射表，不触碰非 `thermalopenssl.h` 加密的 `thermal-boost.conf`），通过 `manifest.v2` 记录校验和，并对每个已部署文件施加 `chattr +i` 防云控回写。

| 项 | 值 |
| --- | --- |
| 适用条件 | `ro.product.device=piano` 且存在 `/data/vendor/thermal/config` |
| 模块内源表 | `thermal/{balanced,performance,extreme,overdrive}/thermal-normal.conf` |
| 部署位置 | `/data/vendor/thermal/config/`（28 张场景文件） |
| 备份位置 | `/data/adb/.pianomax/thermal/`（含 `manifest.v2`） |
| 重载方式 | `setprop ctl.restart mi_thermald` |

- **均衡表。** 均衡档默认交还内核；手动打开软温控接管时使用该表，省电档不提供接管选项。
- **重载确认。** 写入后逐字节比对文件，轮询 `decrypt.txt` 更新或 `mi_thermald` PID 变化，并核对 `init.svc.mi_thermald=running`。
- **缺失与第三方文件保护。** 原位置无文件时记录 `.absent` 标记，还原时只移除模块新增表；原位置已有文件时先备份并记录 SHA-256，还原时校验后写回。

### 三路温度保护策略（芯片 / 机身 / DDR）

| 保护组 | 传感器来源 | 默认绊线（省电 / 均衡 / 性能 / 极限 / 狂暴） | 恢复条件（连续 15 秒） |
| --- | --- | --- | --- |
| 芯片 | 动态识别 `cpu-*`、`cpuss-*`、`gpuss-*`、`fgpuss-*`（按小核/大核/子系统均衡保留主传感器） | `98 / 105 / 112 / 116 / 120 °C`（可调 `85–120 °C`） | 低于绊线 `3 °C`（降档）/ `6 °C`（还原） |
| DDR | 动态识别 `ddr` / `ddr-*` | `90 °C`（固定，缺失读数拒绝锁频） | 不高于 `84 °C` |
| 机身 / 辅助 | 动态识别 `quiet_therm`、`wifi_therm`、`display_therm`、`backlight_therm`、`charger1_therm`、`conn_therm*`、`xo-therm` 等（排除 `*bcl*` 与 PMIC；缺失时回退 `board_sensor_temp`） | `58 / 62 / 74 / 82 / 90 °C`（可调 `45–90 °C`） | 低于绊线 `2 °C`（降档）/ `3 °C`（还原） |

- **分级降档与硬熔断。** 常规模式（`nolimit=0`）下，芯片或机身越线先下调高于新上限的 `scaling_min_freq` 并将两簇上限降至基准 `92%`，持续 20 秒仍越线降至 `84%`，再越线触发整机还原；越线 `≥ 10 °C`、DDR 达到 `90 °C` 或连续 5 次采样无效则跳过分级直接释放底频并还原。
- **无降档模式。** 狂暴档默认 `nolimit=1`，跳过上述软件降档与跳闸判断，可在温控页随时手动关闭。

### 温度伪装（默认关闭 · 四档）

| 档位 | 框架层 | 内核层 |
| --- | --- | --- |
| 关闭 | 解除本模块的框架锁 | 清除本模块写过的伪装 |
| 仅框架锁 | `cmd thermalservice override-status 0` | 不写 `emul_temp` |
| 普通 | 同上 | 可伪装的 CPU / GPU 温区写 `25 °C` |
| 极致 | 同上 | 扩大到其余允许伪装的计算温区 |

- **温区筛选。** 每次按温区 `type` 动态筛选，跳过机身温区与留给芯片保护的独立主传感器；电池、充电、BCL、PMIC 与未识别类型永不参与伪装。
- **副作用。** 框架锁会影响应用读取的热状态，普通 / 极致会影响读取 `thermal_zone*/temp` 的进程。交还内核温控时自动清理这两档。详见[免责声明与风险告知](DISCLAIMER.md)。

### GPU 锁存机制

```text
/sys/class/thermal/cooling_device37  type=gpu  cur_state=4   # 编号跨内核会变，按 type=gpu 动态查找
  → thermal_pwrlevel=4
  → max_gpuclk=832000000
```

`cooling_device` 编号在不同内核间不固定，模块按 `type=gpu` 动态定位并缓存路径。在模块接管模式下，守护进程会主动将该节点 `cur_state` 与 `thermal_pwrlevel` 清零以解除热锁存；返回内核温控档后停止干预。

### WebUI 控制面、构建测试与模块目录

- `control.sh snapshot` 拉取状态，`control.sh set` 逐项校验并回读；平时走轻量轮询，首次打开与写入后拉取全量快照。
- 本地构建与回归使用 Node.js 18+、Python 3、Git 与 `unzip`，WebUI 回归另需 Playwright / Chromium。

```sh
node build.mjs                             # 打包到 release/PianoMax-<version>.zip
node tools/ci-check.mjs                    # sh -n、LF、5 套词典与 zip 逐字节自检
python3 tests/runtime.py                   # 49 项模拟设备节点后端集成测试
node tests/web.cjs                         # WebUI 桌面 Chromium 回归
node tests/gestures.cjs                    # 手势、5 语种与日夜波纹回归
node tools/release-gate.mjs v1.0.0-beta.14 # 发版前核对版本号、update.json 与发布说明
```

```text
module/
  module.prop
  banner.png          模块卡片横幅图
  post-fs-data.sh     开机防环启检测、OTA 热表预解锁与冷启 GPU 阶梯预热
  service.sh          开机后恢复校验与一次性应用
  boot-completed.sh   KernelSU / APatch 守护自愈看门狗
  tune.sh             on / off / apply / restore / status 入口
  restore.sh          按安全顺序逐项还原原值与权限
  guard.sh            常驻守护进程（采样、顶频、分级降档、DDR 保护）
  status.sh           一次取回全部状态与温度读数
  piano_diag.sh       一键只读体检（10 节完整诊断）
  action.sh           模块卡片快捷总开关
  uninstall.sh        卸载前自动还原与清理
  customize.sh        刷入校验、保留配置与升级首启还原标记
  lib/common.sh       路径、日志、原子写与状态重建
  lib/safety.sh       写锁、温区动态分类、三路保护决策
  lib/apply.sh        全部内核与 WALT/GPU/总线/温区写入
  lib/thermal.sh      28 场景热表备份、manifest.v2 部署与重载校验
  lib/export.sh       10 节诊断包导出与隐私脱敏
  lib/mail.sh         一键邮件草稿拉起与附件/内联降级
  profile.sh          五档预设切换
  presets.txt         五档预设唯一真值表
  thermal/            各预设热表（balanced / performance / extreme / overdrive）
  webroot/
    index.html        PrismGlass 五页签 WebUI
    locales/          5 套精简语言词典（364 键）与索引
    control.sh        WebUI 唯一控制面与审计入口
```

</details>

## 许可协议

本项目采用 PolyForm Noncommercial License 1.0.0（详见 [LICENSE](LICENSE)）。个人非商业用途可自由使用、修改与分发；任何商业用途（含付费刷机包、商业整合包等）均需事先获得书面许可。Required Notice: Copyright (c) 2026 ylx9000.

## 免责声明

刷入前请完整阅读 [DISCLAIMER.md](DISCLAIMER.md)。简而言之：本模块会让设备运行在高温高功耗工况，所有风险与后果均由使用者自行承担。
