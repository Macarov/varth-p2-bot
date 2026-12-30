# 研究 harness（不是正式脚本）

**警告**：这里的 Lua 脚本会为了调查写游戏 RAM、设无敌或移动对象；正式 bot 不会。不要把这些挂到用户的正常游戏里，也不要把它们复制到 `app/`。

- `test_bot_run.lua`：加载正式 bot，模拟 1P 投币、2P START、1P 点射，从第 0 关开始；只额外写输入。
- `test_bot_jump.lua`：加载正式 bot，并可写 `kArea=0x8500` 跳到指定区域；不设无敌，用于真实地形/弹幕回归。需要 `area_target.txt`（数字区域）。
- `research_area.lua`：跳到目标区域，P1/P2 写无敌帧 `0x8323/0x8423=F0`，每 15 帧存主 RAM 快照（64KB/张）。需要 `area_target.txt`。输出 `area_survey_<area>/`。
- `research_terrain.lua`：同上，另存 `:gfxram[0x18000..0x1C000)` 地形图（16KB/张）；输出 `terrain_survey_<area>/`。
- `research_shots.lua`：同上，存 224×384 PNG + 主 RAM 快照；输出 `shots_<area>/`。用 `read_image` 或 Pillow 看。
- `research_itemtype1.lua`：在指定帧把**一个**指定 kind/帧范围的拾取体移到 P2 身上，记录 P1/P2 的 `+90..BF`、POD 状态和得分；用来验证道具类型。需要 `itemtest_target.txt`，格式：

  ```text
  <测试帧> <kind十六进制> <fv下限十六进制> <fv上限十六进制> [区域十六进制，默认3]
  例：1805 1 61288 61289    （第3关，帧1805，kind01，fv 0x61288..0x61289）
  ```

  输出 `itemtest_a<area>_<kind>_<fvLo>_<frame>/`。脚本会移动拾取体自身，这是研究手段，不是正式 bot 行为。
- `probe_shares.lua`：列出 MAME Lua 可用的 memory shares。
- `dump_rom.lua`：把 `:maincpu` 程序区写出为 `varth_maincpu_rom.bin`（约 4MB）；供 `dev/python` 使用。**不要把 ROM 转储提交到 git/zip。**

所有脚本读取 `VARTH_DEV_DIR` 环境变量作为输出/输入目录；没设置时默认用 `%USERPROFILE%\varth-dev\`（`HOME/varth-dev/`）。目录必须已存在。

## 跑一份无窗口测试

先把 `app/` 部署到 MAME（脚本里 `dofile("scripts/varth_p2_bot.lua")` 需要它），并备份 MAME `scripts/` 里的用户日志。

```powershell
$proj = (Get-Location).Path   # 在仓库根目录执行这组命令
$mame = 'D:\Games\MAME'
$work = Join-Path $proj 'dev_work'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$env:VARTH_DEV_DIR = $work
Set-Content (Join-Path $work 'area_target.txt') '27'

Push-Location $mame
.\mame.exe varth `
  -autoboot_script (Join-Path $proj 'dev\mame\test_bot_jump.lua') `
  -video none -sound none -nothrottle -skip_gameinfo `
  -seconds_to_run 80 `
  -cfg_directory (Join-Path $work 'mame_cfg') `
  -nvram_directory (Join-Path $work 'mame_nvram') `
  -snapshot_directory (Join-Path $work 'mame_snap')
Pop-Location
```

跳关测试结束后的 bot 日志仍在 MAME 的 `scripts/varth_p2_bot.log` / `varth_p2_telemetry.csv`，**不在 `$work`**；`$work` 里的是 `varth_bottest.log` 和调查输出。要归档最终证据时，把两处都复制走。

`test_bot_run.lua` 不需要 `area_target.txt`，把 `-seconds_to_run` 改成想要的长度即可。`-seconds_to_run` 结束后 MAME 会在 stdout 打印 `Average speed: ...`；如果平均速度远远高于 100%，说明宿主和 Lua 还有余量，慢动作不是性能瓶颈。

如果要在全新机器跑：把 `dev\python` 里的测试脚本配合自己的 ROM 转储使用；Python 需要 `capstone==5.0.7`，并把 `varth_maincpu_rom.bin` 放到 `VARTH_DEV_DIR` 或默认的 `%USERPROFILE%\varth-dev\`。

## Python 工具

`dev/python/` 里是从正式调查留下的最小反汇编/表检查脚本，均用 `VARTH_DEV_DIR/varth_maincpu_rom.bin`：

- `terrain_table.py`：打印 `0x4A46` 地形碰撞表；
- `disasm_ground.py` / `disasm_ground2.py` / `disasm_ground3.py`：反汇编 `$1123A` 地面判定、`$454c`、`$4a24`、`$44be` 等；
- `disasm_hittests.py`：反汇编 `0x81b96..0x82d20` 的对象碰撞/测试代码。

这些脚本和说明仅用于离线理解，不是运行游戏所必需的。
