# PianoMax v1.0.0-beta.12

小米平板 8 Pro（`piano` / SM8750P），Android 16–17 / HyperOS 3–4，KernelSU。本版版本号为 **`v1.0.0-beta.12` / `versionCode=13`**（严格高于线上 `beta.10` 的 `11` 与 `beta.11` 的 `12`，确保均可正常收到更新提示）。基于 `OS4.0.6.0.XPYCNXM`（Android 17 / `6.6.118`）实机反馈日志完成根因修复，并整合高通总线、OTA 跨版本保护、28 场景热表清单与归属校验、10 节体检、脱敏远程诊断包与安全整理；成品包**待刷入实机验证（2026-12-20）**。

## 升级说明

1. 若旧版处于开启状态，请先在 WebUI 关闭总开关并确认还原。若旧版存在未完成的 `.restore_pending` 或 `.applying` 状态，升级安装会中止直至还原完成；干净升级会保留已选档位名、清理陈旧 `.tripped` / `.stage` / `.level` / `.ota_detected` 锁，并将 `.last_rom` 初始化为当前系统增量号。
2. 在 KernelSU 选择 `PianoMax-v1.0.0-beta.12.zip` 安装后重启。
3. 重启后可在 WebUI 系统页查看「运行体检（10 节）」与「冲突模块 / UFS 寿命」读数，并核对档位与温控状态。

## 本版变化

### 稳定性与日志诊断

- **修复 70+ °C 幽灵芯片最高温**：`pm_build_zone_cache()` 将 `PM_SILICON_ZONES` 严格收窄为真实命名的 CPU/GPU 温区（排除 `pm8550*` / `pmih010x*` / `pm8010*` / `pmd802x*` / `pmr735d*` 与旧硬编码编号段 `1..14`、`23..30` 污染），并在 `status.sh` 与守护心跳中新增 `t_hot_zone` / `tz=` 溯源字段。
- **修复省电/均衡档 `pin_cpu failed` 22 秒死循环与开机 `restore_failed`**：`pin_cpu` 与 `guard.sh` 在写入 `scaling_max_freq` 前先下调高于目标上限的 `scaling_min_freq`，并在遇到 Perf HAL 瞬时抬频时全模式重试一次且不再误触发 `tripped apply_failed`；`pm_restore_cap` 放宽至策略硬件上限 `cpuinfo_max_freq`，消除开机限频解除后误报 `restore_failed`。
- **修复 `mksh` 输入重定向 stderr 泄漏与体检误报**：将 `< "$file" 2>/dev/null` 统一改为 `2>/dev/null < "$file"` 并前置存在性判断，消除 `.nolimit` 缺失报错；`piano_diag.sh` 正确识别省电/均衡档设定上限，并将原厂禁用温区与模块禁用温区分开统计。
- **热表重载与无 `decrypt.txt` 安全还原**：`lib/thermal.sh` 支持通过 `mi_thermald` PID 变化确认重载，还原时在守护进程保持运行且文件已恢复原状的情况下允许完成并清除 `.restore_pending`；各关键失败路径补齐显式错误日志。
- **关闭总开关等待写锁**：`tune.sh off` 先落盘关闭标记并等待进行中的写锁释放后再停守护与还原，避免并发切换误报 `err:busy`。
- **WebUI 日志、体检与 10 节脱敏诊断包导出**：系统页支持在线查看与按级别/关键字过滤模块日志、一键运行 10 节体检、一键导出不含序列号/账号/用户应用列表的 10 节远程排障 TXT 到下载目录（含全量温区与冷却设备、`thermal_message`、`bus_dcvs` / `kgsl` / `qcom_lpm` / `msm_performance` / 厂商模块探测、`decrypt.txt` 摘要、快照清单、精筛 `dmesg` / `logcat` 与 Top-15 错误聚合）；`guard.sh` 新增 `cpu_repin` 与带 `max`/`gpu`/`tp` 读数的 30 秒时序心跳，`apply_done` 增加 `skipped` 计数。

### 架构与功能增强

