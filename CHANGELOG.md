# 更新日志

本文件记录 PianoMax 每个公开版本的关键改动。版本号遵循语义化约定。

## v1.0.0-rc.2.2 - 2026-12-29

版本码 `20`。从 RC 2.1 可直接覆盖安装，重启一次即可。

### 安装与升级

- 刷入日志新增玫瑰图案和作者署名，并显示模块版本、所选档位和温控方式。
- 同一系统版本下，覆盖升级、重启和再次点选当前档位都会保留有效的温控选择。修复性能、极限搭配系统温控，以及均衡搭配模块温控时，设置可能被默认值覆盖的问题。
- 切换到系统温控时，清理不兼容的全锁、无降档和最低频率设置。检测到系统版本变化时，回到均衡与系统温控，并保持调度关闭，等待重新开启。

### 频率还原与守护

- 修复部分内核返回的 CPU 频率请求带有行尾空格，导致覆盖升级或还原失败的问题。恢复前会核对当前请求，避免重新写入先前短暂抬高的最低频率。
- 系统温控下，任一组 CPU 上限写入失败后立即停止本轮写入并尝试还原，避免继续改动另一组。还原未完成时，界面会提示如何重试。
- 设备唤醒后，如果系统温控下的守护进程仍在运行但心跳延迟，会再观察最多 5 秒，减少不必要的重启。

### 卸载与重装

- 卸载后再次核对主用户的伴生应用列表、刷新率和系统设置。查询失败时保留恢复记录，等系统就绪后再尝试。
- 重装时检查旧版遗留的清理标记。确认旧任务已结束且设置已恢复后才继续安装。遇到无法确认的备份或恢复失败记录时，保留现场并提示原因。

### 界面与诊断

- 系统页分别展示小核与大核的目标上限、降档目标、实际上限和瞬时频率。区分当前降档、系统调频和历史记录，减少重复警告。
- 诊断报告增加频率节点权限、核心数量限制和可选设置跳过明细，列出原因、次数与对应节点。同步更新五套界面语言。

## v1.0.0-rc.2.1 - 2026-12-28

版本码 `19`。RC2 用户可以直接覆盖升级，重启后生效。

- 卸载后立即重装时，安装器会等待后台清理，最多 15 秒。清理结束后继续安装，期间遇到恢复失败会中止并提示原因。
- 卸载后的后台任务在前 15 秒逐秒检查系统状态，之后每 3 秒检查一次。保留温控表等文件的恢复失败记录，避免后续设置清理成功时将其清除。
- 新版卸载时记录本次启动标识。只有确认跨过重启、系统已就绪、旧模块和桌面应用均已移除，且没有待恢复的设置、温控表备份或失败标记时，才会清除残留的等待标记。旧版空标记不会被自动删除。
- 增加 9 项安装与卸载回归测试，覆盖清理完成、等待超时、失败状态切换、跨重启残留和备份保护。

## v1.0.0-rc.2 - 2026-12-27

版本码 `18`。模块、桌面应用和 `pm-fast` 同步更新。五档参数与 RC1 相同。

### 界面与桌面应用

- 滚动和切档时保留底栏折射，动效停下后恢复完整色散。调整浅色背景和开关动效。
- 电池卡片按净电流显示充放电方向。插着充电线但电池仍在供电时，会显示放电。
- 点小 Logo 打开粒子玫瑰。点花朵或字幕依次切换五句话，重新打开时接着上次的进度。第五句有单独的收尾动画。
- 桌面应用记住上次的深浅色，开机等待服务时显示连接进度。按返回键优先关闭弹窗，诊断日志可通过系统分享菜单发送。

### 切档与还原

- 修复切档后立即调参时，后台任务覆盖新设置或一直显示同步中的问题。
- 修复手动调整 GPU 后重新开启背夹全锁仍沿用旧档位的问题。DDR、LLCC 滑块调高时会先调整对应的频率上限。
- 从狂暴档关闭软温控时，一并清理无降档状态和节点只读限制，恢复相关温区。修正覆盖升级时把普通档位的设置误当作狂暴偏好的问题。
- 模块扫描结果只作排查参考。诊断页记录频控节点的只读重试，导出日志保留完整参数和版本号，并修正同一行 IP 地址的脱敏。

### 守护与诊断

- 提前启动 `pm-fast`，关闭总开关时直接调用还原流程。导出和诊断无需独占切档队列。
- 将心跳和临时状态优先写入 `/dev/.pianomax-runtime`。内核温控且温度平稳时降低轮询频率，正常关机时清理启动标记。
- 补齐 Go 路径的调速器偏好和带宽节点处理，调整 GPU 上下限写入顺序。退出狂暴后检查 Joyose 和 `poweropt` 的恢复状态。
- 无降档开启时，进入狂暴仍检查传感器读数有效性，跳过温度阈值拦截。保留降档保护时继续检查阈值。高温时允许降低频率上限和关闭部分调节项。
- 状态输出增加 `cooler_optout` 和 `ext_lock_444`，刷新率缓存定期更新。修复 Android Shell 读取部分 `/proc/sys` 参数截断和误遮盖调度节点名的问题。
- 发布流程支持按线上原包重新计算说明页校验值。新增守护日志计数、总线调节、参数覆盖、温控还原和日志导出等回归测试。

## v1.0.0-rc.1 - 2026-12-27

版本码 `17`（衔接 `v1.0.0-beta.14` 的 `16`）。本版新增 Go 本地常驻守护 `pm-fast`、伴生桌面应用 `com.pianomax.app` 与异步后台同步机制，保留狂暴档**默认全锁满血（`cooler_lock=1`、`nolimit=1`）**并新增切回动态满血的开关；统一三档高控热表并动态发现全部场景表，扩充四磁贴遥测与诊断预警条，完善 `oom_spike` 保护、卸载完整性校验、触控提频回读容忍与测试覆盖。`module.prop`、`update.json`、`manager.apk` 与 `pm-fast` 版本号统一为 `v1.0.0-rc.1` / `17`。

### 新增

