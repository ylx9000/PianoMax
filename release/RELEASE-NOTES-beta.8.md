# PianoMax v1.0.0-beta.8

**刷入前**请先在旧版 WebUI 里关掉总开关，确认已还原再刷入。从 `v1.0.0-beta`（最早的公开版）升级，请先在 KernelSU 管理器里移除旧版再装本版。

本版新装默认档位由极限改为均衡。省电 / 均衡两档默认把软温控交还内核，性能 / 极限两档的换表范围见下文。

## 修复

- **`guard.sh` 重启后降档状态丢失**　降档时先把两簇上限与降档级数分别写入 `.stage` / `.level`，守护重新拉起时接着上次的级数走。过温还原后保留 `.tripped`，关掉总开关再打开也要等冷却结束
- **`guard.sh` 无效采样计入冷却时长**　CPU / GPU / 机身三组读数缺一组就中断计时，采样间隔超过 3 秒同样重新计时。连续 120 秒满足回升条件才升一级
- **`profile.sh` 与 `webroot/control.sh` 并发写入**　切档、手调、守护降档与还原共用一把写锁。正在写入返回 `err:busy`，降档或过温还原期间切档、调滑块返回 `err:cooling`
- **`lib/thermal.sh` 还原时波及其他场景表**　只处理 `/data/vendor/thermal/config/thermal-normal.conf`。首次换表前备份并校验原文件，原位置为空则记 `absent`。还原时若文件已被别处换过，保留现有文件
- **WebUI 输入框失焦误写**　未改动的输入框失焦时不再下发 `set`，绊线输入改为先校验整数，修复填入 `55.5` 被当成 `555` 再钳到上限的问题
- **WebUI 读数与状态条**　修正 GPU 频率单位换算与空载降频误判热限的问题。守护心跳过期时优先显示守护未运行，过温还原期间仍可关掉总开关

## 变更

- **`post-fs-data.sh` 与 `guard.sh` 的 CPU / GPU 上限维持**　`guard.sh` 读到 `scaling_max_freq` 高于设定值才往下写，系统压得更低时不再每秒回顶。移除 `post-fs-data.sh` 的开机 GPU 写入与运行时清零 `cooling_device*/cur_state` 的逻辑
- **`lib/safety.sh` 固件识别与温区分类**　按 `ro.build.version.incremental` 核对 `OS3.0.309.0.WPYCNXM`，其他版本沿用系统温控。普通 / 极致两档温度伪装均给 CPU、GPU 留出实温读数，机身绊线仍收紧 3 °C
- **`restore.sh` 还原依据**　节点取本次开机第一次写入前的值，刷新率等跨重启保留的设置另存。还原失败的项留待重试，日志中记 `restore_failed`
- **`lib/apply.sh` 内存调参**　移除主动写 `drop_caches` 与 `compact_memory` 的一次性清理
- **打包与自检**　`build.mjs` 按 `tools/package-files.json` 打包，补入 `LICENSE`。CI 与发布流程增加 `tests/runtime.py`，覆盖换表失败、过温降档、读数中断与关闭还原等路径

## 升级说明

`v1.0.0-beta`（tag `e81dc0e`）之后状态文件名与档位名均有过更改，从该版直接覆盖到本版不受支持。由 `v1.0.0-beta.4` 及之后的版本升级，先在旧版还原再覆盖刷入，重启后到 WebUI 核对档位与软温控。旧版未记录的节点原值无法跨版本还原。

本版跑过模拟节点、温度序列与 WebUI 回归测试，尚未在小米平板 8 Pro 上实测。旧版的频率、温度与功耗数据仅供对照，刷入前请读[免责声明](https://github.com/ylx9000/PianoMax/blob/main/DISCLAIMER.md)。
