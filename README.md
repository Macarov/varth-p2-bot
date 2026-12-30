# Varth 自主 2P bot — 开发包

版本快照：**2026-12-30**  
目标环境：Windows、MAME 0.289、`varth`（World 920714）

这是给以后继续开发用的完整项目包。可直接运行的文件都在 `app/`；MAME 里原来那套脚本没有因此被改动。正式 bot 只写模拟器的 **P2 输入端口**，不写游戏 RAM；`dev/` 里的研究 harness 会为了调查而写 RAM，不能当正式脚本用。

## 先看哪几份

| 文件 | 用途 |
|---|---|
| [`app/scripts/README_varth_p2.md`](app/scripts/README_varth_p2.md) | 面向使用者的完整说明：功能、按键、可调参数、验证结果、限制 |
| [`docs/HANDOFF.md`](docs/HANDOFF.md) | 下一次会话的交接：现在做到哪、用户反馈、已知坑、建议下一步 |
| [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md) | 开发笔记：内存地址、对象/命中框、地形碰撞、道具帧映射、测试方法 |
| [`dev/README.md`](dev/README.md) | 研究用 harness 的用法和危险提示 |
| [`validation/README.md`](validation/README.md) | 最终版本的用户实测与候选回归日志 |

## 目录

```text
app/                         可直接部署到 MAME 目录的文件
  play_varth_2p.cmd          启动 MAME + 最小化监视器（自动备份上一轮日志）
  monitor_varth_2p.cmd       单独重开监视器
  scripts/
    varth_p2_bot.lua         正式 bot，只写 P2 输入
    watch_varth_p2.ps1       只读实时监视器（必须保留 UTF-8 BOM）
    README_varth_p2.md       用户说明
docs/                        开发笔记与交接
dev/                         仅调查用；会改游戏状态
  mame/                      可注入的 harness（可指定 VARTH_DEV_DIR）
  python/                    Capstone 反汇编和地形表检查脚本
tools/
  deploy.ps1                 备份 MAME 旧文件并部署 app/
  verify.ps1                 检查文件、监视器 BOM/语法、正式 bot 不写游戏 RAM
validation/                  实测日志和测试证据
VERSION / CHANGELOG.md       版本标识与变更说明
```

## 快速使用

1. 部署（会先把 MAME 里即将覆盖的文件备份到 `scripts\_varth_deploy_backup_<时间>\`）：

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\deploy.ps1 -MameDir 'D:\Games\MAME'
   ```

2. 关掉已开的 MAME，双击 `app\play_varth_2p.cmd`，按 `2` 开 2P 局，投币后开始。  
   详细按键和日志说明见 [`app/scripts/README_varth_p2.md`](app/scripts/README_varth_p2.md)。

也可以不部署，直接把 `app\` 里的文件按相对路径覆盖到 MAME 目录；启动器和监视器用的是 `%~dp0` 相对路径，脚本本身用 MAME 当前目录下的 `scripts/`。

## 当前状态（2026-12-30）

- 正式 bot 已经历多次无窗口回归和用户实测；用户在约 17.8 分钟、从第 0 区打到第 8 区的一局中报告体验很好。
- 那一局日志：**0 条 BOT ERROR**，主武器 **0 次被切**，2 次掉命、15 次自动保险；POD 有两次被飘过的胶囊蹭到换型（不是主动追）。
- 主武器升级优先级、地形碰撞避障、16 位坐标环绕、螺旋弹/火焰对象的命中框纳入、监视器新字段均已实现。
- 重要限制：已有 POD 后不主动强化 POD（H/M/N 胶囊图标会循环变化，碰到时可能切型）；没有针对火箭单位 HP 的“优先击毁”逻辑；没有人工打满 30 关的完整回归。

## 许可证

MIT，见 [`LICENSE`](LICENSE)。

这个仓库只包含脚本和文本，**不包含 Varth 的 ROM、ROM 转储或游戏截图**；MAME 与 Varth 各有自己的版权与许可。

## 版本管理

这个目录本身是一个独立 git 仓库；建议每次改动先看 `git status`，改完跑 `tools\verify.ps1`。压包时用 `git archive`，只收已跟踪文件（不会把 `.git` 或备份塞进去）。

```powershell
git -C . status --short
pwsh -NoProfile -File .\tools\verify.ps1
```