- **Go 本地常驻守护 `pm-fast`（`go-src/`）**：替代高频 `ksud` 派生，同温控组切档与状态读取为毫秒级；仅监听 `127.0.0.1` 随机端口，采用 `daemon.lock` 单实例锁、64 字符（256-bit）随机 hex Token（`/api/*` 仅认 `X-PM-Token` 请求头）、`HttpOnly; SameSite=Strict` Cookie、`/?t=` `302` 重定向剥离 Token、`Host`（含 `/health`）与 `Origin` 校验（非法返回 `403`）。提供 HTTP 路由（`/`、`/health`、`/internal/insets.css`、`/api/status`、`/api/presets`、`/api/log`、`/api/profile`、`/api/exec`）与 CLI 子命令（`version`、`status`、`profile`、`restore`、`daemon`、`sync-auth`、`stop-daemon`、`bg-sync`），软链至 `/data/adb/{ksu,ap}/bin/pm-fast`。构建与 CI 现场交叉编译，仓库不再追踪二进制产物。
- **伴生桌面应用 `com.pianomax.app`（`apk-src/`）**：轻量原生 WebView 外壳（仅申请 `INTERNET` 权限，`network_security_config.xml` 仅放行 `127.0.0.1`/`localhost` 明文通信，`allowBackup="false"`，禁用文件/内容访问与混合内容），支持真 Edge-to-Edge 全屏（`--pm-inset-*`）、系统栏深浅联动、白底黑玫瑰自适应图标、剪贴板/下载目录/外链 JS 桥接、冷启 12 次重试（800 ms）与双语错误页；新增跨平台构建与校验脚本 `tools/build-apk.mjs`（支持 `--verify-only` 与自定义签名变量）。
- **异步后台同步与作业队列（`go-src/bg.go`、`module/lib/ui-job.sh`）**：高耗时热表重载、`mi_thermald` 确认与 `poweropt`/`joyose` 控制转入代际号（`switchGen`）保护的 `bg-sync` 后台任务并写入 `.bgsync_state`，防连点切档竞态；KernelSU WebUI 通过 `/dev/.pianomax-ui/job.XXXXXXXX` 私有作业目录异步执行命令。
- **狂暴动态模式切换开关**：狂暴档继续默认开启全锁满血（`cooler_lock=1`、`nolimit=1`：CPU `3.53/4.32 GHz` `performance`、GPU `1100 MHz` `0/0`、DDR `4761` / LLCC `1211` 全锁、禁深睡与 IFPC、停 `poweropt-service`）；关闭「背夹全锁模式」开关后切至动态满血（`walt` + 底频 `1152/1401` + GPU `0/12` + 开 IFPC），写入 `.cooler_optout` 跨切档与升级保留。切换前后执行节点预检与回读校验，UI 增加 150 ms 连点防抖，异常失败自动尝试还原并关闭模块。
- **遥测看板、预警条与词典扩展**：WebUI 顶部重构为四磁贴（`CPU GHz`、`GPU 830` 实时负载 `%`、`电池净功率`、`热态雷达`）；新增 PMIC（`pm8550_tz`/`pmih010x_tz`）、电池电压/电流/净功率、GPU 负载与 SOCD 遥测；新增实时诊断预警条（`vbat_sag` `<3600 mV`、`low_bat_chg` `<20%`、`socd_high` `>=85`、`thermal_wall` `>=98 °C`、外部冲突点名与后台同步进度）及背夹全锁 5 态徽章；5 套语言包扩展至 **428 键**（较 `beta.14` 新增 64 键）。
- **封装锁、批量权限锁与保护机制**：新增 `pm_od_seal_thermal` / `pm_od_unseal_all`（`nolimit=1` 下备份权限并对 `cpu_limits`、`thermal_pwrlevel`、`sconfig`、`temp_state`、`market_download_limit` 施 `0444` 只读封装）、`pm_policy_batch_begin/end` 批量权限锁、`pm_skip_cache` 不存在节点缓存、`pm_downgrade_tier` 高控组内增量降档释放，以及守护进程 `oom_spike` 保护（10 秒内 `/proc/vmstat` `oom_kill` 增量 `>= 5` 时在非 `nolimit` 模式下触发安全还原）。

### 变更

- **统一高控热表与动态场景发现**：性能 / 极限 / 狂暴通过 `pm_thermal_table_key` 共享 `thermal/overdrive/thermal-normal.conf`（组内互切免重启 `mi_thermald`）；`pm_resolve_scenes` 运行期动态发现并覆盖全部场景表（`piano` HyperOS 3 上实测 47 张，含 `thermal-boost.conf`，记录 `scenes.list`）；热表部署与还原拆为 `*_start`/`*_finish` 与节点写入并行重叠重载等待。
- **预设参数与总线上限（对比 `v1.0.0-beta.14`）**：
  - 省电：`1785600 / 2246400`、GPU `9/12`、DDR `1555000`、LLCC `600000`（原 `1555200 / 1958400`、GPU `10`、DDR `1353000`、LLCC `533000`）。
  - 均衡：`2918400 / 3801600`、GPU `4/12`（原 `2400000 / 2841600`、GPU `6`）。
  - 性能：`3321600 / 4089600`、GPU `1/12`、DDR `3686000 / 1555000`、LLCC `1066000 / 600000`、绊线 `110 / 72 °C`（原 `3321600 / 3993600`、GPU `2`、DDR `4224000`、绊线 `112 / 74 °C`）。
  - 极限：`3532800 / 4320000`、`walt` 动态底频 `1152000 / 1401600`、GPU `0/12`、绊线 `114 / 78 °C`（原 `performance` 底频 `2400000 / 2841600`、GPU `0/3`、绊线 `116 / 82 °C`）。
  - 五档 DDR / LLCC 上限同步写入各 `memlat` / `bwmon` 调频节点 `max_freq`；动态模式下 `boost_freq` 跟随底频。
- **WALT、厂商抑制与内存调优**：WALT 默认上迁阈值调整为 `45`（性能）/ `35`（极限）/ `25`（狂暴），并分档写入 `input_boost_freq`/`input_boost_ms`、`sched_ed_boost`、`sched_pipeline_busy_boost_pct` 与 `cluster{0,1}/smart_freq/ipc_freq_levels`；厂商干预抑制扩展 `mist`（`mist_memlat_vote_enable=0`）、`metis`、`migt`、`powersave_mode` 与 `qcom_lpm/parameters/sleep_disabled`；`tune_mem` 在 Kernel 6.6 上停改 MGLRU 与 `compaction_proactiveness`，`min_free_kbytes` 下限调为 `32768`。
- **温度伪装与 10 节体检扩展**：`max` 模式（仅狂暴且 `nolimit=1`）纳入 10 个外设计算温区（实测 `32/32`），严格排除 `socd` 与 `ddr`；关闭 `nolimit` 自动收缩至 `22/22`，高温门禁放行 `spoof off`。`piano_diag.sh` 增补 `thermal_message`、`msm_performance` 内核/模块双路径 `cpu_max_freq`、`qcom_lpm`、HAL 服务状态（`perf2-hal-1-0`/`miperf2-hal`/`poweropt-service`）、活跃 `pause-cpu*` 冷却设备与孤儿伪装温区核对。
- **守护调度、动作按钮与升级流程**：`guard.sh` 启动执行 `renice -n 10` 并移入 `/dev/cpuset/background/cgroup.procs`；模块卡片 Action 优先拉起伴生应用（手动卸载过时流式重装），重装或启动失败时保持总开关原状；`service.sh` / `boot-completed.sh` / `action.sh` 改用 `pm install -S` 标准输入流式安装并加互斥锁，尊重用户手动卸载；覆盖升级自动停止旧守护并还原旧态，保持原开启态与显式偏好（`.nolimit_optout`、`.cooler_optout`、温控归属）。检测到版本码高于 `17` 的实验版伴生应用时中止安装。
- **风险提示校正**：如实标明 `nolimit=1` 关闭全部软件分级降档及芯片 / 机身 / DDR / 传感器 / OOM 自动还原（仅剩芯片硬件级过热断电保护）。

### 修复

