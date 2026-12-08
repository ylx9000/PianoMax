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

- **真正稳住上限**：通过 `cpu_limits`、`cooling_device` GPU 解锁存、每秒守护回顶与 `/odm/etc` 加密热表替换四条通道协同工作，解决原厂 20 秒内大核滑落至 `1.78 GHz`、GPU 被锁在 `660 MHz` 的问题。
- **不碰硬件安全红线**：仅接管计算温区，**电池、充电、BCL 电流与 PMIC 结温保持原厂保护**；不粗暴终止 `mi_thermald`（避免触发 `tsens` 中断风暴导致整机卡死）。
- **开箱即用**：提供 **省电 / 均衡 / 性能 / 极限** 四个完整档位、芯片/机身独立双绊线阶梯降档、独立 4 档温度伪装（默认关闭）以及实时可回读状态的原生 WebUI。

> [!WARNING]
> 仅支持小米平板 8 Pro（`piano` / SM8750P，Android 16 / HyperOS 3，KernelSU）。脚本内置设备检查，其他机型安装后不会生效，也不会改动任何系统参数。
> **升级提示**：从最初的 `v1.0.0-beta` 升级请先在模块管理中移除旧版再安装新版；`v1.0.0-beta.4` / `beta.5` 等后续 beta 可直接覆盖刷入。

## 下载与安装

<div align="center">

