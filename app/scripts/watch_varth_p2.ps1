$ErrorActionPreference = "SilentlyContinue"

# Varth 2P 实时监视器（只读）
# 读取 bot 写出的 varth_p2_status.txt 和 varth_p2_bot.log，不向 MAME 发送任何输入。

$root       = Split-Path -Parent $MyInvocation.MyCommand.Path
$statusPath = Join-Path $root "varth_p2_status.txt"
$logPath    = Join-Path $root "varth_p2_bot.log"
$csvPath    = Join-Path $root "varth_p2_telemetry.csv"
try { $Host.UI.RawUI.WindowTitle = "Varth 2P Monitor" } catch {}

function OnOff([string]$v) {
    if ($v -eq "1") { return "开" }
    return "关"
}

function ModeText([string]$m) {
    switch ($m) {
        "playing"   { return "对局中" }
        "pod_select"{ return "选择 pod" }
        "area_over" { return "过关/过场" }
        "attract"   { return "标题演示" }
        "other"     { return "其他" }
        "boot"      { return "启动中" }
        default     { if ([string]::IsNullOrEmpty($m)) { return "未知" } ; return $m }
    }
}

function WeaponText([string]$w) {
    switch ($w) {
        "0" { return "机炮 / Machine Gun" }
        "2" { return "3-way / Wide" }
        "4" { return "Laser" }
        default { return "未知($w)" }
    }
}

function PodText([string]$t) {
    switch ($t) {
        "0" { return "Homing" }
        "1" { return "Missile" }
        "2" { return "Napalm" }
        default { return "未知($t)" }
    }
}

while ($true) {
    Clear-Host
    Write-Host "================================================" -ForegroundColor DarkCyan
    Write-Host "   Varth 2P 实时监视器  (只读，不干扰 MAME)" -ForegroundColor Cyan
    Write-Host "================================================" -ForegroundColor DarkCyan

    $s = @{}
    $age = 999
    $haveStatus = $false

    if (Test-Path -LiteralPath $statusPath) {
        $stamp = (Get-Item -LiteralPath $statusPath).LastWriteTime
        $age = [math]::Round(((Get-Date) - $stamp).TotalSeconds, 1)
        $lines = Get-Content -LiteralPath $statusPath -Encoding UTF8
        foreach ($line in $lines) {
            if ($line -match '^([^=]+)=(.*)$') {
                $s[$Matches[1]] = $Matches[2]
            }
        }
        if ($s.ContainsKey("frame")) { $haveStatus = $true }
    }

    if (-not $haveStatus) {
        Write-Host ""
        Write-Host "等待 bot 的状态文件..." -ForegroundColor Yellow
        Write-Host "请确认已经关掉旧 MAME，并用 play_varth_2p.cmd 重新启动。" -ForegroundColor Yellow
    } else {
        $modeText = ModeText $s["mode"]
        Write-Host ""
        Write-Host ("状态时间 {0}  (最后更新 {1} 秒前)   帧 {2}   模式 {3}   区域 {4}   rank {5}" -f $s["clock"], $age, $s["frame"], $modeText, $s["area"], $s["rank"])
        if ($age -gt 3) {
            Write-Host ("注意：状态已 {0} 秒未更新——MAME 可能暂停、退出，或还在标题画面。" -f $age) -ForegroundColor Yellow
        }
        Write-Host ("bot: {0}    当前活动: {1}" -f (OnOff $s["enabled"]), (OnOff $s["active"]))
        Write-Host ("2P: 命 {0}   火力 {1}   主武器 {2}   炸弹 {3}   无敌帧 {4}   there={5} doing={6}" -f $s["lives"], $s["power"], (WeaponText $s["wtype"]), $s["bombs"], $s["inv"], $s["there"], $s["doing"]) -ForegroundColor Yellow
        if ($s["pod_on"] -eq "1") {
            Write-Host ("POD: {0}   强化档位 {1}/3" -f (PodText $s["pod_type"]), ([int]$s["pod_pwr"] + 1)) -ForegroundColor DarkCyan
        } else {
            Write-Host "POD: 未装备" -ForegroundColor DarkGray
        }
        Write-Host ("位置: P2=({0},{1})  P1=({2},{3})  camera=({4},{5})" -f $s["p2x"], $s["p2y"], $s["p1x"], $s["p1y"], $s["camx"], $s["camy"])
        Write-Host ("屏幕: P2 的 x={0}  y(display from top)={1}" -f ([int]$s["p2x"] - [int]$s["camx"] - 16), (383 - ([int]$s["p2y"] - [int]$s["camy"])))
        if ($s["terrain"] -eq "1") {
            if ($s["tblocked"] -eq "1") {
                Write-Host ("地形避障: 开；P2 当前在实心格内（危险）  最近实心格 {0} px" -f $s["tgap"]) -ForegroundColor Red
            } else {
                Write-Host ("地形避障: 开；P2 未进实心格  最近实心格 {0} px（>48 或本关无）" -f $s["tgap"]) -ForegroundColor Green
            }
        } else {
            Write-Host "地形避障: 本关无地面碰撞（仅第 4/11/16/25/26/27 关有）" -ForegroundColor DarkGray
        }
        Write-Host ""
        if ($s["active"] -eq "1") {
            Write-Host ("威胁对象: {0}    最近间隙: {1} px    评分: {2}" -f $s["threats"], $s["gap"], $s["score"])
            Write-Host ("动作: ({0})   道具冲刺: {1}   开火脉冲: {2}   保险键: {3}" -f $s["move"], (OnOff $s["dash"]), (OnOff $s["fire"]), (OnOff $s["bomb"])) -ForegroundColor Green
            Write-Host ("道具目标: {0}" -f $s["item"])
            Write-Host ("索敌目标: {0}" -f $s["aim"])
            Write-Host ("最近威胁 1: {0}" -f $s["near1"]) -ForegroundColor DarkYellow
            Write-Host ("最近威胁 2: {0}" -f $s["near2"]) -ForegroundColor DarkGray
        } else {
            Write-Host "当前没有在控制 2P（标题/pod 选择/过场/坠机中）。" -ForegroundColor DarkGray
        }
    }

    Write-Host ""
    Write-Host "最近事件记录（已过滤周期状态）:" -ForegroundColor Yellow
    if (Test-Path -LiteralPath $logPath) {
        $events = Get-Content -LiteralPath $logPath -Encoding UTF8 -Tail 500 | Where-Object { $_ -notmatch '\sstate lives=' }
        if ($events) {
            $events | Select-Object -Last 9 | ForEach-Object { Write-Host $_ }
        } else {
            Write-Host "(还没有事件)"
        }
    } else {
        Write-Host "(等待 varth_p2_bot.log ...)"
    }

    Write-Host ""
    Write-Host "反馈问题时请带：scripts\varth_p2_bot.log + scripts\varth_p2_telemetry.csv" -ForegroundColor DarkGray
    Write-Host "上一轮日志会自动存为 *.prev.log / *.prev.csv。" -ForegroundColor DarkGray
    Write-Host "关闭本窗口不影响游戏；F2 可以开关 bot。" -ForegroundColor DarkGray

    Start-Sleep -Milliseconds 350
}
