# 变更记录

## 公开版（GitHub）

- 首次公开发布到 <https://github.com/Macarov/varth-p2-bot>，许可证 MIT。
- 去掉文档与脚本里的个人路径：dev 脚本的默认目录改为 `VARTH_DEV_DIR` 或 `%USERPROFILE%\varth-dev\`。
- 移除 `docs/evidence/` 中的游戏截图（公开仓库不含 Varth 画面/精灵）；验证日志保留。

## 2026-12-30 — 首个整理好的开发包

- 整理正式文件、监视器、启动器、部署和校验工具。
- 建立 `docs/DEVELOPMENT.md`（内存图、命中框、地形碰撞、道具帧映射、测试方法）和 `docs/HANDOFF.md`。
- 收入第 3/27 关回归 harness、道具受控收集 harness、截图/地形调查脚本。
- 收入用户 2026-12-30 凌晨一局完整日志（第 0–8 区，17.8 分钟）和最终启动短测日志。

本版功能：

- 全对象扫描（不再按 `kind/doing/Y` 过滤）+ 游戏 `kBoxes` 真实命中框预测；`kind 0x10 frame 0x42Axx` 螺旋弹恢复为真威胁，仅跳过 `0x507xx` 纯显示火花。
- 火焰视觉与核心小判定全部当威胁。
- 16 位坐标/相机环绕差值修复，后期 `Y>32767` 不再算错距离和画面边界。
- 第 4/11/16/25/26/27 关读取游戏地形碰撞图，逐帧避开实心格。
- 道具按帧块识别并优先：POW > 当前同型主武器 > 没 POD 时先装 POD > 其他；异型主武器不追且绕开。
- 已有 POD 后不主动追 POD 胶囊（H/M/N 图标循环，易切型），绕开胶囊；第一次装 POD 仍会拿。
- 遥测新增 `wtype/pod_on/pod_type/pod_pwr/terrain/tblocked/tgap/near1/near2`，最近威胁记录对象地址/kind/间隙；监视器显示对应状态。
- 之前已经有的：脉冲开火、自动保险、不依赖 POD 挡弹、选 POD 画面自动确认、`F2` 开关、上一轮日志 `.prev` 备份。

已知限制见 `docs/DEVELOPMENT.md` 第 9 节。