- **疯点背夹全锁误关总开关**：`module/webroot/control.sh` 中 `pm_cooler_readback 0` 容忍 WALT `input_boost` 与 Perf HAL 瞬时触控提频导致的 `scaling_min_freq` 与 GPU `min_pwrlevel` 抬高（保留 `gov != performance`、`ddr=2092000`、`llcc=806000`、`ifpc=1`、`sleep=0|N` 与 `poweropt` 还原等严格校验），消除快速切换时误触发 `pm_cooler_abort` → `tune.sh off` 及后续伪装返回 `err:switched_off` 的问题。
- **WALT 迁移还原与 `msm_performance` 回读**：`go-src/profile.go` 与 `module/restore.sh` 在还原 `sched_upmigrate` / `sched_group_upmigrate` 前先压低高于目标值的 `downmigrate`（避免内核拒绝 `-EINVAL`），并容忍 `perf2-hal` 瞬时覆盖 `msm_performance/parameters/cpu_{min,max}_freq` 与 `scaling_min_freq`。
- **卸载完整性与重装防锁死**：卸载前复用热表 `manifest.v2` 归属与完整性校验，冲突或损坏时保留原文件与备份；系统就绪路径与延迟路径均在 `settings` 回读确认后删除快照，失败或超时清理 `uninstall_pending` 并写入 `uninstall_incomplete`，避免永久阻断后续重装。
- **降档状态机与冷却偏好**：修复 `go-src/profile.go` 退回系统温控时漏删 `.level` 导致 `guard.sh` 误触发 `trip unconfirmed` 的缺陷；修复重复选择狂暴档重置手动关闭 `nolimit` 偏好的问题；狂暴档加入与其余高控档一致的冷却预检。
- **守护退出、传感器与 GPU 复写**：`guard.sh` 新增内核模式高温 `kernel_hold`（不向上放开上限）、`sys.shutdown.requested` 关机检测优雅退出、写锁内瞬时传感器复检、GPU `min_pwrlevel`/`max_pwrlevel` 合法序复写，以及 `od_sync` 非全锁态触控提频容忍与 60 秒告警节流。
- **App 还原链路、冷启动与测试隔离**：修复 `pm-fast daemon` 拦截 `restore` 后未停守护、未置 `.pianomax_off` 且返回 `"restore done"` 报错的问题（现返回 `ok:off`）；修复 `MainActivity.onPageFinished` 覆盖错误页导致卡死在 `ERR_CONNECTION_REFUSED` 的问题；加固端口校验、僵尸进程回收、`daemon.lock`、`default_pwrlevel` / `devfreq/min_freq` 范围、dash 诊断导出兼容与短暂锁竞争重试；`go-src/sysfs.go` 将 `TBack` 改为变量并在 `pm_fast_test.go` 隔离目录，避免实机跑单测误删温控备份。

### 测试

- `go-src/go.mod` 兼容范围放宽至 `go 1.22`；Go 单元测试（15 项）与 `go vet`（`linux/arm64`）通过。
- `tests/runtime.py` 扩展至 **66 项**隔离后端集成测试（覆盖狂暴默认全锁、动态切换与异常回退、触控提频容忍、WALT 迁移还原顺序、卸载完整性、延迟收尾超时、升级保护与总线上下限）；移除旧桌面 Chromium 测试 `tests/web.cjs` 与 `tests/gestures.cjs`。
- `node tools/ci-check.mjs`（21 个脚本 `sh -n`、全仓 LF、5 套语言包 × 428 键、ARM64 ELF、`manager.apk` `aapt2` 版本核验、ZIP 40 条目 CRC 与 `unzip -t`）及 `node tools/build-apk.mjs --verify-only` 通过。
- `.github/workflows/ci.yml` 与 `.github/workflows/release.yml` 中 `actions/setup-go` 升级至 `@v7`（Node 24）并关闭无 `go.sum` 的 `cache`。

## v1.0.0-beta.14 - 2026-12-22