- **全核组测温对齐与宽容温控策略**：`PM_PRIMARY_CPU` 改为按小核 `cpu-0-*` / 大核 `cpu-1-*` / `cpuss-*` 均衡抽样（`pm_zone_is_gpu` 补齐 `fgpuss-*`），`status.sh` 的 `t_cpu`/`t_gpu` 汇报全核组真实最高温（对齐 Scene 与 `soc_max`）并新增小米 `board_sensor_temp`（「主板综合」）展示与机身温度兜底；五档默认绊线放宽为 `98/58`、`105/62`、`112/74`、`116/82`、`120/90 °C`，降档幅度放宽至 `92% / 84%`，直跳裕量放宽至 `+10 °C`，观察窗口 `20` 秒，回升迟滞放宽为 `3/2 °C`（整机还原 `6/3 °C`）连续 `15` 秒。
- **高通 `bus_dcvs` 覆盖补全**：`pin_bus` 在 `DDR` / `LLCC` / `L3` 基础上补写顶层 `boost_freq`，并新增 `DDRQOS` 域（`*/min_freq` 与 `boost_freq`）；WebUI 的 DDR / LLCC 滑块同步写入同域全部 `memlat` / `bwmon` voter 与 `boost_freq` 并持久化至 `.bus`。
- **跨 OTA 系统更新自动保护**：`post-fs-data.sh` 检测 `ro.build.version.incremental` 变化时立即对 `/data/vendor/thermal` 目录与场景热表执行 `chattr -i` 预解锁并写入 `.ota_detected`；`service.sh` 开机完成后自动还原原厂热表、回退 `kernel` 策略并移除 `nolimit`，防止跨大版本 OTA 后热表不匹配。
- **28 场景热表清单、归属保护与安全还原**：`lib/thermal.sh` 改用确定性 `manifest.v2` 备份清单（兼容旧版完整 `checksum` 备份用于升级还原），移除 `pm_thermal_dir_check` 危险文件删除逻辑，新增 `pm_scene_check` 拒绝覆盖第三方改动与 `pm_match_all` 部署校验；同时保留 `via=pid` 与 HyperOS 还原兼容逻辑，避免 `decrypt.txt` 未更新导致卡死。
- **锁卫生、统一采样与基线恢复**：`lib/safety.sh` 新增 `pm_owner_live` 僵尸锁回收（`.lock_gc`）、统一 `pm_sample`（保留真实 `25 °C` 与 `skin_source=board`）、`apply_failed` 脱离冷却自动重试；`pm_restore_cap` 要求写入成功才删快照并容忍 HAL 在硬件范围内的钳制。
- **狂暴档零 fork 多域同步与 SM8750P 调优**：`guard.sh` 新增 `pm_od_sync` 单次写锁同步 CPU/GPU/DDR/LLCC/`sconfig` 策略（对手动调低的目标上限自动钳制底频）；`lib/apply.sh` 补齐 `msm_performance` / `thermal_message` / `walt/smart_freq` / GPU `mod_percent` 可逆调优，修正 `migt_ceiling_freq` 为 8 核格式 `"0:0 ... 7:0"`，新增 `pm_core_ctl_unlock()` 确保先开 `core_ctl` 拉满核上线再关闭，`tune_joyose` 改为仅对已启用包操作；省电档保留开机底频快照至退出，`restore.sh` 在 `orig_min > live_max` 时先抬上限再还原底频。
- **隐私脱敏导出、控制面与 WebUI 交互**：`lib/export.sh` 在 10 节诊断包的 `logcat` 片段中对包名做 `<pkg>` 脱敏并新增 `summary` 精简摘要模式；`status.sh` 与 `piano_diag.sh` 修复冲突扫描拆词与管道丢计数；`webroot/control.sh` 将 `compact` 收归 `piano` 门控、支持关闭态执行并恢复 ZRAM 回写额度，`cpu_max0`/`cpu_max6` 联动压低底频；WebUI 新增动态 10 项狂暴策略核对、`warn:partial:` 兼容、窄屏换行防溢出、`visualViewport` 软键盘避让与页签滚动位置记忆。
- **内存页 ZRAM 观测与手动整理**：WebUI 内存页显示 ZRAM 算法、原始/压缩大小与容量，并提供「温和整理页面缓存与 ZRAM」按钮（`control.sh compact`：按 512 MB 上限分批尝试 ZRAM 回写并仅执行 `drop_caches=1` 与 `compact_memory=1`，不拉高 `min_free_kbytes`）。

> **风险提示**：本版新装默认狂暴档且默认开启 `nolimit=1`（关闭守护进程软件降档与跳闸保护），会大幅提高持续功耗、表面温度与电池负担。**安装与使用前请完整阅读[免责声明与风险告知](https://github.com/ylx9000/PianoMax/blob/main/DISCLAIMER.md)**，严禁边充电边高负载运行。