[![下载最新版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-PianoMax--v1.0.0--beta.6.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-beta.6/PianoMax-v1.0.0-beta.6.zip)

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

每次切换应用一整套 CPU / GPU / 总线上限与双温区绊线；切换后仍可单独调节滑块，切换档位或重新应用参数会把滑块写回档位值。

| 档位 | 小核 | 大核 | GPU 上限 | DDR | LLCC | 芯片绊线 | 机身绊线 | 软温控 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 | 1555200 | 1958400 | 389 MHz | 1353000 | 533000 | 90 °C | 50 °C | 交还内核 |
| 均衡 | 2400000 | 2841600 | 660 MHz | 3187000 | 933000 | 100 °C | 55 °C | 模块接管 |
| 性能 | 3072000 | 3513600 | 832 MHz | 4224000 | 1066000 | 105 °C | 62 °C | 模块接管 |
| 极限 | 3532800 | 4320000 | 1100 MHz | 4761000 | 1211000 | 105 °C | 75 °C | 模块接管 |

- 所有频率在写入前对齐到内核实际提供的频点阶梯；档位切换后有 15 秒宽限期（维持上限但不触发余热降档）。
- **省电**档将软温控交还内核；GPU 一列为**上限值**，空载降至低频属正常按需调频行为，是否生效以 WebUI 系统页 GPU 硬顶读数为准。
- 命令行操作：

```sh
su -c "sh /data/adb/modules/pianomax/profile.sh powersave|balanced|performance|extreme"
su -c "sh /data/adb/modules/pianomax/profile.sh list"
su -c "sh /data/adb/modules/pianomax/tune.sh status|apply|restore"
```

## 与其他模块同装（重要）

PianoMax 会写这些节点：`cpu_limits`、`scaling_max_freq`、`scaling_governor`、thermal zone `mode`、GPU pwrlevel 与 cooling device、DDR / LLCC `min_freq`、调度器（sched / walt）参数、内存参数（min_free / extfrag / compaction）、I/O 参数。**请将 PianoMax 作为唯一的性能模块使用**：

| 冲突模块类型 | 典型改动 | 冲突表现 |
| --- | --- | --- |
| 性能守护类（各类「游戏加速」「性能模式」模块） | 同样写入 cpu_limits / scaling_max_freq，或自带频率守护 | 双方守护互相覆盖：一方抬升一方压低，频率反复波动，读数与真实负载不对应 |
| 温控屏蔽类（「解除温控」类脚本） | 将电池 / 充电 / BCL 温区也设为 disabled | PianoMax 有意保留硬件保护温区；此类脚本将其关闭后，过温仅剩内核 critical trip 一道防线，PMIC 过温将直接黑屏关机 |
| mi_thermald 灭杀类 | 以空脚本替换或终止 mi_thermald | 本机 tsens 为电平触发中断，无人清除中断状态时 CPU 每秒响应数千次中断，整机卡死。PianoMax 的策略是与该守护进程竞争而非终止它，对方终止后双方均受影响 |
| GPU 锁频类 | 开机一次性写入 thermal_pwrlevel / max_pwrlevel | msm-adreno-tz 会重新锁存，一次性写入数秒内失效；与 PianoMax 同时写入时锁存状态不可预期 |
| 调度器调参类（sched / walt / uclamp 模块） | 写入同名节点 | 同节点双写以后写者为准；双方 UI 显示值都可能偏离实际生效值 |
| 内存参数类（min_free_kbytes / LRU 调优） | 写入同一批 /proc 节点 | 双写互相覆盖，最终行为取决于模块启动顺序 |

确需共存时，请先在对方模块中关闭频率 / 温控部分，仅保留不重叠的功能。

## 常见问题

- **续航影响多大？** 极限档满频待机功耗比默认高约 1-2 倍，省电 / 均衡档接近原厂水平。建议安装后先使用均衡档，按需升档。
- **是否关闭了系统温控？** 仅停用了「计算类」温区的内核调节器；电池、充电、BCL、PMIC 等硬件保护温区全部保留，mi_thermald 持续运行。温度伪装是独立的四档开关，默认关闭，关闭时不碰任何节点。
- **为什么 GPU 显示 389 MHz？** 空载状态。GPU 有独立的按需调频，负载到来才升至上限。以 `max_gpuclk` 与 `max_pwrlevel` 判断上限是否生效。
- **另一个性能模块同时运行时以谁为准？** 以最后写入节点的一方为准，双方都会显示各自期望的值。不建议并存。
- **升级后档位名称变化？** beta 的档位名已更换为省电 / 均衡 / 性能 / 极限。旧配置自动识别，选择一次新档位即完成迁移。

## 已知限制

- GPU 锁存可能随时被 `msm-adreno-tz` 重新锁上。释放有效但会再次锁存，守护进程每秒检查一次；刚锁存后的数秒内读数短暂偏低。
- 极限档持续满载约 4–8 秒后会触及 105 °C 硅温上限并自动降频，受机身散热条件限制属于正常现象。需要长时间稳定输出建议使用性能档。
- 8 GB 内存运行重度内存测试仍可能触发内核 OOM。后台进程会优先被系统回收。本模块不修改桌面与 SystemUI 的 `oom_score_adj`，桌面是否被回收由系统默认机制决定。
- 满频功耗显著上升，建议使用原装充电器。

---

<details>
<summary>展开技术原理与实测细节（参数规格、四条通道、热表替换、温度伪装、GPU 锁存与模块结构）</summary>

### 参数

| 单元 | 值 | 说明 |
| --- | --- | --- |
| CPU 小核 | 3532800 kHz | policy0，6 核，16 档 |
| CPU 大核 | 4320000 kHz | policy6，2 核，16 档 |
| GPU | 1100 MHz | 需要 thermal_pwrlevel 为 0 |
| DDR | 4761000 kHz | memlat 与 bwmon 投票 |
| LLCC | 1211000 kHz | memlat 与 bwmon 投票 |

### 四条通道，不是一条

1. **cpu_limits 是命令通道。** `/sys/devices/virtual/thermal/thermal_message/cpu_limits` 读取始终为空，但写入即为频率天花板。写 `scaling_max_freq` 会在两秒内被 `mi_thermald` 覆盖，写 cpu_limits 不会。
2. **温区 disabled 仅作用于内核。** 将计算温区设为 `disabled` 停止的是内核 thermal governor 抬升 cooling device 的动作；`mi_thermald` 是用户态守护进程，直接写 cpu_limits，与温区开关完全无关。因此仅关闭温区并不足够，需要守护进程维持上限。
3. **守护进程是第三条。** `guard.sh` 每秒读取实际上限，低于设定值即重写 cpu_limits。它不负责加速，只负责维持上限：没有这一步，关闭温区后频率仍会滑落至 1.9 GHz。实测无守护时 20 秒内由 3532800 滑落至 1785600，有守护时稳定在设定值附近。
4. **换掉热表是第四条。** `mi_thermald` 的降频决策来自一张 AES 加密的温控表，位置在 `/odm/etc` 而非 `/vendor/etc`。模块在 `lib/thermal.sh` 里解密、替换、重载。前三条通道都是在系统已经降频之后抢救，这一条让系统从一开始就不按原厂曲线降频。

### 热表替换

`mi_thermald` 是用户态守护进程，它的降频决策来自一张加密的温控策略表。这张表**不在 `/vendor/etc`，在 `/odm/etc`**；进程启动时读一次，之后一直按它执行。

| 项 | 值 |
| --- | --- |
| 原厂表位置 | `/odm/etc/thermal*.conf`（49 张，覆盖不同场景） |
| 部署位置 | `/data/vendor/thermal/config/` |
| 加密 | AES-128-CBC，key = IV = `thermalopenssl.h` |
| 生效方式 | 覆盖文件后重启守护进程（`setprop ctl.restart mi_thermald`） |
| 配置目录权限 | `0771 root:system`，写我们自己的表前先 `chattr -i`，写完再 `+i` 防云端改回 |

模块内的 `thermal/` 目录预置了三张表，分别对应均衡 / 性能 / 极限三个预设（省电档不换表，它把温控交还内核）。切换预设即换表并重启守护进程，策略真空期 1–2 秒，守护进程会在这期间重新顶回上限。

- **场景表与我们的表并存**：实测 `/sys/class/thermal/thermal_message/sconfig` 是场景号（-1 默认），写 1 后守护进程立刻重载 `thermal-cgame.conf`（游戏表），写回 -1 重载 `thermal-normal.conf`，两次切换时 `decrypt.txt` 的纳秒 mtime 都变了。游戏进行中跑原厂游戏表，我们的表只占 `thermal-normal.conf` 一个文件位，场景切换不会覆盖或污染它；剩余 48 张场景表保持原厂。
- **还原**：首次换表前，模块会把 `/odm/etc` 里的原厂表快照到 `.thermal_orig/`，`restore` 与卸载时还原（capture 优先读 `/odm/etc` 并跳过任何与模块内预设表逐字节相同的文件）。
- **确认生效**：守护进程每次加载表都会重写 `/data/vendor/thermal/decrypt.txt`，换表后模块轮询其纳秒 mtime，变了才记 `thermal: daemon reloaded (table extreme stamped)`；没变记 `thermal: no reload detected after restart`。`piano_diag.sh` 会核对 `.thermal_mode` 与实际部署文件的 md5 是否一致。

### 温度策略

计算温区（CPU、GPU、板级传感器）切换为 `disabled`，内核不再因这些读数降频。电池、充电、BCL 电流限制与 PMIC 结温传感器**全部保留原状**，`mi_thermald` 继续运行。

| 组 | 传感器 | 绊线（按档位） | 说明 |
| --- | --- | --- | --- |
| 芯片 | CPU 各簇、GPU、PMIC 结温 | 90 / 100 / 105 °C | 满载稳态就在 90-105，关机点约 110 |
| 机身 | quiet_therm、电池、充电、面板 | 50 / 55 / 62 / 75 °C | 关系到手感与电池寿命 |

越线后按级降档：先降至基准的 88%，仍过热再降至 78%，第三级才整体还原并暂停上限维持。温度回落并保持两分钟后，每两分钟自动升回一级。

**为什么不停用 mi_thermald**：本机 tsens 为电平触发中断，该守护进程停止后无人清除中断状态，CPU 将持续响应同一中断（每秒数千次），最终拖垮整个系统。模块仅负责确保其运行，从不终止它。

### 温度伪装（默认关闭 · 四档）

WebUI 温控页有四个档位，默认「关闭」。每个档位的区别是**有多少传感器不再说真话**：

| 档位 | 做什么 | 温区 | 仍然真实的传感器 |
| --- | --- | --- | --- |
| 关闭 | 不碰任何节点，同时解除框架锁 | 0 | 全部 57 |
| 仅框架锁 | `cmd thermalservice override-status 0`，只锁框架热状态 | 0 | 全部 57 |
| 普通 | 框架锁 + CPU/GPU 簇写 25 °C | 28 | 29（DSP、存储、摄像头、视频、PMIC 结温；机身族温区不在伪装范围内，同样保持真实） |
| 极致 | 框架锁 + 全部可伪装温区写 25 °C | 48 | 9（8 个 PMIC 结温 + 电池） |

- **两层机制**：框架层 `cmd thermalservice override-status 0` 影响游戏内降画质判定、Unity Adaptive Performance、`PowerManager.getThermalStatus`；内核层 `emul_temp`（0200 只写）写 25000 影响读 `thermal_zone*/temp` 的读者。
- **任何档位下都不会伪装的**：电池、充电、BCL 电流限制、PMIC 结温（69–76，8 个）、无线充电（77），以及机身绊线读取的那 10 个离散温区：**57 58 59 60 63 64 65 66 67 68**（61 与 62 不在机身绊线集合内，62 是 cpu_therm）。
- **分档与副作用**：极致档把 48 个温区遮住后，芯片绊线只剩 8 个 PMIC 结温加电池这 9 个真实输入（实测仅 `pmih010x_lite_tz` / zone 71 明显偏高，其余 30 多 °C）；普通档留 29 个真实读数，芯片绊线照常工作。`mi_thermald` 的 VIRTUAL-SENSOR 聚合输入含 cpu_therm（权重 8），实测 emul 开启时该聚合输入恒为 25000。开启 emul 的档位会同时把机身绊线收紧 3 °C；WebUI 被遮住字段显示 `—`；省电档自动降级为「仅框架锁」并记日志。切换幂等，关闭模块同样解除框架锁。

### GPU 锁存机制（实测）

GPU 上限由热冷却设备锁存，不由 `max_pwrlevel` 决定：

```text
/sys/class/thermal/cooling_device37  type=gpu  cur_state=4   # 本机 37；36 是 panel0-backlight。编号跨内核不稳定，务必按 type 查找
  → thermal_pwrlevel=4
  → max_gpuclk=832000000
```

此状态下写 `thermal_pwrlevel`、`max_pwrlevel`、`max_gpuclk` 均静默失效（返回 0，值不变）。唯一有效的做法是先将 `cooling_device*/cur_state`（按 `type=gpu` 查找）写 0，再写 `devfreq/max_freq`。实测：`cur_state 6 → 0` 使 `max_gpuclk` 从 660 MHz 恢复 1100 MHz，`clock_mhz` 随即到达 1100。

### WebUI 控制面与开发布局

- WebUI 每几秒调用一次 `control.sh snapshot` 单进程取回 65 个值（轻量轮询 48 个约 462 ms，全量约 1989 ms）；写入经 `control.sh set` 白名单校验与回读。状态条显示正常运行 / 接近绊线 / 过温还原 / 守护未运行 / 上限未生效五种状态；内置日志支持按级别过滤与 2 秒实时尾随，`ui-action` 审计留痕。
- 构建与发布检查：

```sh
bash build.sh                  # 打包到 release/PianoMax-<version>.zip
node tools/release-check.mjs   # 发布前体检：本地包 / tag / 线上资产三方比对（六项校验）
```

```text
module/
  module.prop
  banner.png          模块卡片的横幅图
  post-fs-data.sh     冷启动 GPU 窗口
  service.sh          开机后应用一次
  boot-completed.sh   守护进程自愈
  tune.sh             apply / restore / status 入口
  restore.sh          还原出厂值
  guard.sh            守护进程
  status.sh           一次取回全部状态
  piano_diag.sh       一键体检（只读，八节诊断）
  action.sh           模块卡片的按钮
  uninstall.sh
  customize.sh
  lib/common.sh       路径、日志、写入计数
  lib/apply.sh        全部调参写入（tune 与 guard 共用一份）
  lib/thermal.sh      mi_thermald 加密热表替换（见「第四条通道」）
  lib/export.sh       状态导出
  profile.sh          预设切换
  presets.txt         四个预设的唯一真值表
  thermal/            各预设的热表（balanced / performance / extreme）
  webroot/
    index.html
    control.sh        WebUI 的唯一控制面
```

</details>

## 许可

PolyForm Noncommercial License 1.0.0（[LICENSE](LICENSE)）。个人学习、研究、自用等非商业目的可自由使用、修改与再分发；未经作者另行书面授权不得用于任何商业目的（含付费 ROM、商业模块合集）。Required Notice: Copyright (c) 2026 ylx9000。

## 免责声明

刷入前请完整阅读 [DISCLAIMER.md](DISCLAIMER.md)。简单说：这会把设备跑在温度和功耗都很高的工作点上，损坏风险由使用者承担。
