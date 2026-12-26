<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**小米平板 8 Pro（`piano` / SM8750P）专用 KernelSU 频控与温控调度模块（内置 Go 常驻守护 `pm-fast`、伴生桌面应用与五页签 PrismGlass WebUI）**

[English](README.en.md) · 更新日志见 [CHANGELOG.md](CHANGELOG.md)

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/platform-Android%2016%E2%80%9317%20%2F%20HyperOS%203%E2%80%934-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **省电 / 均衡 / 性能 / 极限 / 狂暴**五档。新装默认**均衡**（交还系统内核温控）。性能与极限使用 `walt` 动态调频并保留软件保护；主动选择**狂暴**默认启用**背夹全锁模式（`cooler_lock=1`、`nolimit=1`）**，锁死 CPU `3.53 / 4.32 GHz`（`performance`）、GPU `1100 MHz`（0/0 档）、DDR `4761 MHz`、LLCC `1211 MHz`，禁用深睡与 IFPC 并停用 `poweropt-service`，不设倒计时。关闭「背夹全锁模式」开关（`cooler_lock=0`）即可切回 `walt` 动态调频、动态底频与空闲降频，偏好经 `.cooler_optout` 跨切档与升级保留。
- **Go 守护 `pm-fast` + 伴生桌面应用 + 异步切档**：切换与遥测由 `go-src/` 交叉编译的 `pm-fast`（仅监听 `127.0.0.1` 随机端口 + 256-bit Token + Cookie/`Host`/`Origin` 校验）驱动；伴生应用 `com.pianomax.app`（`apk-src/` 开源可复现编译）直连本地守护，同时兼容 KernelSU 自带 WebUI。高耗时热表重载与服务控制转入代际保护的后台任务（`bg-sync` / `lib/ui-job.sh`），避免前台卡顿与切档竞态。
- **双轨温控 + 统一高控热表**：省电 / 均衡沿用原厂内核温控（GPU 受热限时延后补写）；性能 / 极限 / 狂暴共享统一高控热表（`thermal/overdrive/thermal-normal.conf`），运行期动态发现并覆盖全部场景表（`piano` HyperOS 3 上实测 **47** 张，含 `thermal-boost.conf`，`manifest.v2` + `chattr +i`），高档组内互切免重启 `mi_thermald`。常规模式保留芯片 / 机身 / DDR 90 °C 三路保护与 OOM 尖峰保护，温控页提供默认关闭的四档 25 °C 温度伪装。
- **五页签 PrismGlass WebUI（5 套语言 × 428 键）**：顶部四磁贴（CPU、GPU 830 实时负载、电池净功率、热态雷达），实时硬件与状态诊断条（低电压、低电量充电、SOCD、热点与外部冲突提醒），日夜切换波纹动画，背夹全锁开关与 5 态徽章，PMIC / 电池电压电流功率 / GPU 负载 / SOCD 遥测，CPU/GPU/DDR/LLCC 微调，WALT 分档调优，ZRAM 实况与温和整理，在线日志，10 节体检，一键邮件反馈与脱敏诊断导出；内置 40 秒开机防环启与跨 OTA 热表预解锁保护。

> [!WARNING]
> 仅支持小米平板 8 Pro（`piano` / SM8750P，Android 16–17 / HyperOS 3–4，KernelSU / APatch / Magisk）。**开启无降档模式（`nolimit=1`，狂暴档默认开启）会关闭模块全部软件分级降档及芯片 / 机身 / DDR / 传感器 / OOM 自动还原，仅依赖芯片自身的硬件级过热断电保护。** 持续满频会显著提高温度、功耗与电池负担。已在小米平板 8 Pro（`OS3.0.308.0.WPYCNXM` / Android 16 / Kernel `6.6.118`）实机验证。[刷入前请阅读完整风险告知](DISCLAIMER.md)。
>
> **升级提示**：覆盖安装时 `customize.sh` 自动停止旧守护并还原活跃状态，保留有效档位以及狂暴档下显式关闭无降档（`.nolimit_optout`）、关闭背夹全锁（`.cooler_optout`）与温控归属的选择；升级前为开启态则重启后保持开启。若旧版存在无法自动还原的挂起状态，安装中止以保护备份。[本版与 beta.14 对比和升级说明](release/RELEASE-NOTES-rc.1.md)。