版本码 `16`（高于 `beta.13` 的 `14`）。本版融合完整极限性能引擎与 Beta 14 全部体验及稳定性修复：保留**省电 / 均衡原厂内核温控**与**性能 / 极限 / 狂暴 28 场景热表接管 + 无降档硬锁（`nolimit=1`）+ 四档 25 °C 温度伪装**，同时新增日夜切换波纹动画、DDR 独立温度监测与 90 °C 保险丝、一键邮件反馈，并将语言精简至 5 套。**覆盖升级保留有效档位与显式配置，首启还原后保持关闭。** 成品包**待刷入实机验证（2026-12-22）**。详见[升级说明与动画演示](https://github.com/ylx9000/PianoMax/releases/tag/v1.0.0-beta.14)。

### 新增

- **日夜切换波纹动画（`webroot/index.html`）**　点击右上角主题按钮按点击坐标向外扩散切换主题，入夜为蓝色波纹、转亮为金色波纹；中途点按（进度 < 65%）时从当前半径反向收拢，视觉基本铺满后（进度 ≥ 65%）再次点按则直接结算当前帧并从按钮重新向外推进新一轮波纹；开启「减弱动态效果」时直接切换。
- **一键邮件反馈（`lib/mail.sh`、`webroot/control.sh`、`webroot/index.html`）**　系统页新增「反馈问题」卡片，优先通过 `content://` URI 将完整诊断 TXT 附加至邮件草稿，无法附带附件时自动退回正文内联最近日志（限长 6 KiB 内）；同步提供导出 TXT、打开下载目录及复制邮箱 / 仓库链接。
- **DDR 独立温度监测与保护（`lib/safety.sh`、`status.sh`、`guard.sh`、`webroot/index.html`）**　新增 `ddr`/`ddr-*` 温区采集（`t_ddr` / `trip_ddr=90`）；常规模式（`nolimit=0`）下 DDR 达到 90 °C 触发保护释放底频，冷却回落且稳定后自动恢复；缺失 DDR 读数时拒绝带病锁频。

### 变更

- **双轨温控架构与完全极限释放（`presets.txt`、`lib/apply.sh`、`lib/thermal.sh`、`guard.sh`、`webroot/index.html`）**　省电与均衡档保持 `zones=kernel` 原厂温控，GPU 进入热限制时延后应用（`gpu_deferred`）并在解除后自动补写；性能、极限、狂暴三档保留 28 场景热表（`manifest.v2` + `chattr +i`）、`metis`/`migt`/`glk`/`mi_game` 静默、`perfmgr_enable=0`、`core_ctl` 解除、`sconfig=-1`、`dynamic_tj=1105105`、双通道主动顶频（`pm_od_sync`）、GPU 热锁存秒清（`pm_gpu_clear_latch`）与冷启动 GPU 阶梯预热；狂暴档默认启用无降档（`nolimit=1`）并保留手动开关与一键解除冷却锁；温控页保留默认关闭的四档 25 °C 温度伪装（关闭 / 仅框架锁 / 普通 / 极致）及芯片 `85–120 °C`、机身 `45–90 °C` 绊线调节。
- **语言精简与旧配置迁移（`webroot/locales/`、`webroot/index.html`）**　保留简体中文、繁體中文、English、文言文与 Pirate Speak 共 5 套语言（364 键，移除其余 140 套）；旧版 `zh_hk` / `zh_mo` 自动迁移至 `zh_tw`，`zh_sg` 迁移至 `zh_cn`，`en_*` 迁移至 `en_us`，其余已移除语言回退为「跟随系统」。
- **PrismGlass 拖拽交互优化（`webroot/index.html`）**　收紧竖向滚动与横向滑动的判别门限，降低滑动页面时误触发底栏和开关的概率；将部分高频 DOM / 样式操作拆分减少主线程阻塞。

### 修复

- **WALT 调度器与引用计数修复（`lib/apply.sh`、`restore.sh`、`webroot/control.sh`）**　`/proc/sys/walt/sched_boost` 改为单次引用计数投票（开启写 `1` 并记录标志、关闭写 `-1` 退票，不再写入普通快照），彻底消除还原时向该节点写 `0` 触发 `-EINVAL` 导致的 `restore_failed` 与重复应用计数泄漏；新增 `pm_walt_migrate_pair` 与还原排序，下调时先降 `downmigrate` 再降 `upmigrate`、上调或还原时先升 `upmigrate` 再升 `downmigrate`，避免违反内核 `down <= up` 约束；性能档（`performance`）默认调速器改用 `walt`（极限 / 狂暴档保持 `performance`），使 `policy*/walt/*` 调优参数真正生效并支持轻载动态降频，手动切回 `walt` 时同步补写策略参数；非通用 WALT sysctl 节点改用可选写入且取消 `input_boost` 目录硬依赖，消除跨版本误报 `wr_fail`。
- **内核温控档位 GPU 热限制与原值快照（`lib/apply.sh`、`lib/common.sh`、`guard.sh`、`restore.sh`、`webroot/control.sh`）**　`zones=kernel` 下统一通过 `pm_gpu_allowed` 校验 `thermal_pwrlevel`（缺失或异常视为受限），禁止热限制期间盲写或倒挂 `max_pwrlevel`/`min_pwrlevel`；手动调整 `gpu_minp` 前先以 `pm_remember` 记录原始值，还原时按安全顺序恢复并清理 `gpu_deferred` 标记；强制恢复前先写回原始权限。
- **LLCC 总线 `max_freq` 双向钳制（`lib/apply.sh`）**　写入 `bwmon-llcc-*` / `bwmon-ddr-*` 节点前仅在当前 `max_freq` 低于目标底频时抬高上限，不再误将高于目标的 `max_freq` 压低，并将 `min_freq` 钳制在有效 `max_freq` 以内，消除 `wr_fail`。
- **诊断导出脱敏与系统应用白名单（`lib/export.sh`）**　导出 TXT 与邮件内联日志统一脱敏 IPv4、IPv6 与 MAC 地址，并保护版本字串不被误替换；`logcat` 包名脱敏白名单新增 `joyose` 与 `powerkeeper`，便于排查云控与省电干预。
- **日志查看器与原子截断（`webroot/index.html`、`lib/common.sh`）**　修复空字节（`\0`）导致日志统计或搜索异常的问题，新增 `I` / 其他级别计数与本地二次筛选并修正空结果提示；`pm_log_trim` 改为锁内原子替换，避免并发写入丢失尾部日志。
- **启动保护与 `off` 锁序（`post-fs-data.sh`、`tune.sh`、`customize.sh`）**　异常中断启动时通过 `.boot_probe` / `.applying` 转入安全关闭与待还原态（而非直接写入 `disable` 锁死模块）；`tune.sh off` 先获取写锁再切换 `.pianomax_off` 标记；覆盖升级遇到 `.restore_pending` 或 `.applying` 时主动中止，保留原始备份现场。

### 测试

- 新增并合并 49 项后端运行时集成测试（`tests/runtime.py`，覆盖 28 场景热表、`nolimit=1`、四档 25 °C 伪装、分级降档、DDR 90 °C 保护、内核模式 GPU 延迟恢复与原值快照、LLCC 安全钳制、邮件内联脱敏及安全升级），全部通过；
- `node tools/check-locales.mjs`（5 套词典 × 364 键）、`tests/web.cjs`、`tests/gestures.cjs` 及 `tools/ci-check.mjs` 全部通过。

## v1.0.0-beta.13 - 2026-12-21

版本码 `14`（高于 `beta.12` 的 `13`）。本版更新 PrismGlass 液态玻璃与多语言 WebUI，修复滑动误触、升级偏好丢失与 GPU 底频核对误报。成品包**待刷入实机验证（2026-12-21）**。详见[升级说明与本版变化](https://github.com/ylx9000/PianoMax/releases/tag/v1.0.0-beta.13)。

### 新增

- **`webroot/index.html` 与 `webroot/locales/`**　底栏和开关改用 RGB 三通道折射。新增 145 个语言与地区选项，支持搜索、分类、跟随系统、从右向左排版及加载失败回退。
- **`tools/check-locales.mjs` 与 `tests/gestures.cjs`**　检查词条、占位符与相反状态，逐个加载语言包并核对五个页签。CI 与发布工作流均加入 WebUI 和触控回归。

### 调整

- **`customize.sh`、`post-fs-data.sh` 与 `lib/common.sh`**　新装默认均衡，温控交还内核。升级保留已选档位，狂暴档额外保留明确关闭无降档的选择及温控归属。主动选择狂暴仍默认开启 `nolimit=1`，持续锁满并回顶，无倒计时。五档预设值、守护逻辑与四份热表不变。

### 修复

- **`webroot/index.html` 与 `status.sh`**　修复斜滑滚动触发开关、禁用控件翻译未更新、GPU 最低档位目标与实测取同一读数的问题。根据快照判断温区归属。
- **`lib/thermal.sh`、`lib/apply.sh` 与 `restore.sh`**　热表解锁前先检查场景归属，补齐权限与 Joyose 还原检查。修正 ZRAM 整理失败时开关未恢复的问题。
- **`piano_diag.sh` 与 `lib/export.sh`**　修正缺少 `decrypt.txt` 时的体检提示，扩大日志脱敏范围。分享诊断包前仍需自行复核。

## v1.0.0-beta.12 - 2026-12-20

版本码 `13`（高于 `beta.11` 的 `12` 与 `beta.10` 的 `11`）。依据 Android 17（`OS4.0.6.0.XPYCNXM` / `6.6.118`）实机反馈日志修复 70+ °C 幽灵芯片温度、省电/均衡档 `pin_cpu failed` 22 秒死循环、开机 `pm_restore_cap` 误报、`mksh` 输入重定向 stderr 泄漏及体检误报，并整合高通 `DDRQOS` / `boost_freq` 总线补全、跨 OTA 自动保护与预解锁、28 场景 `manifest.v2` 备份与归属保护、10 节只读体检、脱敏远程诊断包与安全整理。成品包**待刷入实机验证（2026-12-20）**。

### 新增

- **`presets.txt` & `lib/safety.sh` & `guard.sh` & `status.sh` & `webroot/index.html`** 对齐全核组真实测温（`PM_PRIMARY_CPU` 分簇抽样小核/大核/`cpuss-*`，`pm_zone_is_gpu` 补齐 `fgpuss-*`，`t_cpu`/`t_gpu` 取全核组峰值，接入 `board_sensor_temp` 兜底与展示）；放宽默认温度策略：绊线调至 `98/58`、`105/62`、`112/74`、`116/82`、`120/90 °C`，降档幅度 `92%/84%`，直跳裕量 `+10 °C`，二级观察 `20` 秒，回升条件 `3/2 °C`（还原后 `6/3 °C`）连续 `15` 秒；WebUI 温度磁贴警示阈值调至 `95/105 °C`。
- **`lib/apply.sh` & `webroot/control.sh`** `pin_bus` 补写 `DDR` / `LLCC` / `L3` 顶层 `boost_freq` 并新增 `DDRQOS` 域（`*/min_freq` 与 `boost_freq`）；WebUI 的 DDR / LLCC 滑块同步传播至同域全部 `memlat` / `bwmon` voter 与 `boost_freq` 并更新 `.bus`。
- **`post-fs-data.sh` & `service.sh` & `customize.sh`** 新增跨 OTA 系统更新保护：检测到 `ro.build.version.incremental` 变化时立即执行 `chattr -i` 预解锁并记录 `.ota_detected`，开机完成后自动还原原厂热表、切回 `kernel` 策略并清除 `nolimit`；安装期自动初始化 `.last_rom` 并清理残留 `.ota_detected`，同时输出活跃冲突模块警告。
- **`lib/thermal.sh`** 新增 `pm_thermal_dir_check()`：自动修复被破坏为普通文件的 `/data/vendor/thermal` 或 `config` 目录，校验 `vendor.sys.thermal.data.path`，并在部署成功后执行目录级 `restorecon`。
- **`lib/common.sh` & `piano_diag.sh` & `status.sh` & `webroot/control.sh` & `webroot/index.html`** 新增共享只读函数 `pm_scan_conflicts()` 与 `pm_ufs_health()`；`piano_diag.sh` 扩展为 10 节只读体检（新增第 9 节冲突模块扫描与第 10 节 UFS 寿命/ZRAM 实况）；`status.sh full` 输出 `zram_*`、`ufs_*`、`conflict_*`；新增 `control.sh compact` 与内存页「温和整理页面缓存与 ZRAM」按钮（限 512 MB 分批 ZRAM 回写 + `drop_caches=1` + `compact_memory=1`）。
- **`webroot/index.html` & `webroot/control.sh` & `lib/export.sh` & `guard.sh` & `lib/apply.sh` & `lib/common.sh`** 系统页新增模块日志在线查看、10 节体检视图、清空日志与 10 节脱敏远程诊断包 TXT 导出（含全量温区/冷却设备表、`thermal_message`/`bus_dcvs`/`kgsl`/`qcom_lpm`/`msm_performance`/厂商 `.ko` 探测、`decrypt.txt` 摘要、精筛 `dmesg`/`logcat`、Top-15 错误聚合，零个人隐私字段）；`guard.sh` 新增 `cpu_repin` 审计日志与带 `max`/`gpu`/`tp` 的 30 秒心跳；`apply_bus` 补全 L3/DDRQOS 读回，`apply_done` 增加 `skipped` 计数。

### 修复

- **`lib/safety.sh` & `status.sh` & `guard.sh`** 将 `PM_SILICON_ZONES` 严格收窄至真实命名的 CPU/GPU 计算温区（排除 PMIC 节点与旧硬编码编号段 `1..14`、`23..30` 污染），修复实机 `t_hot` 恒报 70+ °C 的幽灵高温；新增 `t_hot_zone` / `tz=` 溯源。
- **`lib/apply.sh` & `lib/safety.sh` & `guard.sh`** `pin_cpu` 与 `guard.sh` 在写 `scaling_max_freq` 前先压低高于目标上限的 `scaling_min_freq`，并在全模式下对 Perf HAL 瞬时抬频做单次延时复写且不误中止触发 `tripped apply_failed` 死循环；`pm_restore_cap` 允许回读升至 `cpuinfo_max_freq`，修复开机限频解除后的误报 `restore_failed`。
- **`lib/common.sh` & `lib/safety.sh` & `status.sh` & `piano_diag.sh` & `lib/export.sh` & `webroot/control.sh`** 全面修正 Android `mksh` 输入重定向顺序（`2>/dev/null < "$file"`），消除 `.nolimit` 缺失时的 stderr 泄漏；`piano_diag.sh` 正确识别省电/均衡档小核设定上限，并仅对本模块禁用的温区告警覆盖率。
- **`lib/thermal.sh` & `restore.sh` & `tune.sh` & `guard.sh` & `lib/apply.sh`** 热表改用确定性 28 场景 `manifest.v2` 备份清单、`pm_scene_check` 第三方归属检查与 `pm_match_all` 部署校验（兼容旧版完整 `checksum` 备份还原，移除 `pm_thermal_dir_check` 危险文件删除），保留 `via=pid` 与 HyperOS 还原兼容逻辑；`tune.sh` 增加 `.applying` 标记并在未完成恢复时安全退回 `ok:off`；`guard.sh` 新增零 fork 多域狂暴同步 `pm_od_sync`（自动将手动调低的上限同步钳制到底频）、拆分 `retry_restore` 与 `sync_od`；`lib/safety.sh` 新增 `pm_owner_live` 僵尸锁回收（`.lock_gc`）、统一 `pm_sample`（保留真实 `25 °C` 与 `skin_source=board`）、`apply_failed` 脱离冷却自动重试，`pm_restore_cap` 要求写入成功且容忍 HAL 硬件范围钳制。
- **`lib/apply.sh` & `restore.sh` & `customize.sh` & `post-fs-data.sh` & `service.sh`** 省电档保留开机 `scaling_min_freq` 快照至退出，`restore.sh` 在 `orig_min > live_max` 时先抬上限再还原底频；`migt_ceiling_freq` 修正为 8 核格式 `"0:0 ... 7:0"`，新增 `pm_core_ctl_unlock()` 确保先开 `core_ctl` 拉满核上线再关闭；补充 `msm_performance` / `thermal_message` / `walt/smart_freq` / GPU `mod_percent` 可逆调优与 `tune_joyose -e` 检查；`customize.sh` 仅在 `.restore_pending` / `.applying` 存在时阻止升级并保留 `.profile`；OTA 恢复改走 `tune.sh off` 并置为关闭态。
- **`status.sh` & `piano_diag.sh` & `lib/export.sh` & `webroot/control.sh` & `webroot/index.html`** 修复冲突扫描空格拆词与管道丢计数；`export.sh` 在 10 节诊断包的 `logcat` 片段中对包名做 `<pkg>` 脱敏并新增 `summary` 摘要模式；`control.sh` 的 `compact` 收归 `piano` 门控、支持关闭态执行并恢复 ZRAM 回写额度，`cpu_max0`/`cpu_max6` 联动压低底频，`nolimit` 仅限狂暴档；WebUI 新增动态 10 项狂暴策略核对、`warn:partial:` 兼容、窄屏换行防溢出、`visualViewport` 软键盘避让与页签滚动位置记忆。

## v1.0.0-beta.11 - 2026-12-20

版本码 12。第五档持续检查两簇 CPU、GPU 和总线策略，第四档保留逐级调节。新装默认均衡。增加原件清单、恢复状态、档位切换保护、私有诊断导出和 10 项策略回读。仅离线验证。详见 [本版说明](release/RELEASE-NOTES-beta.11.md)。

## v1.0.0-beta.10 - 2026-12-20

第 10 个测试版（`versionCode 11`，沿用早期 `beta.2` 跳过 `2` 后的递增版本码）。扩展为五档调度（省电 / 均衡 / 性能 / 极限 / 狂暴），新装默认狂暴档与无降档模式（`nolimit=1`），提供独立狂暴无降档热表与一键切换、28 场景热表接管、双通道主动顶频、GPU 锁存清除与总线 / WALT 调优，并升级原生液态玻璃 WebUI。同时依据 Xiaomi Pad 8 Pro（`piano` / `OS3.0.308.0.WPYCNXM` / 内核 `6.6.118`）实机完整日志，以及 `OS3.0.3.0`–`OS3.0.309.0`（HyperOS 3 / Android 16）与 `OS4.0.4.0`–`OS4.0.6.0`（HyperOS 4 / Android 17）共 7 个国行官方镜像剖析，修复实机 `restore_failed` 死循环、`sensors` 误触发与 `apply_done` 硬失败项，并重写加强中英文免责声明。

### 修复

- **`lib/safety.sh` & `status.sh`** 基于 `vendor_boot.img` / `dtbo.img` 真实节点重构温区识别：新增 `pm_zone_is_cpu`（匹配 `cpu-[0-9]*`、`cpuss-*`）、`pm_zone_is_gpu`（匹配 `gpuss-*`）与 `pm_zone_is_skin`（匹配 `quiet_therm`、`wifi_therm`、`display_therm`、`backlight_therm`、`charger1_therm`、`conn_therm*`、`xo-therm` 等），动态选取主 CPU/GPU 传感器并避开原 `zone 57..68` 的 PMIC/BCL 非皮肤读数，避免 `valid=0` 与 `reason=sensors` 连续跳闸；消除 `status.sh` 中 `p_gpu_minp` 重复输出并统一为优先读取实时节点。
- **`lib/common.sh` & `restore.sh` & `lib/safety.sh`** 修复 `pm_wr_opt` / `pm_pin_opt` 先快照后写入导致拒写节点残留脏快照的缺陷（写入失败即清理新建快照并还原权限）；`restore.sh` 调整为先 `pm_clear_spoof` 再 `pm_thermal_revert` 恢复原厂热表，第一遍先还原 `scaling_min_freq` 等普通节点、第二遍再还原 `scaling_max_freq`；节点当前值已等于原值时直接视作成功；`pm_restore_cap` 在回读处于 `[1, 原值]` 区间内即视为还原完成，消除 `restore_failed` 死循环。
- **`lib/apply.sh` & `webroot/control.sh` & `guard.sh` & `profile.sh`** 移除 SM8750P 6.6.118 恒拒写的 6 个旧 GPU 节点（`force_clk_on`、`force_bus_on`、`force_rail_on`、`force_no_nap`、`popp`、`devfreq/governor`）；`tune_sched` 将 GKI2 无 debugfs 节点 `base_slice_ns` / `migration_cost_ns` 降为可选 `pm_wr_opt`；`sched_upmigrate` / `sched_downmigrate` 自适应单值（SM8750P 6+2 双簇）/双值格式；`speed_mode_enable` 写入拆分并降为非致命，刷新率写入失败补充显式日志；`pin_cpu` 在 `perf2-hal-1-0` 应用启动瞬时钳制（约 600 ms）后自动延时复写一次且不计入硬失败；`stage_to` 降档先下调高于目标上限的 `scaling_min_freq` 避免 `max < min`，回升至 0 级时再恢复底频；`kernel` 模式 `backoff` 阶段同步压回大核上限；`bus_dcvs` `hw_max_freq` 锁定收窄至极限 / 狂暴 / 无降档，防止覆盖性能档 `LLCC` 目标上限；`profile.sh` 从狂暴切至其他档位或从极限降档至性能时先执行 `restore.sh` 清理遗留锁定。
- **`thermal/overdrive/thermal-normal.conf` & `thermal/overdrive/README.txt` & `lib/thermal.sh` & `customize.sh`** 从原厂 `odm/etc/thermal-nolimits.conf` 引入 `[MONITOR-DYNAMIC-TTJ]`（`target 1105105`），并在 `pin_cpu` 同步写入 `/sys/class/thermal/thermal_message/dynamic_tj`；补齐 `overdrive/README.txt` 中的 `[MONITOR-DYNAMIC-TTJ]` 说明；场景热表 `T_SCENES` 扩展至 28 项以覆盖 HyperOS 3/4 全部 23 张国行场景表及常见映射表（不触碰非 `thermalopenssl.h` 加密的 `thermal-boost.conf`）；升级安装时自动清理旧版遗留 `.restore_pending` / `.tripped` 锁。

### 变更

- **`presets.txt` & `lib/common.sh` & `lib/safety.sh` & `profile.sh`** 新增第 5 档 `狂暴 (overdrive)`（`3532800 / 4320000` 全核锁满、GPU `0/0` 锁死 `1100 MHz`、绊线 `120/90 °C`，默认启用 `nolimit=1`、`cpuidle=1`、`joyose=1`）；`极限 (extreme)` 保留保险丝（底频 `2400000 / 2841600`、GPU `0/3`、绊线 `112/78 °C`）；`性能` 档提升至 `3321600 / 3993600`（GPU `2/6`、绊线 `108/68 °C`）；`pm_write_cap` 直接写入目标上限并支持完整还原首次快照；取消单一固件增量号限制。
- **`thermal/overdrive/thermal-normal.conf` & `thermal/extreme/thermal-normal.conf` & `thermal/performance/thermal-normal.conf`** 新增独立狂暴热表（全温阶锁定满频、关闭热拔核与 Boost 限制、GPU `target=0`、充电阶梯 `42–52 °C`），并拉开性能与极限热表梯度。
- **`lib/thermal.sh`** 扩展至 28 张日常与游戏场景热表同步部署，单文件施加 `chattr +i` 防云控锁，还原时完整解锁并恢复原表或清理新增文件。
- **`post-fs-data.sh` & `lib/apply.sh` & `guard.sh`** 恢复冷启 GPU `1100 MHz` 阶梯解锁与守护进程 `cooling_device(type=gpu)` 锁存清除；模块接管时启用 `cpu_limits` + `scaling_max_freq` 双通道主动顶频、`scaling_min_freq` 锁底频、`sconfig=-1` 锁、GPU 锁存清除、DDR/LLCC/L3 总线拉满、激进 WALT / `uclamp` / `cpuset` / `cpuidle` 禁深睡、144 Hz 强制底刷与 `com.xiaomi.joyose` 抑制；常规降档冷却缩短至 20 秒并支持 `clear_trip` 一键解除。
- **`post-fs-data.sh` & `service.sh` & `lib/common.sh` & `lib/apply.sh` & `restore.sh`** 新增 `.boot_probe` 40 秒开机防环启保护；新增 `pm_pin_opt` 记录原值与原权限后只读锁定，还原时完整解锁恢复；补齐 `metis` / `migt` / `glk` 厂商介入抑制（HyperOS 4 缺失 `migt.ko` 时安全跳过）、`miuibooster` 与 `vendor_tcpdump` 停用、8 核在线保障、`bus_dcvs` 全域 `hw_max_freq` 动态拉满与 `devfreq` 带宽扫描、`sched_busy_hysteresis_enable_cpus=255`、`sched_force_lb_enable=0` 与 LPM 预测抑制。
- **`status.sh` & `webroot/control.sh` & `webroot/index.html`** 性能页新增通栏红色「狂暴」第 5 档按钮，新增 `nolimit`、`joyose`、`cpuidle`、`upmigrate`、`cpu_min0`、`cpu_min6`、`gpu_minp` 与 `clear_trip` 控制项及运行状态展示；WebUI 升级为单通道 SVG 位移折射底栏（静息柔光胶囊与浮起水滴双层 GPU 交叉渐变、零回流零滤镜重建、高亮色随水滴流淌）、双对角菲涅尔细高光边、全站光学折射液态开关（含点击闪现与拖拽跟手拉伸）、系统页新增「液态玻璃」独立开关（支持 `localStorage` 持久化与轻量磨砂降级）、滚动边缘微光联动、方向感知页签切换动效与 240 Hz 子步进弹性弹簧物理；修正 28 场景说明文案，并对内核缺失的 `base_slice_ns` / `migration_cost_ns` 自动置灰禁用。
- **`README.md` & `README.en.md` & `DISCLAIMER.md` & `DISCLAIMER.en.md` & `.github/workflows/release.yml`** 全量对齐中英文技术文档与五档真实行为，重写并加强免责声明与风险告知，调整 `release.yml` 区分 `push`（覆写同 tag 资产与校验）与 `workflow_dispatch`（仅更新正文）。

## v1.0.0-beta.9 - 2026-12-19

版本码 10。适用于小米平板 8 Pro（piano）与 KernelSU，仅经模拟测试。请先读[升级说明](release/RELEASE-NOTES-beta.9.md#升级说明)。

### 修复

- 守护在收到移除标记后尝试还原。失效写锁不再一直阻止看门狗尝试重启守护。
- 切换或重复应用热表前验证备份和当前文件，保留外部改写。返回内核档时清理前一档的高性能附加设置。
- CPU 申请和还原考虑已观察到的更低上限。主温区按类型和编号复核，机身温区排除已知错误类型，过滤不合理读数。
- 损坏的保护配置可在主动关闭并成功还原后重建为均衡配置。保留保护标志，继续要求连续有效冷却。
- 修正 WebUI 的还原命令、部分生效提示、主题跟随、频点对齐和偏离显示。模块卡片复用状态采集。

### 变更

- 减少快照重复查询，缓存未设置的刷新率。完整读取与切回前台时重新查询。
- 增加固件内部号回退说明及温度有效性提示。沿用 beta.8 的四档参数、热表、ROM 校验和新装默认值。
- 增加模拟运行测试与 WebUI 回归场景。尚未在真实平板上验证。

## v1.0.0-beta.8 - 2026-12-18

递增 `versionCode` 至 9，新装默认档位由极限改为均衡。由旧版升级请先关闭总开关并核对还原结果，详见[升级说明](release/RELEASE-NOTES-beta.8.md#升级说明)。

### 新增

- **`lib/safety.sh`** 集中处理写锁、档位参数校验、温区分类、降档与回升判定，`guard.sh` / `tune.sh` / `profile.sh` 与 `webroot/control.sh` 共用
- **`tests/runtime.py` & `tests/web.cjs`** 增加模拟设备与 WebUI 回归测试，前者随 CI 与发布流程运行，后者在本地通过 Playwright 调用 Chromium

### 修复

- **`guard.sh`** 降档时先写 `.stage` / `.level` 再改两簇上限，重启后读回降档级数。修复无效采样、间隔过长及再次越线仍累计冷却时长的问题
- **`profile.sh` & `tune.sh` & `webroot/control.sh`** 切档、开关、手动写入与守护共用 `.writer`，保护期间拒绝切档与手调，关闭再开启保留 `.tripped`
- **`lib/thermal.sh`** 换表前备份并校验原位置的 `thermal-normal.conf`，原文件缺失时单独标记。还原不再清理同目录下的其他场景表，重载未确认时保留备份
- **`restore.sh`** 按首次写入前记录的值逐项还原。`settings` 中原先不存在的键改用 `settings delete`，还原失败保留 `.restore_pending` 与对应原值
- **`boot-completed.sh` & `service.sh`** 看门狗同时核对守护进程与 `.heartbeat`，避免进程还在、主循环已停时误判为正常
- **`webroot/index.html`** 修复输入框失焦重复下发、绊线小数被写成上限、GPU 频率单位换算、空载误报热限及过温还原期间总开关显示错误

### 变更

- **`presets.txt` & `lib/apply.sh`** 均衡档的 `zones` 由 `module` 改为 `kernel`，性能 / 极限档仅在 `OS3.0.309.0.WPYCNXM` 上默认换表。取消一次性写入 `drop_caches` / `compact_memory`
- **`post-fs-data.sh` & `guard.sh`** 移除开机 GPU 写入与运行时解除 GPU 锁存的操作，CPU 上限低于目标时不再每秒回顶
- **`lib/safety.sh` & `lib/apply.sh`** 按温区 `type` 筛选可接管的计算温区，内核层温度伪装保留 CPU / GPU 实温输入。降档上限按基准值的 88% / 78% 向下取频点
- **`build.mjs` & `tools/ci-check.mjs`** 按 `tools/package-files.json` 收录 28 个文件（含 `LICENSE`），逐项核对路径、权限与文件内容

## v1.0.0-beta.7 - 2026-12-16

### 新增

- **GitHub Actions 流水线**：新增 `.github/workflows/ci.yml`（push / PR 自动跑 `sh -n`、LF 检查、打包校验与 `unzip -t`）与 `.github/workflows/release.yml`（推送 `v*` tag 自动校验版本号、构建并发布 Release）
- **发布校验工具链**：新增 `tools/ci-check.mjs`、`tools/release-gate.mjs`、`tools/make-release-body.mjs` 与 `.gitattributes`（全仓统一 LF，二进制文件保持原样）
- **`customize.sh`**：补充安装期 `ro.product.device` 机型校验，非 `piano` 设备直接中止安装

### 修复

- **`profile.sh`**：静默 `tune.sh apply` 与热表操作输出，确保 `ok:` 始终位于首行；总开关关闭时仅写入参数而不换表，并在末尾写入 `.profile` 防止并发读取到旧状态
- **`lib/thermal.sh`**：修复 `pm_thermal_revert` 从 `/odm/etc` 恢复原厂表后因 `.thermal_orig` 为空而被清理循环误删的问题；缺失 `.thermal_captured` 时仍扫描并清除跨版本残留模块表；支持传入轮询超时秒数
- **`guard.sh`**：仅当处于第 0 档且 `.target` 与热表对应预设一致时让渡控频，避免降档期间或手动滑块调整被 `mi_thermald` 覆写；恢复阶段同步写回 `cpu_limits`；传感器恢复时重置 `DEAD=0`；启动即预热 `.override` 缓存并修正锁校验匹配路径与日志取值时序；通过 `.tripped` 标记支持外部 `tune.sh apply` 唤醒重武装
- **`piano_diag.sh`**：改用动态 `$PM_DIR` 解析、修正 `MYSELF=$$` 与空值比较、移除对只写通道 `cpu_limits` 的无效读取改为比对 `.stage`/`.target`、改用动态保护温区判定并识别省电档的伪装降级
- **`webroot/control.sh` & `webroot/index.html`**：切换 `zones` 时同步还原或换入热表，应用失败时回滚状态文件；温度卡片补齐 CPU 结温与 GPU 温度，修正 `updateValCard` 行恢复、全量刷新回调与日志状态过滤事件名
- **`lib/export.sh` & `uninstall.sh`**：修复预先导出 `PM_DIR` 时跳过加载 `common.sh` 的问题并补充导出 `spoof`/`gov`；`uninstall.sh` 统一由 `restore.sh` 单次还原热表并清理新增运行时缓存文件
- **`build.mjs`**：改用 `fileURLToPath(import.meta.url)` 解析仓库根目录，修复路径包含空格或非 ASCII 字符时解析失败的问题

### 变更

- **`lib/common.sh` & `lib/apply.sh`**：动态生成 `.tz_compute` / `.tz_silicon` 缓存，使 `disable_compute_zones` 跳过硬件保护与 PMIC 温区；为 `guard.sh` 1 Hz 主循环提供零子进程变量读取辅助函数；`tune_mem` 一次性清理标记迁至 `/dev/.pianomax_mem_boot`
- **`service.sh` & `tune.sh` & `action.sh`**：通过 `PM_GUARD_APPLIED=1` 避免启动与开启时重复执行 `pm_apply_all`，APatch 环境同样由 `boot-completed.sh` 接管看门狗循环

## v1.0.0-beta.6 - 2026-11-20

本版无调参策略变化，主要修复还原路径、配置导出与守护进程遗留问题。

### 修复

- **`restore.sh`**：移除残余的桌面与 SystemUI `oom_score_adj` 写入，交由系统 AMS 自行维护
- **`lib/export.sh`**：修复命中独立 `unzip` 二进制时执行 `unzip unzip -t` 导致导出 zip 被误删的问题；`pm_crc32_available()` 改用 `$PM_DIR/module.prop` 并移除重复探测
- **`guard.sh`**：移除 `PM_LAUNCHER_PIN` 置空后仍每 5 秒遍历 `/proc` 的无效扫描循环

### 变更

- **`thermal/extreme/README.txt`**：补齐 `[MONITOR-GPU]` 相比原厂表的阈值改动说明
- **文档与注释整理**：统一文档内温区差值计数（48 - 28 = 20）、更新升级指引与链接指向，同步中英文 README 与目录树说明

## v1.0.0-beta.5 - 2026-10-25

递增 `versionCode` 至 6，修复热表状态残留、哈希校验失效与 WebUI 单位换算问题。

### 修复

- **热表状态残留**：换表拷贝失败时立即清除 `.thermal_mode` 与 `.thermal_ts`，回落到守护进程主动顶频；`pm_thermal_revert` 同步清理孤儿 `.thermal_ts`
- **卸载与还原无条件解锁**：`restore.sh` 与 `uninstall.sh` 先执行 `chattr -R -i`，避免模块更新清目录后无法解除 `/data/vendor/thermal/config` 不可变位
- **假日志与死校验**：`pin_boost_daemons()` 改为先检查 `init.svc.<name>` 再停用并记日志；`pm_is_own_table()` 改为两侧算 MD5 比对（修复原先拿摘要字符串 `grep` 密文导致永远不匹配的问题）
- **重复看门狗**：KernelSU 环境下仅保留 `boot-completed.sh` 看门狗循环，其他管理器由 `service.sh` 兜底

### 变更

- **WebUI 单位与档位显示修复**：修正五处 kHz / MHz / GHz 换算错误；四档预设按钮改为同时显示小核与大核上限（如极限 `3.53/4.32G · 4761`）
- **热压频可见化**：频点阶梯缓存校验 `cpuinfo_max_freq` 防止热缩误缓存；滑块吸附改为精确匹配优先；降档时同步写入 `scaling_max_freq`；WebUI 与 `piano_diag.sh` 新增内核热限与降档溯源展示
- **日志系统 v2**：改为 `<时间> <级别> <组件> <事件码> <消息> [k=v ...]` 结构化格式；窗口扩大至 128 KB；心跳降为 D 级，写节点失败升为 E 级；WebUI 改为按级别和组件字段筛选
- **`piano_diag.sh`**：第 3 节区分「表在管」「表已装但守护顶频」「无表」三种状态，并新增 `chattr` / `lsattr` 不可变位自检

## v1.0.0-beta.4 - 2026-10-23

### 修复

- **桌面与 SystemUI 重启问题**：停止每 5 秒将桌面与 SystemUI 的 `oom_score_adj` 强制写为 `-1000`（该值在 AOSP 中对应 `NATIVE_ADJ`，会与 AMS 正常前后台权重计算反复冲突），改为交由系统默认调度
- **偶发锁频失效**：热表在 `mi_thermald` 确认重载成功后再落 `.thermal_mode` 标记；守护进程每 5 秒校验 `decrypt.txt` 非空且时间不早于安装时间戳；配置目录加不可变位防止云控覆盖
- **内存参数引发后台杀进程**：`min_free_kbytes` 从 40960 回调至 20480，`extfrag_threshold` 恢复 500，`compaction_proactiveness` 调至 8；`drop_caches` 与全量整理改为每次开机仅执行一次

### 新增

- 应用参数时按需停止 `perfd` 及其别名服务，减少外部调频干预
- 换表前扫描其他模块携带的温控配置文件并在日志提示潜在挂载覆盖冲突
- GPU 锁存持续无法释放时按节流节奏输出警告日志

## v1.0.0-beta.3 - 2026-10-23

### 新增

- 系统页新增「GPU 上限」行，将当前 `max_pwrlevel` 换算为对应频率显示

### 修复

- 统一温区计数说明与 GPU 档位滑块范围（0–12）

## v1.0.0-beta.2 - 2026-10-23

### 新增

- **四档温度伪装**：默认关闭，提供关闭、仅框架锁、普通（28 区）、极致（48 区）四档；硬件保护与机身温区保持真实
- **参数说明弹层**：各可调参数旁新增「?」说明入口，支持深色主题
- **日志查看器**：支持按级别过滤与实时尾随
- **轮询优化与回读确认**：状态刷新改走单进程快照，写入后立即回读反馈

### 修复

- 修复档位切换、参数写入与刷新率修改后界面显示未同步的问题
- 修复参数说明弹窗关闭后遮挡界面点击、预设按钮偶发无响应的问题
- 修复关闭温度伪装时误报失败、省电档下伪装显示与实际降级不一致的问题
- 修复守护进程在特定状态下卡死、热表替换失败误判为成功、缺少 `crc32` 时导出损坏 zip 的问题

### 变更

- `piano_diag.sh` 扩展自检覆盖项，新增保护温区零污染校验与热表一致性核对

## v1.0.0-beta - 2026-10-21

首个公开版本，适用于小米平板 8 Pro（`piano` / SM8750P）。

### 功能

- 四个性能档位：省电、均衡、性能、极限，包含 CPU、GPU、总线、内存参数与芯片/机身双温度绊线
- 常驻守护进程每秒巡检维持上限，越线按三级降档并在降温后自动逐级恢复
- 保留电池、充电、BCL 电流与 PMIC 结温等硬件保护温区
- 提供性能、温控、内存、调度、系统五页签 WebUI，支持深浅色主题
