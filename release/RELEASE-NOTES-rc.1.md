# PianoMax v1.0.0-rc.1

小米平板 8 Pro（`piano` / SM8750P），Android 16–17 / HyperOS 3–4，KernelSU / APatch / Magisk。版本号统一为 **`v1.0.0-rc.1` / `versionCode=17`**（衔接 `v1.0.0-beta.14` 的 `16`）。

> [!WARNING]
> **开启无降档模式（`nolimit=1`，狂暴档默认开启）会关闭模块全部软件分级降档及芯片 / 机身 / DDR / 传感器 / OOM 自动还原，仅依赖芯片自身的硬件级过热断电保护。** 日常请使用「均衡」档；狂暴档默认启用背夹全锁满血（`cooler_lock=1`），建议仅在脱离充电且具备主动散热时使用。刷入前请阅读[风险告知](https://github.com/ylx9000/PianoMax/blob/main/DISCLAIMER.md)。

## 对比 `v1.0.0-beta.14` 变化总表

| 维度 | `v1.0.0-beta.14` (`16`) | `v1.0.0-rc.1` (`17`) |
| --- | --- | --- |
| 驱动架构 | 纯 Shell + KernelSU WebUI | 新增 Go 本地守护 `pm-fast` + 伴生桌面应用 `com.pianomax.app`（兼容 WebUI） |
| 异步切档 | 前台阻塞等待热表重载与服务控制 | `bg.go` 代际后台同步（`.bgsync_state`）+ `lib/ui-job.sh` 私有作业队列 |
| 狂暴档 | 默认全锁满血，无动态切换 | 保持**默认全锁满血（`cooler_lock=1`、`nolimit=1`）**，新增开关可切至动态满血（`walt` + 空闲降频 + 开 IFPC），偏好经 `.cooler_optout` 持久化 |
| 温控热表 | 28 场景，三档各自部署 | 统一高控热表 `thermal/overdrive/thermal-normal.conf`，动态发现全部场景表（`OS3.0.308.0` 实测 47 张，含 `thermal-boost.conf`），组内互切免重启，并行部署与还原 |
| 预设上限 | 省电 `1555/1958` · 均衡 `2400/2841` · 性能 `3321/3993`（DDR `4224`）· 极限 `performance` | 省电 `1785/2246` · 均衡 `2918/3801` · 性能 `3321/4089`（DDR `3686`）· 极限 `3532/4320`（`walt` 底频 `1152/1401`，GPU `0/12`）；五档上限写入全部 `memlat`/`bwmon` |
| WALT / 厂商 / 内存 | 通用 WALT 参数；`tune_mem` 写 MGLRU 与 `compaction_proactiveness` | 分档上迁阈值 `45/35/25` 与分档 `input_boost`/`ed_boost`/`smart_freq`；扩展 `mist`/`metis`/`migt`/`powersave_mode`/`qcom_lpm`；6.6 下 `tune_mem` 停改 MGLRU 与 `compaction_proactiveness` |
| 温度伪装 `max` | 基础计算温区 | `overdrive` + `nolimit=1` 下纳入 10 个外设计算温区（实测 `32/32`），严格排除 `ddr` 与 `socd`；退 `nolimit` 自动收缩至 `22/22` |
| 遥测与词典 | 5 套语言 × 364 键 | 新增顶部四磁贴（含 GPU 负载与电池净功率）、PMIC / 电池 V·I·W / SOCD、智能预警条与背夹 5 态徽章；5 套语言 × 428 键（+64 键） |
| 守护与保护 | 三路温控保护 | 新增 `oom_spike`（10 秒内 `oom_kill >= 5`）、`kernel_hold`、关机优雅退出、锁内传感器复检、热控节点 `0444` 只读封装与批量策略锁 |
| 升级与卸载 | 升级后关闭；旧卸载流程 | 升级自动还原旧态并保留开启态；卸载核验热表归属与备份完整性、`settings` 回读确认并清理孤儿 `uninstall_pending` |
| 构建与测试 | 49 项后端测试 + 旧桌面测试 | 15 项 Go 单测 + ARM64 `go vet`；66 项 `tests/runtime.py`；`tools/build-apk.mjs --verify-only`；Actions `@v7`（Node 24，`cache: false`） |

## 核心新增功能

- **Go 本地常驻守护 `pm-fast`（`go-src/`）**：仅监听 `127.0.0.1` 随机端口，采用 `daemon.lock` 单实例锁、64 字符（256-bit）随机 Token（`/api/*` 仅认 `X-PM-Token`）、`HttpOnly; SameSite=Strict` Cookie、`/?t=` `302` 剥离、`Host`（含 `/health`）与 `Origin` 校验。提供 HTTP 路由（`/`、`/health`、`/internal/insets.css`、`/api/status`、`/api/presets`、`/api/log`、`/api/profile`、`/api/exec`）与 CLI 子命令，构建与 CI 现场交叉编译，不提交二进制产物。
- **伴生桌面应用 `com.pianomax.app`（`apk-src/`）**：仅申请 `INTERNET` 权限，`network_security_config.xml` 仅放行 `127.0.0.1`/`localhost` 明文通信，`allowBackup="false"`，WebView 禁文件/内容访问与混合内容。支持真 Edge-to-Edge 全屏、状态栏深浅联动、剪贴板/下载目录/外链桥接、12 次冷启重试与双语错误页。签名证书 SHA-256 为 `54dbd94cdaaff1cea482b46dec29f9001b5e97019ab1ccad02b3f1728719bab2`，由 `tools/build-apk.mjs` 可复现构建校验。
- **异步切档与后台同步**：`bg.go` 代际号（`switchGen`）托管耗时热表重载与服务控制并写入 `.bgsync_state`，防连点切档竞态；`lib/ui-job.sh` 提供 `/dev/.pianomax-ui` 私有作业队列。
- **狂暴双形态与背夹全锁校验**：默认开启全锁满血（`cooler_lock=1`、`nolimit=1`）；关闭「背夹全锁模式」开关后切至动态满血（`walt`、底频 `1152/1401`、GPU `0/12`、开 IFPC），写入 `.cooler_optout` 跨切档与升级保留。切换前后执行节点预检与回读确认，UI 增加 150 ms 连点防抖。
- **仪表盘与诊断预警**：新增 CPU / GPU 830（含负载 `%`）/ 电池净功率 / 热态雷达四磁贴，接入 PMIC、电压/电流/净功率、SOCD 与实时预警（`vbat_sag`、`low_bat_chg`、`socd_high`、`thermal_wall`、外部冲突点名与后台同步状态）；5 套语言扩充至 **428 键**。

## 调度、热表与底层变更

- **统一高控热表与 47 场景动态发现**：性能 / 极限 / 狂暴共享 `thermal/overdrive/thermal-normal.conf`（组内互切免重启 `mi_thermald`）；`pm_resolve_scenes` 动态扫描全部场景表（实测 47 张，含 `thermal-boost.conf`），热表部署与还原改为 `*_start` / `*_finish` 异步并行。
- **五档预设与总线上限**：`powersave` `1785/2246` (GPU `9`)、`balanced` `2918/3801` (GPU `4`)、`performance` `3321/4089` (GPU `1`, DDR `3686`)、`extreme` `3532/4320` (`walt` 底频 `1152/1401`, GPU `0/12`)；DDR / LLCC 上限同步写入全部 `memlat`/`bwmon` 节点，动态模式 `boost_freq` 跟随底频。
- **WALT、厂商抑制与 Kernel 6.6 内存调优**：分档上迁阈值 `45/35/25`、分档 `input_boost` / `ed_boost` / `smart_freq`；扩展 `mist` / `metis` / `migt` / `powersave_mode` / `qcom_lpm` 抑制；`tune_mem` 不再改动 6.6 内核 MGLRU 与 `compaction_proactiveness`，`min_free_kbytes` 下限 `32768`。
- **只读封装与批量锁**：`pm_od_seal_thermal` 对 5 个热控节点施 `0444` 只读封装（`pm_od_unseal_all` 完整还原）；`pm_policy_batch_begin/end` 批量管理权限；`pm_skip_cache` 缓存不存在的可选节点；`pm_downgrade_tier` 支持高控组内增量降档释放。
- **温度伪装与 10 节体检**：`max`（仅狂暴且 `nolimit=1`）纳入 10 个外设计算温区（实测 `32/32`）并严格排除 `ddr` 与 `socd`，退 `nolimit` 自动收缩至 `22/22`，高温门禁放行 `spoof off`。`piano_diag.sh` 增补 `thermal_message`、`msm_performance` 双路径、`qcom_lpm`、HAL 服务、`pause-cpu*` 与孤儿伪装温区检测。

## 关键稳定性与体验修复

- **疯点背夹全锁误关总开关**：容忍 WALT `input_boost` 与 Perf HAL 在退出全锁回读瞬间造成的 `scaling_min_freq` 与 GPU `min_pwrlevel` 触控提频波动，防止 `pm_cooler_abort` 误触发 `tune.sh off` 导致后续伪装返回 `err:switched_off`。
- **WALT 迁移还原与 `msm_performance` 回读**：`restore.sh` 与 `go-src/profile.go` 在恢复 `sched_upmigrate` / `sched_group_upmigrate` 前先压低高于目标值的 `downmigrate`（消除 `-EINVAL`），并容忍 `perf2-hal` 瞬时覆盖 `msm_performance/parameters/cpu_{min,max}_freq`。
- **卸载完整性与防重装锁死**：校验 `manifest.v2` 归属与备份完整性，`settings` 回读确认后才删除快照；同步失败或延迟超时时清理 `uninstall_pending` 并写入 `uninstall_incomplete`，避免永久阻断后续安装。
- **守护、状态机与伴生应用修复**：修复 `go-src/profile.go` 退回内核温控漏删 `.level` 导致 `guard.sh` 误报 `trip unconfirmed`；修复重复选择狂暴重置手动关闭 `.nolimit` 偏好与补充冷却预检；修复 `pm-fast daemon` 拦截 `restore` 未停守护且返回 `"restore done"` 报错；修复 `MainActivity.onPageFinished` 覆盖错误页卡死；`guard.sh` 补充 `kernel_hold`、关机优雅退出、锁内瞬时传感器复检、GPU 合法序复写与 `od_sync` 60 秒告警节流（`renice +10` + `background` cpuset）；修复 dash 诊断导出兼容与 `pm_fast_test.go` `TBack` 隔离。

## 已通过验证与实机核验

- **真机实测（小米平板 8 Pro / `OS3.0.308.0.WPYCNXM` / Android 16 / Kernel `6.6.118` / KernelSU Next）**：冷启动（`balanced`、`on`）、狂暴默认全锁、连续 6 轮 12 次快速切换背夹全锁 **12/12 通过**、动态模式（`walt` / `1152/1401` / GPU `12` / IFPC `1` / DDR `2092000` / LLCC `806000`）、`spoof max`（`32` 区，零 `ddr`/`socd`）与 `spoof off`（`0` 区）、返回均衡及 `tune.sh off/on` 全部正常；`piano_diag.sh` 报告 `ok=11 warn=5 fail=0`，无新增 `E` 级日志。
- **自动化验证**：`go test -v ./...`（15 项）与 ARM64 `go vet` 通过；`node tools/build-apk.mjs --verify-only` 通过；`node tools/ci-check.mjs`（21 脚本 `sh -n`、全仓 LF、5×428 词典、ARM64 ELF、`manager.apk` `aapt2`、ZIP 40 条目 CRC 与 `unzip -t`）通过；`python3 tests/runtime.py` **66/66 通过**（CI 与 Release 工作流均 0 警告）。

## 安装与升级

在 KernelSU / APatch / Magisk 管理器 → 模块 → 从本地安装，选择 **`PianoMax-v1.0.0-rc.1.zip`**（不要解压或改名），刷入后重启。覆盖升级会自动停止旧守护并还原旧态、保留有效档位与显式偏好（升级前为开启态则重启后保持开启）。若设备已安装版本码高于 `17` 的实验版伴生应用，安装会中止，需先备份设置并手动卸载该实验版应用。模块卡片「动作（Action）」按钮用于启动或按需流式重装伴生应用，失败时保持总开关不变。
