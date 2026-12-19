# PianoMax v1.0.0-beta.10

小米平板 8 Pro（`piano` / SM8750P），Android 16–17 / HyperOS 3–4，KernelSU。**第 10 个测试版（`versionCode 11`**：因早期 `beta.2` 跳过 `2` 顺延为 `11`）。本版基于实机 `OS3.0.308.0.WPYCNXM` 完整日志，以及 `OS3.0.3.0`–`OS3.0.309.0`（HyperOS 3 / Android 16）与 `OS4.0.4.0`–`OS4.0.6.0`（HyperOS 4 / Android 17）共 7 个国行官方镜像剖析完成修复并通过 CI 与离线回归；修复后的成品包**待刷入实机验证（2026-12-20）**。

## 升级说明

1. 若旧版仍处于开启状态，请先在 WebUI 关闭总开关并核对还原结果；若遇旧版残留 `err:restore_failed` / `.tripped` 锁，安装本版升级时 `customize.sh` 会自动清理。
2. 在 KernelSU 选择 `PianoMax-v1.0.0-beta.10.zip` 安装后重启。从最早的 `v1.0.0-beta` 升级请先移除旧版再安装。
3. 重启后在 WebUI 核对档位、温区有效性、守护心跳、`mi_thermald` 与无降档开关状态。模块内置 `.boot_probe` 40 秒开机防环启保护：若连续启动失败会自动禁用自身。

## 本版改动

- **五档调度与默认狂暴档**　新增第 5 档「狂暴 (`overdrive`)」（全核锁满 `3.53 / 4.32 GHz`、GPU `1100 MHz` 锁死、DDR `4761 MHz`、LLCC `1211 MHz`、`dynamic_tj=1105105`、自动启用 `nolimit=1`、`cpuidle=1`、`joyose=1`）；拉开性能与极限档梯度，极限档保留温控保险丝，常规降档冷却缩短至 20 秒并支持一键 `clear_trip`。从狂暴切至性能 / 极限或从极限切至性能时自动先执行 `restore.sh`，清理高档位遗留锁定。
- **28 场景热表接管与 `[MONITOR-DYNAMIC-TTJ]`**　从原厂 `odm/etc/thermal-nolimits.conf` 引入 `[MONITOR-DYNAMIC-TTJ]`（`target 1105105`），并在运行时同步写入 `/sys/class/thermal/thermal_message/dynamic_tj`；场景表扩展至 28 项以覆盖 HyperOS 3/4 全部 23 张国行场景表及常见映射表（不触碰 `thermal-boost.conf`），单文件施加 `chattr +i` 防云控回写，还原时完整解锁恢复。
- **SM8750P 真实温区识别**　按 `vendor_boot.img` / `dtbo.img` 真实传感器名重构 `pm_zone_is_cpu` / `pm_zone_is_gpu` / `pm_zone_is_skin`，动态选取主 CPU/GPU 温区并排除 `pm8550-bcl-lvl*` 等非皮肤 BCL/PMIC 节点，避免 `valid=0` 与 `reason=sensors` 连续误跳闸。
- **无脏快照与两阶段安全还原**　修复 `pm_wr_opt` / `pm_pin_opt` 在写入被内核拒绝时残留脏快照的问题；`restore.sh` 调整为先 `pm_clear_spoof` 再 `pm_thermal_revert`，第一遍还原服务与 `scaling_min_freq` 等普通节点、第二遍再还原 `scaling_max_freq`；节点已等于原值或上限回读处于 `[1, 原值]` 区间内即视为完成。
- **降档、总线与 GKI2 6.6 节点适配**　移除恒拒写的 6 个旧 GPU 节点（`force_clk_on`、`force_bus_on`、`force_rail_on`、`force_no_nap`、`popp`、`devfreq/governor`）；`tune_sched` 的 debugfs 节点降为可选写入并在 WebUI 中对缺失节点自动置灰；`sched_upmigrate` / `sched_downmigrate` 自适应单值（SM8750P 6+2 双簇）/双值格式；`speed_mode_enable` 写入失败不再计入硬失败；`stage_to` 降档先下调 `scaling_min_freq` 避免 `max < min`；`kernel` 模式下 `backoff` 阶段同步封顶大核；`bus_dcvs` `hw_max_freq` 锁定收窄至极限 / 狂暴 / 无降档；`pin_cpu` 在 `perf2-hal-1-0` 应用启动瞬时钳制（约 600 ms）后延时复写一次且不计硬失败。
- **原生液态玻璃 WebUI 与文档对齐**　重构为单通道 SVG 位移折射底栏（静息柔光胶囊与浮起水滴双层 GPU 交叉渐变、零回流零滤镜重建、高亮色随水滴流淌）、双对角菲涅尔细高光边、全站光学折射液态开关、系统页独立「液态玻璃」开关（`localStorage` 持久化与轻量磨砂降级）、方向感知页签切换动效与 240 Hz 子步进弹性弹簧物理；修正 WebUI 28 场景说明文案与 `status.sh` 重复键 `p_gpu_minp`，同步更新中英文 README、热表说明与加强版免责声明。

## 跨固件剖析与风险提示

HyperOS 3（Android 16 / `WPYCNXM`）与 HyperOS 4（Android 17 / `XPYCNXM`）共用 `android15-6.6` GKI2 内核家族（`6.6.77` → `6.6.118`）、相同的热表密钥（`thermalopenssl.h`）、相同的 `vendor/etc/thermal-map.conf`、相同的 23 张国行场景热表与相同的 144 个 `dtbo` 温区符号；HyperOS 4 移除了 `migt.ko`，模块已通过 `pm_pin_opt` 自动跳过缺失节点。

> **风险提示**：本版新装默认狂暴档且默认开启 `nolimit=1`（关闭守护进程软件降档与跳闸保护），会大幅提高持续功耗、表面温度与电池负担。**安装与使用前请务必完整阅读[免责声明与风险告知](https://github.com/ylx9000/PianoMax/blob/main/DISCLAIMER.md)**，严禁边充电边高负载运行，并自行承担全部使用风险。
