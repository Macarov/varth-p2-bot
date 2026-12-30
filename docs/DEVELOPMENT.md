# 开发笔记

这份文档记录继续改这个 bot 时最容易踩错的地址、对象分类、道具映射和测试方法。最后更新：2026-12-30。

## 1. 不变量

- 正式文件只有 `app/scripts/varth_p2_bot.lua`。它只调用 MAME 输入端口的 `field:set_value/clear_value`，**不写 RAM、不改命/血/火/分、不用无敌或作弊**。
- 正式脚本默认从 MAME 当前目录读 `scripts/varth_p2_bot.lua`；日志/monitor 文件固定写 `scripts/varth_p2_bot.log`、`varth_p2_status.txt`、`varth_p2_telemetry.csv`（相对 MAME cwd）。
- `dev/`、`tools/`、`validation/` 不是部署内容。`research_*` 和 `test_bot_jump.lua` 会写 RAM 或设置无敌；只能用于独立测试实例。
- 测试会覆写 MAME `scripts/` 里的运行日志，**开测前先备份用户正在用的日志**。`play_varth_2p.cmd` 自身只负责备份上一轮为 `.prev`，不要把它当完整测试保护。

## 2. 环境与启动

- MAME：0.289，`varth`（World 920714）。下文的 `D:\Games\MAME` 只是示例路径，换成自己的安装目录。
- Python 3，反汇编脚本需要 `capstone==5.0.7`；用系统里的 `python` 运行即可。
- MAME Lua：`manager.machine`、`machine.memory.shares[":mainram"]`、`machine.memory.shares[":gfxram"]`、`machine.memory.regions[":maincpu"]`。
- ROM 转储：`dev/mame/dump_rom.lua` 把 `:maincpu` 区域写成 `varth_maincpu_rom.bin`（4MB）。**不要把这个 ROM 转储放进 git/zip**；它只是本地分析材料。
- MAME 默认配置：`frameskip 0`、`autoframeskip 0`、`throttle 1`、`vsync 0`、`syncrefresh 0`。所以模拟落后时不会偷跳帧，会真实变慢。

## 3. 当前 bot 结构

文件顶部是常量；之后按顺序：

1. 输入端口字段：`:IN1`，P2 方向 256/512/1024/2048，Button1 4096，Button2 8192（炸弹），Button3 16384 不碰。
2. RAM helper：`r8/r16/rs16/r32`、`wrap16`/`delta16`（16 位环绕）。
3. 命中框：从 ROM `0x08F246` 预载 148 个 8 字节框。
4. 地形缓存：从 `:gfxram+0x18000` 读 4096 格，每 30 帧重建；地形函数 `terrain_hits` / `terrain_clearance`。
5. `on_frame_done` → `step_bot`：处理 F2、模式、扫描、选道具、预测走位、保险、写状态/遥测。
6. 选目标：`item_priority(kind, fv, wtype, podOn)`；优先级 4=POW、3=当前同型主武器、2=没 POD 时先拿一个 POD、1=其他。
7. 走位：对 9 个方向候选，预测未来 `HORIZON=32` 帧。弹幕用闭式最小距离；地形逐帧检查；异型主武器/已有 POD 后的 POD 胶囊用 28/96px 避让泡。
8. 自动保险：候选里最优（`bestHitNear`）在未来 12 帧仍会撞弹、且 `inv==0`、有炸弹、距上次 ≥90 帧，就按 Button2 2 帧。

## 4. RAM 地图（地址为相对 `0xFF0000` 的偏移）

| 内容 | 地址/字段 |
|---|---|
| P1 玩家结构 | `0x8300` |
| P2 玩家结构 | `0x8400` |
| P1/P2 的 `there` / `kind` / `doing` / `X` / `Y` / `frame` | `+0x00/+0x02/+0x04/+0x08/+0x0C/+0x14` |
| 命中框索引（frame+5） | 见 `kBoxes` |
| 无敌帧 | `+0x23`（只读；研究脚本才写） |
| 分数（BCD long） | `+0x90`（P2 `0x8490`） |
| 命（BCD） | `+0xA4`（P2 `0x84A4`） |
| 主火力 | `+0xB0` word；bot 读低字节 `+0xB1`（高档字节实测一直为 0） |
| 主武器类型 | `+0xB2`：0=Machine Gun，2=Wide，4=Laser |
| 炸弹 | `+0xB3`（上限 5） |
| POD 有无 | `+0x70`（`0x8470`） |
| POD 强化档位 | `+0xB6`（`0x84B6`，0..2） |
| POD 类型 | `+0xB8`（`0x84B8`）：0=Homing，1=Missile，2=Napalm |
| 其他表盘字段 | `0x82A6` show、`0x82AE` playersIn、`0x8000` step、`0x8004` part、`0x8008` areaStep、`0x8500` area、`0x8502` rank、`0x82BA/0x82BC` camera X/Y |

模式判断：`show~=0` → attract；`step=2, part=0` → pod select；`step=2, part=2, aStep=2` → playing；`aStep=4` → area_over。

