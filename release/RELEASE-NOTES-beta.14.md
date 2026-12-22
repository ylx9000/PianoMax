# PianoMax v1.0.0-beta.14

小米平板 8 Pro（`piano` / SM8750P），Android 16–17 / HyperOS 3–4，KernelSU。本版版本号为 **`v1.0.0-beta.14` / `versionCode=16`**（高于 `beta.13` 的 `14`）。本版为完全无上限极限版与 Beta 14 体验/稳定性升级的完整合流：省电与均衡档沿用原厂温控，性能、极限、狂暴三档保留 28 场景热表接管、主动顶频与 GPU 锁存清除，狂暴档默认启用无降档（`nolimit=1`），温控页保留默认关闭的四档 25 °C 温度伪装；同时新增日夜切换波纹动画、DDR 独立温度保护、一键邮件反馈，并将语言精简至 5 套。成品包**待刷入实机验证（2026-12-22）**。

> [!WARNING]
> **升级前请先在旧版 WebUI 中关闭总开关并确认还原完成。** 若存在未完成的 `.restore_pending` 或 `.applying`，安装脚本会中止覆盖安装以保护原始备份。覆盖升级会保留有效档位与显式设置，**升级后首次启动会先还原再保持关闭**，请在 WebUI 核对状态后再开启。刷入前请阅读[风险告知](https://github.com/ylx9000/PianoMax/blob/main/DISCLAIMER.md)。

## 日夜切换演示

<p align="center">
  <a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4"><img src="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/theme.gif" width="480" alt="日夜切换，入夜为蓝色波纹，转亮为金色波纹"></a>
</p>
<p align="center"><a href="https://raw.githubusercontent.com/ylx9000/PianoMax/main/docs/PianoMax-beta.14-theme.mp4">点击查看完整高清演示 · MP4（7.9 秒）</a></p>

点击右上角切换深浅色，入夜为蓝色波纹，转亮为金色波纹。波纹扩散到一半（< 65%）再点一次会从当前半径反向收拢；接近铺满后（≥ 65%）再点则直接结算并从按钮重新向外推出新一轮波纹，避免尾段误回缩。开启系统「减弱动态效果」时直接切换。

## 主要变化

- **双轨温控与完全无上限极限释放**　省电 / 均衡保持原厂内核温控（`zones=kernel`），GPU 受热限时自动延后并待解除后补写；性能 / 极限 / 狂暴部署 28 场景热表（`manifest.v2` + `chattr +i`）、静默 `metis`/`migt`/`glk`/`mi_game`、关闭 `perfmgr_enable` 与 `core_ctl`、双通道主动顶频并秒清 GPU 锁存；狂暴档默认启用无降档（`nolimit=1`，可手动开关并支持一键解除冷却锁），锁满 `3.53 / 4.32 GHz`、`GPU 1100 MHz`、`DDR 4761 MHz`、`LLCC 1211 MHz` 与 `dynamic_tj=1105105`。
- **四档 25 °C 温度伪装（默认关闭）**　温控页提供关闭 / 仅框架锁 / 普通 / 极致四档，对已识别的计算温区写入 `25 °C` 与框架热状态覆写，同时保留独立主传感器与硬件安全温区。
- **DDR 独立温度监测与 90 °C 保险丝**　实时显示 `t_ddr`，常规模式（`nolimit=0`）下 DDR 达到 90 °C 立即释放底频并在冷却稳定后自动恢复；传感器缺失时拒绝带病锁频。
- **日夜切换动画与 PrismGlass 交互优化**　支持中断回缩的日夜波纹动效，收紧纵横手势门限减少滚动误触。
- **一键邮件反馈与导出脱敏**　系统页新增「反馈问题」卡片，优先附带 10 节诊断 TXT，不支持附件时自动改用正文内联摘要；导出与邮件日志均脱敏 IPv4/IPv6/MAC 并保留 `joyose`/`powerkeeper` 排障线索。
- **语言精简至 5 套**　保留简体中文、繁體中文、English、文言文、Pirate Speak（364 键），旧版中文 / 英文变体自动平滑迁移，其余回到跟随系统。
- **调度器深度修复**　`/proc/sys/walt/sched_boost` 改用单次引用计数投票（开启 `1` / 关闭 `-1`），根除关闭还原触发 `restore_failed` 与计数泄漏；`sched_upmigrate`/`sched_downmigrate`（含 `group`）按 `down <= up` 安全顺序双向写入与还原；性能档默认调速器改为 `walt` 使 `policy*/walt/*` 调优生效（极限/狂暴档仍保持 `performance`）；非通用 WALT 节点改可选写入避免跨版本误报。
- **底层修复**　修复 LLCC/DDR `bwmon` 节点 `max_freq` 误降与 `wr_fail`；修复内核模式 `gpu_minp` 延后快照遗漏；修复日志空字节截断与并发 `pm_log_trim` 丢行；异常启动改走 `.boot_probe` 安全关闭待还原流程而非直接写 `disable`。

## 已验证与待实机验证

- **已通过自动化验证**：20 个脚本 `sh -n`、全仓 LF 检查、5 套词典 × 364 键一致性、`tests/runtime.py` 49 项后端集成测试、`tests/web.cjs` 与 `tests/gestures.cjs` 桌面 Chromium 回归。
- **待实机验证**：真实 SM8750P 长期满载温升、持续帧率、各邮件客户端附件权限及跨固件升级还原。

## 安装方式

在 KernelSU 管理器 → 模块 → 从本地安装，选择 **`PianoMax-v1.0.0-beta.14.zip`**（不要解压或改名），刷入后重启。
