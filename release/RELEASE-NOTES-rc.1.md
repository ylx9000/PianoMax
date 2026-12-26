# PianoMax v1.0.0-rc.1

小米平板 8 Pro（`piano` / SM8750P），Android 16–17 / HyperOS 3–4，KernelSU / APatch / Magisk。版本号统一为 **`v1.0.0-rc.1` / `versionCode=17`**（衔接 `v1.0.0-beta.14` 的 `16`）。

> [!WARNING]
> **开启无降档模式（`nolimit=1`，狂暴档默认开启）会关闭模块全部软件分级降档及芯片 / 机身 / DDR / 传感器 / OOM 自动还原，仅依赖芯片自身的硬件级过热断电保护。** 日常请使用「均衡」档；狂暴档默认全锁满血（`cooler_lock=1`），建议仅在脱离充电且具备主动散热时使用。刷入前请阅读[风险告知](https://github.com/ylx9000/PianoMax/blob/main/DISCLAIMER.md)。

## 对比 `v1.0.0-beta.14` 的主要变化

| 项 | `v1.0.0-beta.14` (`16`) | `v1.0.0-rc.1` (`17`) |
| --- | --- | --- |
| 驱动架构 | 纯 Shell + KernelSU WebUI | 新增 Go 本地守护 `pm-fast` + 伴生桌面应用 `com.pianomax.app`（兼容 WebUI） |
| 狂暴档 | 默认全锁满血，无动态切换 | 保持**默认全锁满血（`cooler_lock=1`、`nolimit=1`）**，新增开关可切至动态满血（`walt` + 空闲降频 + IFPC） |
| 温控热表 | 28 场景，三档各自部署 | 统一高控热表 `thermal/overdrive/thermal-normal.conf`，动态发现全部场景表（`OS3.0.308.0` 实测 47 张），组内互切免重启 |
| 预设上限 | 省电 `1555/1958` · 均衡 `2400/2841` · 性能 `3321/3993`（DDR `4224`）· 极限 `performance` | 省电 `1785/2246` · 均衡 `2918/3801` · 性能 `3321/4089`（DDR `3686`）· 极限 `3532/4320`（`walt` 底频 `1152/1401`，GPU `0/12`） |
| 温度伪装 `max` | 基础计算温区 | `overdrive` + `nolimit=1` 下纳入 10 个外设计算温区（实测 `32/32`），排除 `ddr` 与 `socd` |
| 遥测与词典 | 5 套语言 × 364 键 | 新增 PMIC、电池电压/电流/净功率、GPU 负载与 SOCD；5 套语言 × 428 键 |
| 升级与卸载 | 升级后关闭；旧卸载流程 | 升级自动还原旧态并保留开启态；卸载核验热表归属与备份完整性并回读设置 |

## 重点改进与修复

- **本地守护与伴生应用**：`pm-fast` 仅监听 `127.0.0.1` 随机端口并启用 256-bit Token、Cookie 与 `Host`/`Origin` 校验；`com.pianomax.app` 源码随仓开源（仅申请 `INTERNET` 权限且明文仅限 `127.0.0.1`/`localhost`，证书 SHA-256 为 `54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2`），采用 `pm install -S` 标准输入流式安装并尊重用户手动卸载。
- **卸载完整性与重装保护**：卸载前校验 `manifest.v2` 归属与备份文件完整性，设置回读确认后才删除快照；同步失败或延迟超时时清理 `uninstall_pending` 并写入 `uninstall_incomplete`，避免永久阻塞后续安装。
- **狂暴全锁校验与状态机修复**：进入或退出全锁执行节点预检与回读校验，失败时尝试还原并关闭模块；修复 `go-src/profile.go` 退回系统温控时漏删 `.level` 导致的 `trip unconfirmed` 误触发；切档保留手动关闭 `nolimit` 与 `cooler_lock` 的选择。
- **总线、动作按钮与兼容性**：五档 DDR / LLCC 上限落到全部 `memlat` / `bwmon` 节点，动态模式 `boost_freq` 跟随底频；动作按钮启动失败时保持总开关原状；修复 dash 下的诊断导出兼容性；`go-src/go.mod` 放宽至 `go 1.22`。

## 安装与升级

在 KernelSU / APatch / Magisk 管理器 → 模块 → 从本地安装，选择 **`PianoMax-v1.0.0-rc.1.zip`**（不要解压或改名），刷入后重启。覆盖升级会自动停止旧守护并还原旧态、保留有效档位与显式偏好（升级前为开启态则重启后保持开启）。若设备已安装版本码高于 `17` 的实验版伴生应用，安装会中止，需先备份设置并手动卸载该实验版应用。
