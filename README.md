<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**小米平板 8 Pro（piano / SM8750P）频率与温控调节模块**

[English](README.en.md) · 更新日志见 [CHANGELOG.md](CHANGELOG.md)

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/tested-Android%2016%20%2F%20HyperOS%203-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

从桌面应用或 KernelSU WebUI 打开 PianoMax，可以切换省电、均衡、性能、极限和狂暴五档，也可以单独调整 CPU、GPU、内存总线和刷新率。首次安装默认使用**均衡**，由系统负责温控。

**狂暴**默认开启背夹全锁和无降档。关闭背夹全锁后，CPU、GPU 可以随负载降频，模块会记住选择。要恢复模块的温度降档保护，还需关闭「无降档模式」。

> [!WARNING]
> 仅适用于小米平板 8 Pro。开启无降档后，模块会跳过温度分级降档和自动还原。请勿边充电边高负载运行。使用狂暴档前请阅读[风险说明](DISCLAIMER.md)。

## 下载与安装

<div align="center">

[![下载最新版](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-PianoMax--v1.0.0--rc.2.2.zip-2ea44f?style=for-the-badge&logo=github)](https://github.com/ylx9000/PianoMax/releases/download/v1.0.0-rc.2.2/PianoMax-v1.0.0-rc.2.2.zip)

</div>

```text
KernelSU / APatch / Magisk 管理器 → 模块 → 从本地安装 → 选择 PianoMax-v1.0.0-rc.2.2.zip（不要解压或改名）→ 重启
```

| 场景 | 行为说明 |
| --- | --- |
| 首次安装 | 默认「均衡」，开机完成后自动应用并流式安装桌面伴生应用 `com.pianomax.app` |
| 覆盖升级 | 同一系统版本下保留有效档位、温控归属和显式偏好（`.nolimit_optout`、`.cooler_optout`）。省电只使用系统温控。若归属缺失或损坏，回退系统温控。配置写入中断时回退均衡。旧状态还原失败则停止安装并保留备份。 |
| 系统 OTA 变化 | 启动前预解锁热表，开机后安全还原并重建「均衡」，保持关闭待人工确认 |
| 卸载模块 | 校验热表归属与备份完整性后还原文件及软链；系统就绪后卸载伴生应用，核对主用户的安装列表，恢复 Joyose 与刷新率并回读校验；若失败或超时，保留 `/data/adb/.pianomax/` 备份并写入 `uninstall_incomplete` |

重复点选已自定义温控归属的当前档位，会保留当前设置。切到其他档位时，采用目标档位的默认温控策略。系统温控下不会同时恢复狂暴全锁和无降档。

在诊断第 10 节可以查看上次应用跳过的可选项。每行给出次数、原因与节点，最多保留 128 行。

| 原因 | 含义 |
| --- | --- |
| `absent` / `cached` | 当前节点不存在，或本次开机曾写入失败而跳过重试 |
| `snapshot` / `mode` | 原值或权限未能备份 |
| `unlock` / `write` | 未能取得写权限，或写入流程未完成 |

**升级可直接覆盖安装，无需先卸载。** 如果刚卸载过旧版，安装器会等待清理完成，最多 15 秒。若仍提示 `Previous cleanup pending`，等开机满 5 分钟再试。若提示 `Previous uninstall incomplete` 或重试仍失败，请保留 `/data/adb/.pianomax/` 下的备份和标记，反馈安装日志及旧版版本号。

历史版本见 [Releases](https://github.com/ylx9000/PianoMax/releases)。点击模块卡片上的**动作按钮（Action）**优先启动 `com.pianomax.app`（如果曾手动卸载，点击后会重新安装并启动），重装或启动失败时保持原有总开关状态不变。

若设备已安装版本码高于 `19` 的实验版伴生应用，安装会中止；请先备份所需设置并手动卸载实验版应用后再刷入。

<details>
<summary>桌面应用与本地守护的工作方式</summary>


- **`bin/pm-fast`（源码 `go-src/`）**：打包与 CI 现场交叉编译为 `linux/arm64` 静态二进制，仓库仅保留源码。仅监听 `127.0.0.1` 随机端口，采用单实例文件锁、64 字符（256-bit）随机 Token（`/api/*` 仅接受 `X-PM-Token` 请求头）与 `HttpOnly; SameSite=Strict` Cookie；`/?t=` 登录时执行 `302` 重定向剥离 Token；`/api/*`、`/?t=`、静态资源与 `/health` 校验 `Host`，其中 `/api/*` 与静态资源同时校验 `Origin`（非法请求返回 `403`）；`/internal/insets.css` 仅返回静态 CSS 安全区变量。CLI 软链至 `/data/adb/ksu/bin/pm-fast` 或 `/data/adb/ap/bin/pm-fast`。
  - HTTP 路由：`/`、`/health`、`/internal/insets.css`、`/api/status`、`/api/presets`、`/api/log`、`/api/profile`、`/api/exec`。
  - CLI 子命令：`version`、`status [snapshot|full]`、`profile <key> [--with-snap] [--wait]`、`restore`、`daemon`、`sync-auth`、`stop-daemon`、`bg-sync`。
- **`manager.apk`（`com.pianomax.app`，源码 `apk-src/`）**：
  - 仅申请 `android.permission.INTERNET` 权限（用于本机 `127.0.0.1` 回环通信）。
  - `network_security_config.xml` 全局禁用明文 HTTP，仅放行 `127.0.0.1` 与 `localhost`；关闭备份（`allowBackup="false"`），WebView 禁用文件/内容访问与混合内容。
  - 支持 Edge-to-Edge 全屏安全区注入、状态栏深浅联动、白底黑玫瑰自适应图标、剪贴板/下载目录/外链 JS 桥接、冷启动时最多尝试连接 35 次（间隔 800 ms）与双语错误页；主框架出错时保留错误页可见。
  - 签名证书 SHA-256：`54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2`（`CN=PianoMax, OU=Piano, O=PianoMax, C=CN`）。
  - 首次安装通过 `pm install -r -i com.android.shell -S <size>`（互斥锁保护）静默流式安装；应用已安装且 APK 哈希变化时自动升级。手动卸载桌面应用后，开机尊重用户选择，需要恢复时点击模块卡片 Action 按钮即可。卸载模块后自动移除 `com.pianomax.app`。
  - 可用 `node tools/build-apk.mjs --verify-only` 验证源码独立编译；提供 `PM_KEYSTORE`、`PM_KEY_ALIAS`、`PM_KEYSTORE_PASS` 即可使用自有签名。

</details>

## 界面与操作

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="日夜切换，入夜为蓝色波纹，转亮为金色波纹"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">日夜切换演示（录制于 beta.14） · MP4 · 7.9 秒</a></p>

从 `com.pianomax.app` 图标或 KernelSU 模块卡片打开。**性能、温控、内存、调度、系统**五页签使用 PrismGlass 三通道折射底栏与液态开关，系统页可独立关闭玻璃效果。点击右上角主题按钮按点击坐标扩散切换日夜（入夜为蓝色波纹，转亮为金色波纹）；进度不足 65% 再点反向收拢，达到 65% 后再点直接结算并重新扩散；系统开启「减弱动态效果」时直接切换。

主要界面功能：
- **顶部读数**可查看 CPU、GPU、温度和电池净功率。电池卡片用正号表示充入、负号表示放电。插着线时，设备耗电也可能高于输入功率。
- **诊断提示**会标出电压偏低、热点温度偏高、频率上限不符或写入重试等情况。系统页按小核、大核顺序列出目标上限、降档目标、实际上限和瞬时频率。轻载时瞬时频率低于上限属于正常现象。
- **背夹全锁卡片**：显示「已全锁 / 动态调频 / 待核实 / 仅狂暴可用 / 调度已关闭」五态徽章；切换前后执行节点预检与回读确认，请求结束后延时 150 ms 解除按钮禁用以防误连点。
- **玫瑰彩蛋**只在点左上角的小 Logo 时出现。点花朵或字幕切到下一句，读完第五句回到第一句。点空白处或右上角关闭。
- **界面语言**可跟随系统，也可选择简体中文、繁體中文、English、文言文或 Pirate Speak。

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

五档参数见 [presets.txt](module/presets.txt)。总线上限同步写入 DDR / LLCC 下各 `memlat` 与 `bwmon` 节点的 `max_freq`；在 WebUI 中将 DDR / LLCC 滑块调高于当前档位上限时，会先抬高对应节点的 `max_freq` 再写入 `min_freq` 与 `boost_freq`。省电与均衡沿用系统内核温控，系统温控仍可能在热态下动态收紧 CPU 上限。

| 档位 | 小核上限 (kHz) | 大核上限 (kHz) | CPU 底频 | 默认调速器 | GPU 上限 / 底档 | DDR 标称 / 底频 (kHz) | LLCC 标称 / 底频 (kHz) | 芯片 / 机身绊线 | 软温控 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 省电 | 1785600 | 2246400 | 自动 | 随内核 | 9 / 12 | 1555000 / 547000 | 600000 / 350000 | 98 / 58 °C | 交还内核 |
| 均衡 | 2918400 | 3801600 | 自动 | 随内核 | 4 (832 MHz) / 12 | 3187000 / 547000 | 933000 / 350000 | 105 / 62 °C | 交还内核 |
| 性能 | 3321600 | 4089600 | 748800 / 1017600 | `walt` | 1 (1050 MHz) / 12 | 3686000 / 1555000 | 1066000 / 600000 | 110 / 72 °C | 统一高控热表 |
| 极限 | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 1708000 | 1211000 / 600000 | 114 / 78 °C | 统一高控热表（保留保护） |
| 狂暴（默认全锁） | 3532800 | 4320000 | 3532800 / 4320000 | `performance` | 0 / 0（1100 MHz） | 4761000 / 4761000 | 1211000 / 1211000 | 120 / 90 °C（默认 `nolimit=1` 跳过） | 统一高控热表 + 停 `poweropt` · 禁深睡与 IFPC |
| 狂暴（关闭背夹全锁） | 3532800 | 4320000 | 1152000 / 1401600 | `walt` | 0 (1100 MHz) / 12 | 4761000 / 2092000 | 1211000 / 806000 | 120 / 90 °C（默认 `nolimit=1` 跳过） | 统一高控热表 + 无降档动态调频 |

- GPU 档位数字越小频率越高，0 档为 `1100 MHz`，4 档为 `832 MHz`。
- 全锁态（`cooler_lock=1`）将 `DDR/boost_freq` 与 `LLCC/boost_freq` 拉至目标上限；动态态跟随底频以允许空闲降频。
- 常用命令行：

```sh
su -c "pm-fast version"
su -c "pm-fast status full"
su -c "pm-fast profile balanced"
su -c "sh /data/adb/modules/pianomax/tune.sh off"
```

## 与其他模块共存

**请将 PianoMax 作为唯一的性能与温控调度模块使用。** 多个调度模块并发写同一内核节点时，会持续互相覆盖目标值；若对方将 cpufreq 节点设为 `0444` 只读并反复压频，守护日志会持续出现重试与失配告警，表现为开启狂暴全锁后仍跳频锁不住。系统页内置的冲突扫描覆盖 `system/vendor/odm` 热表、脚本中的频控与 `chmod 444` 行为以及常见调频/去温控模块标识，结果仅作排查线索。

| 冲突模块类型 | 典型行为 | 常见现象 |
| --- | --- | --- |
| 性能守护 / 权限锁类 | 改写 `scaling_max_freq` / `cpu_limits`，或将频控节点锁定为 `0444` | 频率上下拉锯，狂暴全锁后仍被压低，日志出现权限重试 |
| 温控屏蔽 / 删表类（如 `RemoveThermal`） | 替换或清空热表、禁用电池 / 充电 / BCL 温区 | `decrypt.txt` 异常或温控策略冲突；被对方禁用的硬件温区不由 PianoMax 还原 |
| `mi_thermald` 灭杀类 | 终止 `mi_thermald` 或以空脚本替换 | 热表重载无法确认，守护触发安全还原 |
| GPU / 调度 / 内存调参类 | 写入同名 `max_pwrlevel`、`walt`、`uclamp` 或 `/proc/sys/vm` 节点 | 回读值与设定不一致，最终结果随启动顺序波动 |

确需共存时，请先在对方模块中关闭所有频率、热表与权限锁相关功能。

## 常见问题

- **开了背夹全锁，频率还会变化？** 先区分瞬时频率和频率上限。在系统页导出诊断日志，核对 `max0`、`max6` 和 `sconfig`。若反复出现 `policy_retry`，请检查是否有其他调度工具在改写同一节点，并检查温度和供电情况。
- **均衡档的 CPU 上限为何有时低于 `2918.4 / 3801.6 MHz`？** 均衡档将温控交还给系统内核，原厂策略或后台温控会在热态或空闲时动态收紧上限（实机空闲时常见 `2745.6 / 3072 MHz`）。
- **为什么 GPU 显示 `389 MHz`？** 请区分瞬时频率与上限。均衡档空载可降至 `389 MHz`，上限仍为 **`832 MHz`**（4 档）；判断是否被热限压住请核对 `thermal_pwrlevel` 与 `max_gpuclk`。
- **已经低于绊线，怎么还不能切档？** 常规模式（`nolimit=0`）下，降档后芯片 / 机身需分别低于绊线至少 `3 / 2 °C` 并连续保持 **15 秒**（整机还原后为 `6 / 3 °C` 且 DDR 不高于 `84 °C` 连续 15 秒）才回升；确认温度安全后，也可在温控页点击「解除冷却锁并重新应用」。
- **不想让狂暴档一直锁满怎么办？** 在性能页关闭「背夹全锁模式」开关即可退回动态调频（`walt`、底频 `1152/1401`、GPU `0/12`、开 IFPC）；偏好写入 `.cooler_optout`，跨切档与升级保留。
- **手动卸载了 `com.pianomax.app` 会怎样？** 下次开机不会强行重装。如需恢复，点击管理器里模块卡片的「动作（Action）」按钮即可重新流式安装并启动。
- **关掉总开关提示 `err:restore_failed` 怎么办？** 在日志中搜索 `restore_failed`，核对失败节点或热表后重试还原。切勿删除 `/data/adb/.pianomax/`，原热表与系统设置备份均保存在此目录。
- **续航影响多大？** 目前尚未完成同机同负载 A/B 续航对照，日常使用建议保持均衡档。
- **如何向作者反馈问题？** 系统页 → 反馈问题 → 导出完整诊断日志 TXT，或点击「给作者写邮件」（优先附加 TXT，客户端不支持附件时改为正文内联脱敏摘要）。发送前请自行复核内容。

## 已知限制与实测范围

- **使用限制**　无降档模式下，模块不执行温度降档和自动还原。常规模式的保护依赖守护进程和传感器。内存不足仍可能触发系统回收。
- **实机记录**　开发期间的覆盖升级、切档、还原和界面测试使用小米平板 8 Pro（`OS3.0.308.0.WPYCNXM`、Android 16、内核 `6.6.118`、KernelSU Next）。不同固件、负载和散热条件下的结果会有差异。
- **未专项实测范围**：HyperOS 4 / Android 17、Magisk、APatch、长时间游戏帧率稳定性与续航对照。不同固件版本的温区名称与节点权限可能存在差异。

---

<details>
<summary>展开技术原理与目录结构</summary>

### 硬件规格参数

| 单元 | 上限值 | 说明 |
| --- | --- | --- |
| CPU 小核 | 3532800 kHz | `policy0`，6 核，16 档 |
| CPU 大核 | 4320000 kHz | `policy6`，2 核，16 档 |
| GPU | 1100 MHz | 0 档，受 `thermal_pwrlevel` 约束 |
| DDR | 4761000 kHz | `memlat` / `bwmon` 各节点 `max_freq` 与 `boost_freq` |
| LLCC | 1211000 kHz | `memlat` / `bwmon` 各节点 `max_freq` 与 `boost_freq` |

### 调度、异步切换与还原机制

1. **切档与异步同步**：读取 `presets.txt` 并将频点对齐到内核可用阶梯。高控组（性能 / 极限 / 狂暴）共享统一热表（`thermal/overdrive/thermal-normal.conf`），组内互切免重启 `mi_thermald`；切入高档或退回内核档时的热表重载与服务控制转入带代际号的后台任务执行，用户在切档后紧接着修改单项参数会推进代际号并清理过期的挂起状态，避免被旧后台任务覆盖。KernelSU WebUI 桥接走 `/dev/.pianomax-ui` 私有作业队列。
2. **只读封装与热表发现**：无降档模式下将 `cpu_limits`、`thermal_pwrlevel`、`sconfig`、`temp_state` 与 `market_download_limit` 备份原权限后设为 `0444`，退出无降档、关闭软温控或还原时按原权限解封。运行期动态扫描 `/data/vendor/thermal/config/` 下的场景表（排除映射表，HyperOS 3 实测 **47** 张，含 `thermal-boost.conf`），记录 `manifest.v2` SHA-256 并施加 `chattr +i`。
3. **还原顺序**：原值与原权限保存在 `/dev/.pianomax-values/`（拒写节点不留脏快照）。依次执行：解封只读热控接口 → 清除温度伪装 → 启动并行热表还原 → 归还 `sched_boost` 引用计数 → 合法序还原 GPU 档位与 WALT `upmigrate` / `downmigrate`（降 `up` 前先压低 `down` 防 `-EINVAL`）→ 还原调速器与 `core_ctl` → 还原服务与 `scaling_min_freq` 等普通节点 → 等待热表重载完成 → 还原 `bus_dcvs max_freq` 与 `scaling_max_freq`。回读容忍 `perf2-hal` 与触控提频造成的瞬时波动。

### WALT、厂商抑制、内存与保护策略

- **WALT 与总线**：`/proc/sys/walt/sched_boost` 采用单次引用计数投票。分档上迁阈值：性能 `45`、极限 `35`、狂暴 `25`（`down = up - 15`，下限 `5`），并分档设置 `input_boost`、`sched_ed_boost`、`sched_pipeline_busy_boost_pct` 与 `smart_freq`。厂商抑制涵盖 `metis`、`migt`、`glk`、`mi_game`、`mist`、`powersave_mode` 与 `qcom_lpm/parameters/sleep_disabled`。狂暴档同时锁定存在的 `devfreq` 带宽与延迟节点上限（全锁态同时拉满 `min_freq`）。
- **内存参数（Kernel 6.6）**：`min_free_kbytes` 仅在低于 `32768` 时抬至 `32768` 并设置 `extfrag_threshold=500`；不改动 MGLRU 与 `compaction_proactiveness`，避免 6.6 内核不可回收文件缓存引发 OOM 风暴。
- **保护与守护**：守护进程以 `renice -n 10` 运行在 `/dev/cpuset/background/cgroup.procs`，检测关机标志时退出；内核温控档高温保持上限而不向上放开；传感器波动在写锁内复检。

| 保护组 | 传感器来源 | 默认绊线（省电 / 均衡 / 性能 / 极限 / 狂暴） | 恢复条件（连续 15 秒） |
| --- | --- | --- | --- |
| 芯片 | 动态识别 `cpu-*`、`cpuss-*`、`gpuss-*`、`fgpuss-*` | `98 / 105 / 110 / 114 / 120 °C`（可调 `85–120 °C`） | 低于绊线 `3 °C`（降档）/ `6 °C`（还原） |
| DDR | 动态识别 `ddr` / `ddr-*` | `90 °C`（固定，缺失读数拒绝锁频） | 不高于 `84 °C` |
| 机身 / 辅助 | `quiet_therm`、`wifi_therm`、`display_therm`、`backlight_therm`、`charger1_therm`、`conn_therm*`、`xo-therm`（缺失回退 `board_sensor_temp`） | `58 / 62 / 72 / 78 / 90 °C`（可调 `45–90 °C`） | 低于绊线 `2 °C`（降档）/ `3 °C`（还原） |
| OOM 尖峰 | `/proc/vmstat` `oom_kill` 增量 | 10 秒内增量 `≥ 5` 次（常规接管态） | 安全还原（`nolimit=1` 下仅记日志） |

### 温度伪装（默认关闭 · 四档）

| 档位 | 框架层 | 内核层 |
| --- | --- | --- |
| `off` | 解除框架状态覆写 | 清零并恢复真实传感器读数 |
| `lock` | `cmd thermalservice override-status 0` | 不写 `emul_temp` |
| `normal` | 同上 | `22` 个核心计算温区（16 CPU + 6 GPU）写 `25 °C` |
| `max` | 同上 | 在狂暴且 `nolimit=1` 下额外纳入外设计算温区（如 `camera-0/1`、`video`、`cdsp`/`adsp`、`nsphvx-0..2`、`nsphmx-0..3`，`OS3.0.308.0` 实测 `32/32`）；其余场景自动收缩至 `22/22` |

电池、充电、BCL、PMIC、皮肤、`ddr` 与 `socd` 均不参与伪装。高温冷却门禁允许执行 `spoof off`。

### GPU 锁存清除与 10 节体检

模块按 `type=gpu` 动态定位 `cooling_device` 并缓存路径；接管模式下主动清零 `cur_state` 与 `thermal_pwrlevel`，并按当前档位合法顺序写入 `max_pwrlevel` / `min_pwrlevel`。`piano_diag.sh` 提供 10 节只读体检，覆盖模块状态、守护锁、热表归属（含 `thermal_message`、`msm_performance` 双路径、`qcom_lpm`、HAL 服务与 `pause-cpu*`）、频率有效性、伪装残留、保护覆盖、日志汇总、状态漂移、调度相关项与 UFS/ZRAM 健康度。

第 4 节将两组 CPU 上限合并核对。保护降档时按降档目标检查。系统管理温控时，只有两个上限均与本次启动的最新 SS-CPU 记录一致且未超出目标，才标为系统温控记录吻合。第 7 节保留历史回读偏差，避免重复报警。第 9 节列出调度线索，单独检查频率节点权限，以及核心控制启用时最小核心数是否与最大值相同且只读。仅凭模块名、进程或节点权限无法确认写入来源。

安装遇到旧版空标记时，请在开机满 5 分钟后重试。安装器会等待 15 秒，核对后台任务、应用列表、温控备份和已知设置快照。旧任务已退出时，逐项回读恢复结果。存在温控备份、失败标记或未知设置时会保留现场并中止。请保存安装日志，勿手动清空备份目录。

### 从源码构建与测试

依赖工具：Node.js 22+、Go 1.22+（`go-src/go.mod` 指定 `go 1.22`）、Python 3、Android SDK（`aapt2`、`d8`、`zipalign`、`apksigner` 与 JDK 11+，本地验证使用 JDK 21）。Go 单元测试与 `tests/runtime.py` 请在 Linux 下执行。

```sh
# 1. Go 单元测试（18 项）与 ARM64 静态检查
cd go-src && go test -v ./... && GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go vet ./... && cd ..

# 2. 校验伴生 App 源码编译
node tools/build-apk.mjs --verify-only

# 3. 词典、shell 语法、LF 换行、ARM64 编译、APK 校验与打包自洽
node tools/ci-check.mjs

# 4. 隔离后端集成测试（Linux / CI，115 项）
python3 tests/runtime.py

# 5. 发版一致性闸门
node tools/release-gate.mjs v1.0.0-rc.2.2
```

### 目录结构

```text
PianoMax/
├── build.mjs                      # 交叉编译 pm-fast 并打包 release/PianoMax-<version>.zip
├── build.sh                       # build.mjs shell 入口
├── update.json                    # 管理器在线更新清单
├── go-src/                        # pm-fast Go 源码与单元测试
├── apk-src/                       # com.pianomax.app 伴生应用源码
├── module/
│   ├── module.prop                # 模块元数据（v1.0.0-rc.2.2 / versionCode=20）
│   ├── banner.png / launcher.png  # 模块卡片横幅与伴生应用图标
│   ├── presets.txt                # 五档预设数据
│   ├── customize.sh               # 安装校验、升级停止旧守护与自动还原
│   ├── post-fs-data.sh            # 防环启、OTA 预解锁与冷启动 GPU 解锁
│   ├── service.sh                 # 开机应用、守护启动与流式安装伴生 App
│   ├── boot-completed.sh          # KernelSU/APatch 开机后看门狗与伴生 App 检查
│   ├── action.sh                  # 动作按钮（按需重装并启动伴生 App）
│   ├── uninstall.sh               # 校验完整性还原热表、卸载 App 与设置回读确认
│   ├── tune.sh / profile.sh / guard.sh / restore.sh / status.sh / piano_diag.sh
│   ├── manager.apk                # 已签名伴生桌面应用
│   ├── lib/                       # apply / common / export / mail / safety / thermal / ui-job
│   ├── thermal/                   # 加密温控表（运行时共用 overdrive/thermal-normal.conf）
│   └── webroot/                   # PrismGlass 五页签 WebUI、control.sh 与 5 套语言包（433 键）
├── tests/runtime.py               # 隔离环境后端集成测试（115 项）
├── tools/                         # 构建、词典、体检与发布校验脚本
├── release/                       # RELEASE-NOTES-*.md
└── docs/                          # 演示素材与中英文界面截图
```

</details>

## 许可协议

本项目采用 [PolyForm Noncommercial License 1.0.0](LICENSE)（仅限非商业用途）。Copyright (c) 2026 ylx9000.

## 免责声明

刷入前请完整阅读 [DISCLAIMER.md](DISCLAIMER.md)。持续满频高负载运行会产生高温与高功耗，所有风险与后果均由使用者自行承担。