## 下载与安装

<div align="center">

[![下载最新版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-PianoMax--v1.0.0--rc.1.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-rc.1/PianoMax-v1.0.0-rc.1.zip)

</div>

```text
KernelSU / APatch / Magisk 管理器 → 模块 → 从本地安装 → 选择 PianoMax-v1.0.0-rc.1.zip（不要解压或改名）→ 重启
```

| 场景 | 启动后的状态 |
| --- | --- |
| 首次安装 | 默认「均衡」，开机完成后自动应用并流式安装桌面伴生应用 `com.pianomax.app` |
| 覆盖升级（如 `beta.14` → `rc.1`） | 安装期自动停止旧守护并还原旧态，保留有效档位与显式偏好；升级前为开启态则重启后保持开启 |
| 检测到系统 OTA 版本变化 | 预解锁热表并安全还原后重建「均衡」，保持关闭待人工确认 |
| 卸载模块 | 校验热表归属与备份完整性后立即还原文件与软链；系统就绪后卸载 `com.pianomax.app`、恢复 Joyose 与刷新率并校验回读，失败或超时清理 `uninstall_pending`、保留恢复材料并写入 `uninstall_incomplete` |

历史版本见 [Releases](https://github.com/ylx9000/PianoMax/releases)。点击模块卡片上的**动作按钮（Action）**优先启动桌面伴生应用 `com.pianomax.app`（若此前手动卸载过，会重新流式安装并启动）；重装或启动失败时保持原有总开关状态不变。

若设备已安装版本码高于 `17` 的实验版伴生应用，安装会中止；请先备份所需设置并手动卸载实验版应用后再刷入。若提示上次卸载未完成，请保留 `/data/adb/.pianomax/` 中的备份并检查恢复状态。

## 伴生桌面应用与本地守护

- **`bin/pm-fast`（源码 `go-src/`）**：打包与 CI 现场交叉编译为 `linux/arm64` 静态二进制，不提交至 Git。仅监听 `127.0.0.1` 随机端口，采用 `daemon.lock` 单实例锁、64 字符（256-bit）随机 hex Token（`/api/*` 仅认 `X-PM-Token` 请求头）、`HttpOnly; SameSite=Strict` Cookie，`/?t=` 登录时执行 `302` 重定向剥离 Token，并校验 `Host`（含 `/health`）与 `Origin`（非法请求返回 `403`）。软链至 `/data/adb/ksu/bin/pm-fast` 或 `/data/adb/ap/bin/pm-fast`。
  - HTTP 路由：`/`、`/health`、`/internal/insets.css`、`/api/status`、`/api/presets`、`/api/log`、`/api/profile`、`/api/exec`。
  - CLI 子命令：`version`、`status [snapshot|full]`、`profile <key> [--with-snap] [--wait]`、`restore`、`daemon`、`sync-auth`、`stop-daemon`、`bg-sync`。
- **`manager.apk`（`com.pianomax.app`，源码 `apk-src/`）**：
  - **仅申请 1 项权限**：`android.permission.INTERNET`（用于访问本机 `127.0.0.1` 回环端口）。
  - **网络安全与 WebView 隔离**：`network_security_config.xml` 全局禁用明文 HTTP，仅对 `127.0.0.1` 与 `localhost` 放行；`allowBackup="false"`，WebView 禁用文件/内容访问与混合内容。
  - **原生体验与容错**：真 Edge-to-Edge 全屏并注入 `--pm-inset-*` CSS 变量，系统栏深浅与网页主题联动；白底黑玫瑰自适应图标；提供剪贴板、下载目录与外部链接 JS 桥接；冷启动最多 12 次重试（间隔 800 ms）与双语错误页，`onPageFinished` 在主框架报错时不覆盖错误页。
  - **签名指纹（SHA-256）**：`54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2`（`CN=PianoMax, OU=Piano, O=PianoMax, C=CN`）。
  - **安装与卸载策略**：首次安装时由 `service.sh` / `boot-completed.sh` 通过标准输入流（`pm install -r -i com.android.shell -S <size>`，带互斥锁）静默安装；应用已安装且 APK 哈希变化时自动升级。**手动卸载桌面应用后，开机不强行重装**；如需恢复可点击模块卡片 Action 按钮。卸载模块后自动卸载 `com.pianomax.app`。
  - **源码自编与校验**：运行 `node tools/build-apk.mjs --verify-only` 验证独立编译（CI 每次提交与发版均运行）；传入自有 `PM_KEYSTORE` / `PM_KEY_ALIAS` / `PM_KEYSTORE_PASS` 可自行签名。

## WebUI 界面预览

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="日夜切换，入夜为蓝色波纹，转亮为金色波纹"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">点击查看日夜切换演示 · MP4 · 7.9 秒</a></p>

从桌面伴生应用 `com.pianomax.app` 或 KernelSU 模块卡片打开。**性能、温控、内存、调度、系统**五页签使用 PrismGlass 三通道折射底栏与液态开关，系统页可独立关闭玻璃效果。点击右上角主题按钮按坐标向外扩散切换日夜（入夜为蓝色波纹、转亮为金色波纹），扩散中途（`< 65%`）再点一次从当前半径反向收拢，接近铺满（`≥ 65%`）再点则直接结算并重新向外推出新一轮波纹；开启系统「减弱动态效果」时直接切换。

新增的仪表盘与交互组件：
- **顶部四磁贴**：`CPU GHz`、`GPU 830`（含实时负载 `%`）、`电池净功率`（电压 / 电流 / 净功率）、`热态雷达`（实时温度、PMIC 与伪装状态）。
- **实时诊断条**：自动提示低电压限流风险（`bat_mv < 3600 mV`）、低电量充电（`< 20%` 且充电中）、SOCD 偏高（`>= 85`）、芯片热点偏高（`>= 98 °C`）、外部模块冲突点名、背夹全锁状态与后台同步进度。
- **背夹全锁卡片**：显示 `已全锁` / `动态满血` / `待核实` / `仅狂暴可用` / `调度已关闭` 五态徽章，切换后经节点预检与回读确认并带有 150 ms 连点冷却防抖。
- **多语言词典**：右上角地球图标或系统页可跟随系统，或在简体中文 / 繁體中文 / English / 文言文 / Pirate Speak 之间切换，共 **5 套 × 428 键**（较 `beta.14` 新增 64 键）。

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
<p align="center"><sub>WebUI 界面示意（截自早期版本）。</sub></p>

## 五个档位

预设数据以 `module/presets.txt` 为唯一真相源。总线上限同步写入 DDR / LLCC 下各 `memlat`、`bwmon` 调频节点的 `max_freq`，约束各节点投票上限；系统温控仍可能在内核温控档位下收紧 CPU 上限。

| 档位 | 小核上限 (kHz) | 大核上限 (kHz) | CPU 底频 | 默认调速器 | GPU 上限 / 底档 | DDR 标称 / 底频 (kHz) | LLCC 标称 / 底频 (kHz) | 芯片 / 机身绊线 | 软温控 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 | 1785600 | 2246400 | 自动 | 随内核 | 9 / 12 | 1555000 / 547000 | 600000 / 350000 | 98 / 58 °C | 交还内核 |
| 均衡 | 2918400 | 3801600 | 自动 | 随内核 | 4 / 12 | 3187000 / 547000 | 933000 / 350000 | 105 / 62 °C | 交还内核 |
| 性能 | 3321600 | 4089600 | 748800 / 1017600 | `walt` | 1 / 12 | 3686000 / 1555000 | 1066000 / 600000 | 110 / 72 °C | 统一高控热表 |
| 极限 | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 1708000 | 1211000 / 600000 | 114 / 78 °C | 统一高控热表（保留保险丝） |
| 狂暴（默认全锁） | 3532800 | 4320000 | 3532800 / 4320000 | `performance` | 0 / 0（1100 MHz） | 4761000 / 4761000 | 1211000 / 1211000 | 120 / 90 °C（默认 `nolimit=1` 跳过） | 统一高控热表 + 停 `poweropt` · 禁深睡 / IFPC |
| 狂暴（关闭背夹全锁） | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 2092000 | 1211000 / 806000 | 120 / 90 °C（默认 `nolimit=1` 跳过） | 统一高控热表 + 无降档动态调频 |

- `DDR/boost_freq` 与 `LLCC/boost_freq` 在全锁态（`cooler_lock=1`）拉至目标上限；动态态跟随底频以允许空闲降频。
- GPU 档位数字越小频率越高，0 档为 `1100 MHz`。
- 常用命令行：

```sh
su -c "pm-fast version"
su -c "pm-fast status full"
su -c "pm-fast profile balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh off"
```

## 对比 `v1.0.0-beta.14` 的主要变化

| 维度 | `v1.0.0-beta.14`（versionCode `16`） | `v1.0.0-rc.1`（versionCode `17`） |
| --- | --- | --- |
| 运行与 UI 架构 | 纯 Shell + KernelSU WebUI | 新增 Go 本地守护 `pm-fast` 与伴生桌面应用 `com.pianomax.app`（兼容 KernelSU WebUI），同组切档与状态读取毫秒级 |
| 异步切档与后台同步 | 前台阻塞等待热表重载与服务控制 | `bg.go` 代际防覆盖后台同步（`bg-sync` / `.bgsync_state`）+ `lib/ui-job.sh` 私有作业队列（`/dev/.pianomax-ui`） |
| 狂暴档模式 | 默认全锁满血（`nolimit=1`），无独立动态模式切换 | 保持**默认全锁满血（`cooler_lock=1`、`nolimit=1`）**，新增「背夹全锁模式」开关支持退回动态满血（`walt` + 空闲降频 + 开 IFPC），偏好经 `.cooler_optout` 跨切档与升级保留；开关带节点预检、回读校验与触控提频容忍 |
| 高控热表与场景发现 | 28 场景，三档各自部署不同热表（组内切换重启 `mi_thermald`） | 性能 / 极限 / 狂暴共享 `thermal/overdrive/thermal-normal.conf`，运行期动态发现全部场景表（`OS3.0.308.0` 实测 47 张，含 `thermal-boost.conf`），组内互切免重启；热表部署与还原改为异步并行 |
| 预设与调速器 | 省电 `1555/1958` · 均衡 `2400/2841` · 性能 `3321/3993`（DDR `4224`）· 极限 `performance` `2400/2841` | 省电 `1785/2246` · 均衡 `2918/3801` · 性能 `3321/4089`（DDR `3686`）· 极限 `3532/4320`（`walt` 动态底频 `1152/1401`，GPU `0/12`）；五档总线上限同步写入全部 `memlat`/`bwmon` |
| WALT / 厂商抑制 / 内存 | 通用 WALT 参数；`tune_mem` 写 MGLRU 与 `compaction_proactiveness` | 分档上迁阈值（`45/35/25`）、分档 `input_boost`/`ed_boost`/`smart_freq`；扩展 `mist`/`metis`/`migt`/`powersave_mode`/`qcom_lpm`；Kernel 6.6 下 `tune_mem` 停改 MGLRU 与 `compaction_proactiveness`，`min_free_kbytes >= 32768` |
| 温度伪装 `max` | 基础计算温区 | `overdrive` + `nolimit=1` 下纳入 10 个外设计算温区（实测 `32/32`），严格排除 `ddr` 与 `socd`；关闭 `nolimit` 自动收缩至 `22/22`，高温门禁放行 `spoof off` |
| 遥测看板与词典 | 无电池净功率/SOCD 磁贴与实时诊断条；5 套语言 × 364 键 | 新增顶部四磁贴（含 GPU 负载与电池净功率）、PMIC/电池 V·I·W/SOCD 遥测、智能硬件预警条与背夹 5 态徽章；5 套语言 × 428 键（+64 键） |
| 守护稳定性与保护 | 三路温控保护 | 新增 `oom_spike` 保护（10 秒内 `oom_kill >= 5` 触发安全还原，`nolimit=1` 仅记录日志）、`kernel_hold`、关机检测优雅退出、锁内瞬时传感器复检、`od_sync` 60 秒日志节流、`renice +10` 与 `background` cpuset、热控节点 `0444` 只读封装与批量权限锁 |
| 升级 / 卸载 / 恢复 | 升级后保持关闭；旧卸载流程；Action 直接切总开关 | 升级自动停止旧守护并还原旧态、保留原开启态；卸载核验热表归属与备份完整性、`settings` 回读确认并清理孤儿 `uninstall_pending`；Action 启动/按需流式重装伴生应用且失败保持总开关不变；WALT 迁移还原先降 `downmigrate` |
| 构建与测试 | 49 项后端测试 + `tests/web.cjs` / `tests/gestures.cjs` | `go-src/` 15 项 Go 单测 + ARM64 `go vet`；`tests/runtime.py` 66 项集成测试；`tools/build-apk.mjs --verify-only` 与 `aapt2` 版本校验；Actions 升级至 `@v7`（Node 24，`cache: false`） |

## 与其他模块同装（重要）

**建议将 PianoMax 作为唯一的性能与温控调度模块使用。** 两个模块同时写同一个节点时，WebUI 刚回读到的值下一秒就可能被另一个守护改写；关闭时也只能还原到 PianoMax 第一次写该节点之前的值。系统页内置的冲突扫描仅提供线索（覆盖 `system/vendor/odm` 热表、脚本中的 `mi_thermald` / `scaling_max_freq` / `max_pwrlevel` / `core_ctl` 与 `service.d/*.sh`）。

| 冲突模块类型 | 典型改动 | 冲突表现 |
| --- | --- | --- |
| 性能守护类（各类「游戏加速」「性能模式」模块） | 改写 `scaling_max_freq` 或 `cpu_limits` | 一边抬升一边压低，两簇上限来回跳 |
| 温控屏蔽类 | 将电池 / 充电 / BCL 温区设为 `disabled` | 这些温区不在 PianoMax 的接管范围内，关闭本模块也不会替它们还原 |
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
- **狂暴档默认全锁不想一直锁满怎么办？** 在性能页狂暴档下方关闭「背夹全锁模式」开关即可退回动态满血（`walt`、动态底频 `1152/1401`、GPU `0/12`、开 IFPC）；该偏好写入 `.cooler_optout`，跨切档与升级保留。
- **手动卸载了桌面伴生应用 `com.pianomax.app` 会怎样？** 下次开机不会强行重装。如需恢复，点击管理器里模块卡片的「动作（Action）」按钮即可重新流式安装并启动。
- **升级后总开关为什么保持开启？** 覆盖升级在安装期通过 `customize.sh` 自动停止旧守护并还原旧态；升级前处于开启态则重启后保持开启，升级前为关闭态则保持关闭。若检测到大版本 OTA 变更，则安全还原后重建「均衡」并保持关闭待确认。
- **关掉总开关提示 `err:restore_failed` 怎么办？** 在日志里搜索 `restore_failed`，核对失败的节点或热表后再重试还原。切勿删除 `/data/adb/.pianomax/`，原热表和刷新率等持久化备份都在里面。
- **如何向作者反馈问题？** 系统页 → 反馈问题 → 导出完整诊断日志 TXT 或点击「给作者写邮件」（优先附加完整 TXT，邮件客户端不支持附件时自动改为正文内联脱敏摘要）。发送前请自行检查内容。

## 已知限制

- 狂暴档默认开启无降档模式（`nolimit=1`），会关闭守护进程的芯片 / 机身 / DDR / 传感器 / OOM 全部软件保护，此时仅依赖芯片自身的硬件级高温断电保护；严禁边充电边高负载运行。
- 常规模式下芯片 / 机身 / DDR / OOM 软件保护依赖守护进程运行与传感器可读。系统卡死、内核崩溃或守护停跑期间，软件保护均不起作用。
- 8 GB 内存运行重度内存压力测试仍可能触发内核 OOM；后台进程会优先被系统回收。本模块不修改桌面与 SystemUI 的 `oom_score_adj`。
- 不同固件提供的温区名称、权限与节点可能存在差异，满频功耗显著上升，建议使用原装充电器并配合充分散热条件。

---

<details>
<summary>展开技术原理与架构细节（硬件规格、守护与异步切档、WALT/总线/厂商抑制、统一高控热表、三路与 OOM 保护、温度伪装、GPU 锁存与目录结构）</summary>

### 硬件规格参数

| 单元 | 上限值 | 说明 |
| --- | --- | --- |
| CPU 小核 | 3532800 kHz | `policy0`，6 核，16 档 |
| CPU 大核 | 4320000 kHz | `policy6`，2 核，16 档 |
| GPU | 1100 MHz | 0 档，受 `thermal_pwrlevel` 约束 |
| DDR | 4761000 kHz | `memlat` / `bwmon` voter `max_freq` 与 `boost_freq` |
| LLCC | 1211000 kHz | `memlat` / `bwmon` voter `max_freq` 与 `boost_freq` |

### 上限维持、异步切档与还原机制

1. **切档（`go-src/profile.go` / `module/profile.sh`）。** 读取 `presets.txt` 并将两簇频率对齐到内核可用频点。高控组（性能 / 极限 / 狂暴）内向下切档时由 `pm_downgrade_tier` 增量释放高档附加项（`od_modes`、`odExtra` 热区、`poweropt-service`、GPU/动态结温/cpuset 快照等），无需重启 `mi_thermald`；切回内核档时执行完整还原。
2. **只读封装与批量锁。** 在 `nolimit=1` 下，`pm_od_seal_thermal` 将 `cpu_limits`、`thermal_pwrlevel`、`sconfig`、`temp_state` 与 `market_download_limit` 备份原权限后置为 `0444` 只读封装；`pm_policy_batch_begin` / `pm_policy_batch_end` 批量管理策略节点权限，`pm_skip_cache` 缓存本机不存在的可选节点以减少无效 sysfs 探测。
3. **异步后台同步与作业队列。** `bg.go` 通过代际号（`switchGen`）托管耗时热表重载、`mi_thermald` 重启确认与 `poweropt`/`joyose` 服务操作（状态写入 `.bgsync_state`），防止连点切档被旧任务覆盖；KernelSU WebUI 桥接走 `lib/ui-job.sh` 私有作业目录（`/dev/.pianomax-ui/job.XXXXXXXX`），避免 Binder 同步阻塞与文件权限问题。
4. **还原（`go-src/profile.go` / `module/restore.sh`）。** 开机改过的节点原值与权限保存在 `/dev/.pianomax-values/`（拒写节点不留脏快照）。还原顺序为：解锁 `od_modes` → 清伪装 → 异步启动原厂热表还原（与 Pass 1 并行）→ 退 `sched_boost` 票 → GPU 合法序与 WALT `upmigrate` / `downmigrate`（降 `up` 前先压低 `down` 防 `-EINVAL`）→ `scaling_governor` 与 `core_ctl` → 服务与 `scaling_min_freq` 等普通节点 → 等待热表重载结束 → 最后还原 `bus_dcvs max_freq` 与 `scaling_max_freq`。回读容忍 `perf2-hal` 瞬时触控提频对 `msm_performance/parameters/cpu_{min,max}_freq` 与 `scaling_min_freq` 的短暂覆盖。

### WALT、总线、厂商干预与内存调优

- **WALT 调度。** `/proc/sys/walt/sched_boost` 采用单次引用计数投票（开启写 `1` 记标志、关闭写 `-1` 退票，不进普通快照）。分档默认上迁阈值：性能 `45`、极限 `35`、狂暴 `25`（`down = up - 15`，下限 `5`），并按 `down <= up` 顺序双向写入。分档设置 `input_boost_freq`/`input_boost_ms`（狂暴 `3532800/4320000` `1000 ms`、极限 `3072000/4320000` `600 ms`）、`sched_ed_boost`、`sched_pipeline_busy_boost_pct` 与 `cluster{0,1}/smart_freq/ipc_freq_levels`。
- **总线投票。** 五档 DDR / LLCC 上限同步写入全部 `memlat` / `bwmon` voter 的 `max_freq`；全锁态下 `boost_freq` 拉满，动态态下跟随底频允许空闲降频。
- **厂商干预抑制。** 统一管理 `metis`、`migt`、`glk`、`mi_game`、`mist`（`mist_memlat_vote_enable=0`）、`/sys/class/thermal/power_save/powersave_mode` 与 `/sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled`；所有节点按原值与原权限快照并可完整还原。
- **内存参数（Kernel 6.6）。** `tune_mem` 仅在 `min_free_kbytes < 32768` 时抬至 `32768` 并设置 `extfrag_threshold=500`，不再改动 MGLRU（`/sys/kernel/mm/lru_gen`）与 `compaction_proactiveness`，避免 6.6 内核不可回收文件缓存引发 OOM。

### 统一高控热表与动态场景发现

性能 / 极限 / 狂暴三档通过 `pm_thermal_table_key` 统一指向 `thermal/overdrive/thermal-normal.conf`（组内互切免重启 `mi_thermald`）。`pm_resolve_scenes` 在运行期动态扫描 `/data/vendor/thermal/config/` 下的全部 `thermal-*.conf`（排除映射表 `thermal-map*.conf` 与 `thermal-region-map.conf`，`OS3.0.308.0` 实测 **47** 张，含 `thermal-boost.conf`）并写入 `scenes.list`。热表部署与还原均拆分为 `*_start` / `*_finish` 两阶段，与节点写入并行重叠 `mi_thermald` 重载等待。每个已部署文件记录 `manifest.v2` SHA-256 并施加 `chattr +i` 防云控回写；各预设的 CPU / GPU / 总线上限与绊线仍由 `profile.go` / `apply.sh` / `guard.sh` 独立维持。

### 三路温度保护与 OOM 尖峰保护

| 保护组 | 传感器来源 | 默认绊线（省电 / 均衡 / 性能 / 极限 / 狂暴） | 恢复条件（连续 15 秒） |
| --- | --- | --- | --- |
| 芯片 | 动态识别 `cpu-*`、`cpuss-*`、`gpuss-*`、`fgpuss-*` | `98 / 105 / 110 / 114 / 120 °C`（可调 `85–120 °C`） | 低于绊线 `3 °C`（降档）/ `6 °C`（还原） |
| DDR | 动态识别 `ddr` / `ddr-*` | `90 °C`（固定，缺失读数拒绝锁频） | 不高于 `84 °C` |
| 机身 / 辅助 | 动态识别 `quiet_therm`、`wifi_therm`、`display_therm`、`backlight_therm`、`charger1_therm`、`conn_therm*`、`xo-therm` 等（排除 `*bcl*` 与 PMIC；缺失回退 `board_sensor_temp`） | `58 / 62 / 72 / 78 / 90 °C`（可调 `45–90 °C`） | 低于绊线 `2 °C`（降档）/ `3 °C`（还原） |
| OOM 尖峰 | `/proc/vmstat` 的 `oom_kill` 增量 | 10 秒内增量 `≥ 5` 次（模块接管态） | 安全还原（`nolimit=1` 下仅记日志跳过） |

- 守护进程启动时执行 `renice -n 10` 并移入 `/dev/cpuset/background/cgroup.procs`；检测到 `sys.shutdown.requested` 或关机期间 `mi_thermald` 停止时优雅退出，不触发误报与死锁。
- 内核温控档（省电 / 均衡）高温下执行 `kernel_hold` 保持上限而不向上放开；传感器偶发波动时在写锁内复检，消除误跳闸；`od_sync` 容忍非全锁态触控提频且告警按 60 秒节流。

### 温度伪装（默认关闭 · 四档）

| 档位 | 框架层 | 内核层 |
| --- | --- | --- |
| `off` | 解除框架状态覆写 | 彻底清零，恢复真实传感器读数 |
| `lock` | `cmd thermalservice override-status 0` | 不写 `emul_temp` |
| `normal` | 同上 | `22` 个核心计算温区（16 CPU + 6 GPU）写 `25 °C` |
| `max` | 同上 | 在 `overdrive` 且 `nolimit=1` 下额外纳入外设计算温区（如 `camera-0/1`、`video`、`cdsp`/`adsp`、`nsphvx-0..2`、`nsphmx-0..3`，`OS3.0.308.0` 实测新增 `10` 个，合计 `32/32`）；其他档位或 `nolimit=0` 时自动收缩至 `22/22` |

电池、充电、BCL、PMIC、皮肤、`ddr` 及电量亏电指标 `socd` 均不在伪装白名单内。高温冷却门禁放行 `spoof off`。

### GPU 锁存机制

`cooling_device` 编号在不同内核间不固定，模块按 `type=gpu` 动态定位并缓存路径。在模块接管模式下，守护进程主动清零 `cur_state` 与 `thermal_pwrlevel`，并在重设 `max_pwrlevel` / `min_pwrlevel` 时按当前 `min_pwrlevel` 与目标 `max_pwrlevel` 关系选择合法写入顺序；返回内核温控档后停止干预。

### 10 节体检扩展

`piano_diag.sh` 扩展覆盖：`thermal_message`（`sconfig` / `temp_state` / `cpu_nolimit_temp`）、`msm_performance` 内核与模块双路径 `cpu_max_freq`、`qcom_lpm/parameters/sleep_disabled`、`perf2-hal-1-0` / `miperf2-hal` / `poweropt-service` 状态、活跃 `pause-cpu*` 冷却设备、`odExtra` 与孤儿伪装温区核对。

### 从源码构建与测试

请在 Linux 下运行 Go 测试及 `tests/runtime.py`。依赖工具：Node.js 22+、Go 1.22+、Python 3、Android SDK（编译/校验 `apk-src/` 需要 `aapt2`、`d8`、`zipalign`、`apksigner` 与 JDK 11+，本地验证使用 JDK 21）。

```sh
# 1. Go 静态检查与单元测试（15 项）
cd go-src && go test -v ./... && GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go vet ./... && cd ..

# 2. 校验伴生 App 源码编译（签名构建需设置 PM_KEYSTORE / PM_KEY_ALIAS / PM_KEYSTORE_PASS）
node tools/build-apk.mjs --verify-only

# 3. 词典、shell 语法、LF 换行、Go ARM64 编译、APK 版本与打包自洽校验
node tools/ci-check.mjs

# 4. 后端集成测试（Linux / CI，66 项）
python3 tests/runtime.py

# 5. 发版一致性闸门
node tools/release-gate.mjs v1.0.0-rc.1
```

### 目录结构

```text
PianoMax/
├── build.mjs                      # 交叉编译 pm-fast 并打包 release/PianoMax-<version>.zip
├── build.sh                       # 调用 build.mjs 的 shell 入口
├── update.json                    # 管理器在线更新清单
├── go-src/                        # pm-fast Go 源码（daemon / bg / profile / status / sysfs / thermal / tests）
├── apk-src/                       # com.pianomax.app 伴生应用源码（MainActivity / res / network_security_config）
├── module/
│   ├── module.prop                # 模块元数据（v1.0.0-rc.1 / versionCode=17）
│   ├── banner.png / launcher.png  # 模块卡片横幅与伴生应用图标
│   ├── presets.txt                # 五档预设唯一真相源
│   ├── customize.sh               # 安装校验、旧守护停止与覆盖升级自动还原
│   ├── post-fs-data.sh            # 防环启、OTA 预解锁与冷启动 GPU 解锁
│   ├── service.sh                 # 开机应用、守护启动与流式安装伴生 App
│   ├── boot-completed.sh          # KernelSU/APatch 开机后看门狗与伴生 App 检查
│   ├── action.sh                  # 动作按钮（重装/启动伴生 App，失败保持总开关不变）
│   ├── uninstall.sh               # 完整性校验还原热表、系统就绪后卸载 App 并回读设置
│   ├── tune.sh / profile.sh / guard.sh / restore.sh / status.sh / piano_diag.sh
│   ├── manager.apk                # 由 tools/build-apk.mjs 构建签名的伴生桌面应用
│   ├── lib/                       # apply / common / export / mail / safety / thermal / ui-job
│   ├── thermal/                   # 加密温控源表（高控档统一使用 overdrive/thermal-normal.conf）
│   └── webroot/                   # PrismGlass 五页签 WebUI、control.sh 与 5 套语言包（428 键）
├── tests/runtime.py               # 隔离环境后端集成测试（66 项）
├── tools/                         # build-apk / ci-check / check-locales / release-gate / release-check / make-release-body
├── release/                       # 各版本 RELEASE-NOTES-*.md
└── docs/                          # 演示素材与中英文界面截图
```

</details>

## 许可协议

本项目采用 [PolyForm Noncommercial License 1.0.0](LICENSE)（仅限非商业用途）。Copyright (c) 2026 ylx9000.

## 免责声明

刷入前请完整阅读 [DISCLAIMER.md](DISCLAIMER.md)。本模块会让设备运行在高温高功耗工况，所有风险与后果均由使用者自行承担。