玩家实际主火力是 word，最高 7（显示 0..7；Varth 有 8 档）。死亡会掉回较低火力，**不要把 power 变化当成只有拾取**。

### 对象槽位

- 固定 0x40 字节记录，起始偏移 `0x800E + 0x40*k`；扫描到 `0xFFC0`。boss 槽位是 0x80 字节，但每个槽位起点仍落在 0x40 网格上。
- 活动判定：`there` 为 `1`、`2` 或 `0xFF`；有效截图指针 `fv` 在 `0x1000..0x3FF000`；`kind != 0xFF`。
- 友方池：`0x9F8E..0xAF4E`（玩家子弹），`0xAF8E` 和 `0xAFCE`（两个 POD）。这些不是威胁。
- 命中框中心：`cx = x + startAcross + extentAcross/2`，`cy = y + startUp + extentUp/2`；半径用半宽/半高勾股 `geo`，长条框上限截到 150。预测按对象速度（相邻帧位置差）线性外推。
- 旧版本曾无视 `there==0xFF`、只认 `kind<=0x50/doing<=0x10`、按 `Y` 范围过滤，均已修掉；**不要再加回这些白名单**。

### `kind 0x10` 的两类东西

要分开，不能一刀切：

- `frame 0x507xx`：小型纯显示火花，只在绘制列表 `1F4F` 中，不参与对玩家的命中测试。bot 跳过它。
- `frame 0x42Axx`：第 3 关的螺旋状弹幕，完整 RAM 调查时在敌方子弹列表 `1F46` 中找到（如帧 3120）。这是真威胁，bot 要处理。
- 其他 `kind 0x10` 对象（不同帧）仍按正常活动对象加命中框处理。

## 5. 地形碰撞

- 游戏检查地面的区域掩码是 `0x0E010810`，即区域 4、11、16、25、26、27。
- 地形格在 `:gfxram` 偏移 `0x18000`；4 字节一格；由程序地址 `0x918000` 访问。
- 网格索引（格坐标 `tx=x>>4, ty=y>>4`）：

  ```text
  offset = ((x & 0x300) << 4) + ((x & 0xF0) >> 2) + ((y & 0x3F0) << 2)
  index  = offset / 4
  ```

  等价于 4 个 16 列 × 64 行的 X 页；Y 每 1024px 环绕，X 每 1024px 重新按页处理。
- 格子的 `byte[+2] & 0xFC` 是 class；碰撞表单项在 ROM `0x4A46 + 2*class`，首字节 bit0=1 表示实心格。
- bot 的保守近似：实心格当 16×16 方块，玩家安全半径 8px。每帧对候选路径从 t=1..32 逐点检查。第 27 关回归中实心格未进入，最近边缘 9.0px；所以这个近似有效但会稍微保守。
- 用户掉命坐标校验（原始会话）：第 11 关 `(191,1259)` 是实心（class 12），第 11 关 `(188,1683)` 不是；第 27 关 `(276,907)`、`(337,2017)` 是实心（class 4/60），第 27 关 `(365,1762)`、`(330,2530)` 不是；第 4 关 `(152,1555)` 不是。**不要把每一命都归因给地形**。
- 地形碰撞不会触发自动保险：保险不能解决被地形挤出画面。

## 6. 道具帧映射（已经受控收集验证）

拾取体 `frame` 在 `0x61xxx`，以 32×32 物体判定。**同一 `kind` 会混着不同物品，必须看帧块**：

| 帧块 | 物品 | 主武器条件 |
|---|---|---|
| `0x6123E..0x61257`（kind 0） | POW 通用加主火力 | 始终加 1；实测 1→2 且加分 |
| `0x6126C..0x61287`（kind 1） | Machine Gun 图标 | 当前 type=0 才加火力；否则切回机炮 |
| `0x61288..0x612A3`（kind 1） | Wide 图标 | 当前 type=2 才加火力；否则切到 Wide |
| `0x612A4..0x612BF`（kind 1） | Laser 图标 | 当前 type=4 才加火力；否则切到 Laser |
| `0x61304..0x613D8`（kind 4） | POD 胶囊，图标循环 H/M/N | 第一次装 POD；之后不要按当前图标追（会变） |

POD 胶囊图标验证：帧 `0x61334` 收集后 P2 的 `podType=0`（Homing），帧 `0x61350` 后 `podType=1`（Missile）；三组帧推测分别为 `0x61304..0x6134C`、`0x61350..0x61398`、`0x6139C..0x613D8`（Napalm 组未单独收集验证）。**图标会循环变化**，要“只拿同型”必须在靠近时等图标轮换，当前实现没有这一套时机控制；现在采用保守策略：没 POD 时拿第一次，之后绕开所有 POD 胶囊。

实测也确认：

