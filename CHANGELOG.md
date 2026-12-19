# Changelog

本文件记录 PianoMax 各版本的显著变更，格式参照 Keep a Changelog。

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
