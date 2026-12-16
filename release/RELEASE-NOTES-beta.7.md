# PianoMax v1.0.0-beta.7

**刷入前**：从 `v1.0.0-beta`（最早的公开版）升级，请先在 KernelSU 管理器里移除旧版再装本版；`v1.0.0-beta.4` 及之后的版本可直接覆盖刷入。

## 修复

- **`profile.sh` 切换档位假报错**：静默 `tune.sh apply` 与热表操作输出，保证 `ok:` 始终位于首行；总开关关闭时仅保存档位参数而不换表，并在写入末尾落盘 `.profile`
- **`lib/thermal.sh` 原厂热表自愈误删与升级残留**：从 `/odm/etc` 恢复原厂热表时同步回填 `.thermal_orig`，避免后续清理循环将其删除；缺失 `.thermal_captured` 时仍会扫描并清理残留模块热表
- **`guard.sh` 降档、恢复与手动调频一致性**：仅在第 0 档且 `.target` 与热表预设一致时才将控频权让渡给 `mi_thermald`；降档恢复同步写回 `cpu_limits`；传感器恢复后归零 `DEAD` 计数；预热 `.override` 缓存、补全锁校验路径与日志取值时序，并支持由外部 `tune.sh apply` 唤醒重武装
- **`piano_diag.sh` 诊断准确性**：移除硬编码模块路径与保护温区列表，修正 `MYSELF=$$`、`cpu_limits` 只写节点误读及省电档伪装降级判定
- **WebUI 前后端状态同步**：`control.sh` 切换 `zones` 时联动换入或还原热表，写入失败自动回滚状态文件；前端温度卡片新增 CPU 结温与 GPU 温度展示，补齐全量刷新与日志状态过滤事件名
- **`lib/export.sh` 与 `uninstall.sh`**：修复预先导出 `PM_DIR` 时跳过加载 `common.sh` 的问题并补充导出 `spoof`/`gov`；卸载流程统一走单次 `restore.sh` 还原并清理运行时状态缓存
- **`customize.sh`**：补充安装期 `ro.product.device` 机型校验

## 变更

- **动态温区分类与守护零子进程热路径**：`pm_build_zone_cache` 动态生成 `.tz_compute` 与 `.tz_silicon`，`disable_compute_zones` 不再短暂触及硬件保护与 PMIC 温区；`guard.sh` 主循环读取频率阶梯、温度阈值与机身最高温改用零子进程变量辅助函数；`tune_mem` 一次性清理标记移至 `/dev/.pianomax_mem_boot`
- **开机与看门狗去重**：通过 `PM_GUARD_APPLIED=1` 跳过重复初始化，APatch 环境下统一由 `boot-completed.sh` 运行看门狗循环
- **CI 与发布工具链**：加入 `.github/workflows/ci.yml`、`.github/workflows/release.yml` 与 `tools/` 校验脚本，`build.mjs` 改用 `fileURLToPath` 解析仓库根目录

## 升级说明

`v1.0.0-beta`（tag `e81dc0e`）是首个公开版本，状态文件名与档位名在其后有过更名，未做迁移测试，从它直接覆盖到本版不受支持，请先卸载再安装。`v1.0.0-beta.4`（tag `b52df53`）及之后的版本之间可直接覆盖刷入。