- kind 0/1 的 POW/MG/Wide/Laser 帧块分别会改变 `+0xB1/+0xB2`；
- 收集 `0x61334` 后 `pod presence +0x70` 0→1、`+0xB8` 0，`+0xB6` 0；
- `0x6149E` 的蓝色脸图标只加分数；`0x6147A`（kind 8）在测试中没有改变主武器/POD/炸弹/命/分，暂按低优先级未知奖励；
- `0x6123E` 与 `0x6126C` 等图标可能看起来完全不像 POW 字母，所以不要用“看起来像不像图标”决定是否跳过。

## 7. 当前分类 / 闪避策略的已知结论

- 火焰：`kind 0x1A/0x27` 的大团视觉火焰对象，和火焰核心附近 `kind 0x04 / frame 0x428xx` 的小判定弹；为安全，所有有命中框对象仍当威胁。这里没有按“看起来是特效”再细分。
- 敌人火箭：用户确认没有制导导弹；敌方是两类**有 HP 的直射火箭单位**：飞机挂的快速小火箭、发射车的大型慢速火箭。它们走普通对象池和命中框，不需要专门的弹种白名单；大型慢速火箭满足索敌条件时会被对齐瞄准。当前没有按 HP 优先击毁它们的专门逻辑。
- 游戏变慢：是原版 Varth 的 slowdown（密集精灵/爆炸/子弹压 68000），不是 MAME 或 bot 瓶颈。实测带完整 bot 的加速跑平均速度仍有 16–17 倍实时；用户一局平均约 59.6fps。MAME 0.289 默认保留原来的 12MHz 68000 与不跳帧行为，所以重场景会变慢。不要为了“让 60fps”去改 bot 预测的帧语义；这是一手资料，不是 bug。
- 旧版本曾因 `Y>8192` 过滤、未处理 16 位回绕、按 kind 过滤/跳过 0x10、用 kind 当道具类型，导致后期“看不见敌人”、坐标算出 `-65196`、漏螺旋弹、道具选错；这些根因都要守住。

## 8. 测试流程

建议的顺序：

1. 先备份 MAME `scripts` 里的用户日志/CSV/状态文件（如果存在）。
2. 部署：`pwsh -NoProfile -File .\tools\deploy.ps1 -MameDir 'D:\Games\MAME'`。
3. 跑 `pwsh -NoProfile -File .\tools\verify.ps1`（检查监视器 BOM/语法、正式 bot 不写 RAM）。
4. 做一次无窗口长测（见 `dev/README.md`）。`test_bot_run.lua` 从第 0 关开始；`test_bot_jump.lua` 用 `area_target.txt` 跳到指定区域。
5. 产出新的候选验证日志后，把“最终用户实际一局”与“候选回归”分开写入 `validation/`，不要把候选运行说成最终构建验证。
6. 改正式 bot 后更新 `app/scripts/README_varth_p2.md` 和本文件；提交 git；`git archive` 重新压包。

真实开发时最常用的两项回归：

- 第 3 关：螺旋弹与主武器升级优先级（`test_bot_jump.lua`，`area_target.txt=3`）。
- 第 27 关：地形碰撞（`area_target.txt=27`，遥测的 `terrain/tblocked/tgap` 字段，应无 `tblocked=1`，`tgap` 不应太低）。

`-seconds_to_run`、`-nothrottle`、无窗口参数等具体命令见 `dev/README.md`；发现 MAME 输出里的 `Average speed` 可以判断瓶颈在不在宿主机。

## 9. 残余风险 / 下一步

- POD 同型强化没有做；若要实现，需要在运动到胶囊附近时按 `kind4/frame` 的 H/M/N 帧组判断、等待正确帧再碰。现有简单过滤会把整类胶囊都绕开。
- 无制导导弹；所有弹道仍按匀速外推。大型/快速火箭目前实测是直线单位；如果遇到会变速/转向的弹种，需要给风险对象加转弯/加速度预测。
- 主武器优先级依赖帧块映射；以后若发现新的武器帧或变体，先用 `research_itemtype1.lua` 受控收集确认，不能直接按 `kind` 猜。
- 没有人工打满 30 关的最终版回归；目前最强证据是用户 0–8 区约 18 分钟实测 + 第 3/27 关跳关回归。
- 用户这局 POD 仍有两次被飘过胶囊蹭到换型（不是主动追）；如要继续精修，可在 96px 避让基础上对 POD 胶囊做运动轨迹预测。
- 正式文件路径常量写死为 `scripts/...`（相对 cwd），这是 MAME 部署时的设计；不要无声改掉 `play_varth_2p.cmd` 的 `cd /d "%~dp0"`。

## 10. 资料

- SHMUPS! Varth 评测（excessive slowdown 的原始描述）：<https://forum.shmups.com/reviews/varth/>
- MAME 的 Varth 备注（把 CPU 时钟提高到 12MHz 以减轻 slowdown）：<https://git.libretro.com/libretro/mame/-/commit/5782fedb115e1088cca4f171118c698d0cfe8c3a?expanded=1>
- The Recomp 项目的 Varth 说明（slowdown: arcade perfect / none）：<https://github.com/tmcleroy/cps2recomp/blob/94264de5b29e1629af313f9a5513c8ff65eb24a9/games/varth/README.md>
