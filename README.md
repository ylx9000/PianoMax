<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-light.png">
  <img src="docs/logo.png" width="128" alt="PianoMax logo">
</picture>

# PianoMax

**小米平板 8 Pro（`piano` / SM8750P）专用 KernelSU 频控与温控调度模块（内置 Go 常驻守护 `pm-fast`、伴生桌面应用与五页签 WebUI）**

[English](README.en.md) · 更新日志见 [CHANGELOG.md](CHANGELOG.md)

![release](https://img.shields.io/github/v/release/ylx9000/PianoMax?style=flat-square)
![downloads](https://img.shields.io/github/downloads/ylx9000/PianoMax/total?style=flat-square)
![stars](https://img.shields.io/github/stars/ylx9000/PianoMax?style=social)
![platform](https://img.shields.io/badge/platform-Android%2016%E2%80%9317%20%2F%20HyperOS%203%E2%80%934-blue?style=flat-square)
![device](https://img.shields.io/badge/device-piano%20(Xiaomi%20Pad%208%20Pro)-orange?style=flat-square)
![license](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey?style=flat-square)

</div>

- **省电 / 均衡 / 性能 / 极限 / 狂暴**五档。新装默认**均衡**（交还系统内核温控）。性能与极限采用 `walt` 动态调频并保留软件绊线保护；主动选择**狂暴**默认开启**全锁满血（`cooler_lock=1`、`nolimit=1`）**，锁死 CPU `3.53 / 4.32 GHz`（`performance`）、GPU `1100 MHz`（0/0 档）、DDR `4761 MHz`、LLCC `1211 MHz`，禁用深睡与 IFPC 并停用 `poweropt-service`，不设倒计时。需要动态调频时，可在狂暴档内关闭「背夹全锁模式」开关（`cooler_lock=0`），切回 `walt`、动态底频与空闲降频。
- **Go 守护 `pm-fast` + 伴生桌面应用**：切换与遥测由 `go-src/` 交叉编译的 `pm-fast`（仅监听 `127.0.0.1` 随机端口 + 256-bit 随机 Token + Cookie/Host/Origin 校验）驱动，同温控组切档与状态查询为毫秒级。伴生应用 `com.pianomax.app`（`apk-src/` 开源可复现编译）直连本地守护，同时兼容 KernelSU 自带 WebUI。
- **双轨温控 + 统一高控热表**：省电 / 均衡沿用原厂内核温控（GPU 受热限时延后补写）；性能 / 极限 / 狂暴共享统一高控热表（`thermal/overdrive/thermal-normal.conf`），运行期动态发现并覆盖全部场景表（`piano` HyperOS 3 上实测 **47** 张，`manifest.v2` + `chattr +i`），高档组内互切免重启 `mi_thermald`。常规模式保留芯片 / 机身 / DDR 90 °C 三路保护，温控页提供默认关闭的四档 25 °C 温度伪装。
- **五页签 WebUI（5 套语言 × 428 键）**：支持日夜切换波纹动画、背夹全锁回读校验、PMIC / 电池电压电流功率 / GPU 负载与 SOCD 遥测、CPU/GPU/DDR/LLCC 微调、WALT 调优、ZRAM 实况与温和整理、在线日志、10 节体检、一键邮件反馈与脱敏诊断导出；内置 40 秒开机防环启与跨 OTA 热表预解锁保护。

> [!WARNING]
> 仅支持小米平板 8 Pro（`piano` / SM8750P，Android 16–17 / HyperOS 3–4，KernelSU / APatch / Magisk）。**开启无降档模式（`nolimit=1`，狂暴档默认开启）会关闭模块全部软件分级降档及芯片 / 机身 / DDR / 传感器 / OOM 自动还原，仅依赖芯片自身的硬件级过热断电保护。** 持续满频会显著提高温度、功耗与电池负担。已在小米平板 8 Pro（`OS3.0.308.0.WPYCNXM` / Android 16 / Kernel `6.6.118`）实机验证。[刷入前请阅读完整风险告知](DISCLAIMER.md)。
>
> **升级提示**：覆盖安装时 `customize.sh` 自动停止旧守护并还原活跃状态，保留有效档位以及狂暴档下显式关闭无降档（`.nolimit_optout`）、关闭背夹全锁（`.cooler_optout`）与温控归属的选择；若旧版存在无法自动还原的挂起状态，安装中止以保护备份。[本版与 beta.14 对比和升级说明](release/RELEASE-NOTES-rc.1.md)。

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
| 卸载模块 | 校验热表归属与备份完整性后立即还原文件与软链；系统就绪后卸载 `com.pianomax.app`、恢复 Joyose 与刷新率并校验回读，失败时保留恢复材料并写入 `uninstall_incomplete` |

历史版本见 [Releases](https://github.com/ylx9000/PianoMax/releases)。点击模块卡片上的**动作按钮（Action）**优先启动桌面伴生应用 `com.pianomax.app`（若之前手动卸载过，会重新流式安装并启动）；重装或启动失败时保持原有总开关状态不变。

若设备已安装版本码高于 `17` 的实验版伴生应用，安装会中止；请先备份所需设置并手动卸载实验版应用后再刷入。若提示上次卸载未完成，请保留 `/data/adb/.pianomax/` 中的备份并检查恢复状态。

## 伴生桌面应用与本地守护

- **`bin/pm-fast`（源码 `go-src/`）**：打包与 CI 现场交叉编译为 `linux/arm64` 静态二进制，不提交至 Git。仅监听 `127.0.0.1` 随机端口，使用 `daemon.lock` 单实例锁、64 字符（256-bit）随机 Token（`/api/*` 仅认 `X-PM-Token` 请求头）、`HttpOnly; SameSite=Strict` Cookie，并校验 `Host`（含 `/health`）与 `Origin`（非法请求返回 `403`）。软链至 `/data/adb/ksu/bin/pm-fast` 或 `/data/adb/ap/bin/pm-fast`。
- **`manager.apk`（`com.pianomax.app`，源码 `apk-src/`）**：
  - **仅申请 1 项权限**：`android.permission.INTERNET`（用于访问本机 `127.0.0.1` 回环端口）。
  - **网络安全配置**：`network_security_config.xml` 全局禁用明文 HTTP，仅对 `127.0.0.1` 与 `localhost` 放行；`allowBackup="false"`，WebView 禁用文件/内容访问与混合内容。
  - **签名指纹（SHA-256）**：`54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2`（`CN=PianoMax, OU=Piano, O=PianoMax, C=CN`）。
  - **安装与卸载策略**：首次安装时由 `service.sh` / `boot-completed.sh` 通过标准输入流（`pm install -r -i com.android.shell -S <size>`）静默安装；应用处于已安装状态且 APK 哈希变化时自动升级。**手动卸载桌面应用后，开机不强行重装**；如需恢复可点击模块卡片 Action 按钮。卸载模块后自动卸载 `com.pianomax.app`。
  - **源码自编与校验**：运行 `node tools/build-apk.mjs --verify-only` 验证独立编译（CI 每次提交与发版均运行）；传入自有 `PM_KEYSTORE` / `PM_KEY_ALIAS` / `PM_KEYSTORE_PASS` 可自行签名。

## 五个档位

预设数据以 `module/presets.txt` 为唯一真相源。总线上限写入 DDR / LLCC 下各 `memlat`、`bwmon` 调频节点的 `max_freq`，约束各节点投票上限；系统温控仍可能在内核温控档位下收紧 CPU 上限。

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
| 交互与进程架构 | 纯 Shell + KernelSU WebUI | 新增 Go 本地守护 `pm-fast` 与伴生桌面应用 `com.pianomax.app`（兼容 KernelSU WebUI），同组切档与状态读取毫秒级 |
| 狂暴档模式 | 默认全锁满血（`nolimit=1`），无独立动态模式切换 | 保持**默认全锁满血（`cooler_lock=1`、`nolimit=1`）**，新增「背夹全锁模式」开关支持退回动态满血（`walt` + 空闲降频 + IFPC），偏好经 `.cooler_optout` 跨切档与升级保留 |
| 高控热表与切换 | 28 场景，三档各自部署不同热表（组内切换重启 `mi_thermald`） | 性能 / 极限 / 狂暴共享 `thermal/overdrive/thermal-normal.conf`，运行期动态发现全部场景表（`OS3.0.308.0` 实测 47 张），组内互切免重启 |
| 预设与调速器 | 省电 `1555/1958` · 均衡 `2400/2841` · 性能 `3321/3993`（DDR `4224`）· 极限全锁 `2400/2841` `performance` | 省电 `1785/2246` · 均衡 `2918/3801` · 性能 `3321/4089`（DDR `3686`）· 极限 `3532/4320`（`walt` 动态底频 `1152/1401`，GPU `0/12`），五档总线上限同步写入全部 `memlat`/`bwmon` |
| 温度伪装 `max` | 基础计算温区 | `overdrive` + `nolimit=1` 下纳入 10 个外设计算温区（实测 `32/32`），严格排除 `ddr` 与 `socd`；关闭 `nolimit` 自动收缩至 `22/22` |
| 遥测与国际化 | 5 套语言 × 364 键 | 新增 PMIC、电池电压/电流/净功率、GPU 负载与 SOCD 遥测；5 套语言 × 428 键 |
| 升级与卸载 | 升级后保持关闭；旧卸载流程 | 升级自动停止旧守护并还原旧态、保留原开启态；卸载核验热表归属与备份完整性、回读系统设置、无孤儿 `uninstall_pending` 锁死重装 |

## WebUI 界面预览

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="docs/theme.gif" width="480" alt="日夜切换，入夜为蓝色波纹，转亮为金色波纹"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">点击查看日夜切换演示 · MP4 · 7.9 秒</a></p>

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
<p align="center"><sub>WebUI 界面示意（截自早期版本）。</sub></p>

五套语言（简体中文 / 繁體中文 / English / 文言文 / Pirate Speak），各 **428 键**，可通过右上角地球图标或系统页切换。

## 温度伪装（默认关闭 · 四档）

- **`off`**：彻底清零，恢复真实传感器温度与框架热状态。
- **`lock`**：仅执行框架状态覆写（`cmd thermalservice override-status 0`），不写 `emul_temp`。
- **`normal`**：框架覆写 + 写入 `22` 个核心计算温区（16 CPU + 6 GPU）为 `25 °C`。
- **`max`**：在 `overdrive` 且 `nolimit=1` 时，在 `normal` 基础上纳入外设计算温区（如 `camera-0/1`、`video`、`cdsp`/`adsp`、`nsphvx-0..2`、`nsphmx-0..3`，`OS3.0.308.0` 实测新增 `10` 个，合计 `32/32`）；在 `performance` / `extreme` 或 `nolimit=0` 时自动退化至与 `normal` 相同的 `22` 个核心计算温区。

电池、充电、BCL、PMIC、皮肤、`ddr` 及电量亏电指标 `socd` 均不在伪装白名单内。

## 与其他模块同装

**建议将 PianoMax 作为唯一的性能与温控调度模块使用。** 冲突扫描已覆盖 `system/vendor/odm` 热表、脚本中的 `mi_thermald` / `scaling_max_freq` / `max_pwrlevel` / `core_ctl` 以及 `service.d/*.sh`。若与 Scene 或其他改频/温控模块共存，请先关闭对方对应的频率或温控接管功能。

## 从源码构建与测试

请在 Linux 下运行 Go 测试及 `tests/runtime.py`。依赖工具：Node.js 22+、Go 1.22+、Python 3、Android SDK（编译/校验 `apk-src/` 需要 `aapt2`、`d8`、`zipalign`、`apksigner` 与 JDK 11+，本地验证使用 JDK 21）。

```sh
# 1. Go 静态检查与单元测试
cd go-src && go test -v ./... && GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go vet ./... && cd ..

# 2. 校验伴生 App 源码编译（签名构建需设置 PM_KEYSTORE / PM_KEY_ALIAS / PM_KEYSTORE_PASS）
node tools/build-apk.mjs --verify-only

# 3. 词典、shell 语法、LF 换行、Go ARM64 编译、APK 版本与打包自洽校验
node tools/ci-check.mjs

# 4. 后端集成测试（Linux / CI）
python3 tests/runtime.py
```

## 目录结构

```text
PianoMax/
├── build.mjs                      # 交叉编译 pm-fast 并打包 release/PianoMax-<version>.zip
├── build.sh                       # 调用 build.mjs 的 shell 入口
├── update.json                    # 管理器在线更新清单
├── go-src/                        # pm-fast Go 源码（本地 HTTP 守护 / 切档 / 状态 / 热表 / 单测）
├── apk-src/                       # com.pianomax.app 伴生应用源码（MainActivity / 资源 / 安全配置）
├── module/
│   ├── module.prop                # 模块元数据（v1.0.0-rc.1 / versionCode=17）
│   ├── presets.txt                # 五档预设唯一真相源
│   ├── customize.sh               # 安装与覆盖升级自动还原逻辑
│   ├── post-fs-data.sh            # 防环启、OTA 预解锁与冷启动 GPU 解锁
│   ├── service.sh                 # 开机应用、守护启动与流式安装伴生 App
│   ├── boot-completed.sh          # KernelSU/APatch 开机后看门狗与伴生 App 检查
│   ├── action.sh                  # 动作按钮（重装/启动伴生 App，失败保持总开关不变）
│   ├── uninstall.sh               # 完整性校验还原热表、系统就绪后卸载 App 并回读设置
│   ├── tune.sh / profile.sh / guard.sh / restore.sh / status.sh / piano_diag.sh
│   ├── manager.apk                # 由 tools/build-apk.mjs 构建签名的伴生桌面应用
│   ├── lib/                       # apply / common / export / mail / safety / thermal / ui-job
│   ├── thermal/                   # 加密温控源表（高控档统一使用 overdrive/thermal-normal.conf）
│   └── webroot/                   # 五页签 WebUI、control.sh 与 5 套语言包（428 键）
├── tests/runtime.py               # 隔离环境后端集成测试（66 项）
├── tools/                         # build-apk / ci-check / check-locales / release-gate / release-check / make-release-body
├── release/                       # 各版本 RELEASE-NOTES-*.md
└── docs/                          # 演示素材与界面截图
```

## 许可证

本项目遵循 [PolyForm Noncommercial License 1.0.0](LICENSE)（仅限非商业用途）。热表与硬件安全风险请阅读 [DISCLAIMER.md](DISCLAIMER.md)。
