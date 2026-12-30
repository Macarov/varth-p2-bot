[CmdletBinding()]
param(
    [string]$MameDir = 'D:\Games\MAME',
    [switch]$NoBackup
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$app = Join-Path $project 'app'
if (-not (Test-Path -LiteralPath (Join-Path $app 'scripts\varth_p2_bot.lua'))) {
    throw "找不到包内正式脚本：$app\scripts\varth_p2_bot.lua"
}
if (-not (Test-Path -LiteralPath (Join-Path $MameDir 'mame.exe'))) {
    throw "没有在 $MameDir 找到 mame.exe"
}

$items = @(
    @{ Src = Join-Path $app 'play_varth_2p.cmd';            Rel = 'play_varth_2p.cmd' },
    @{ Src = Join-Path $app 'monitor_varth_2p.cmd';         Rel = 'monitor_varth_2p.cmd' },
    @{ Src = Join-Path $app 'scripts\varth_p2_bot.lua';     Rel = 'scripts\varth_p2_bot.lua' },
    @{ Src = Join-Path $app 'scripts\watch_varth_p2.ps1';   Rel = 'scripts\watch_varth_p2.ps1' },
    @{ Src = Join-Path $app 'scripts\README_varth_p2.md';   Rel = 'scripts\README_varth_p2.md' }
)

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backup = Join-Path $MameDir ("scripts\_varth_deploy_backup_" + $stamp)
if (-not $NoBackup) {
    foreach ($it in $items) {
        $dst = Join-Path $MameDir $it.Rel
        if (Test-Path -LiteralPath $dst) {
            $bak = Join-Path $backup $it.Rel
            $dir = Split-Path -Parent $bak
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
            Copy-Item -LiteralPath $dst -Destination $bak -Force
        }
    }
}

foreach ($it in $items) {
    $dst = Join-Path $MameDir $it.Rel
    $dir = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Copy-Item -LiteralPath $it.Src -Destination $dst -Force
    $a = (Get-FileHash -Algorithm SHA256 -LiteralPath $it.Src).Hash
    $b = (Get-FileHash -Algorithm SHA256 -LiteralPath $dst).Hash
    if ($a -ne $b) { throw "复制后校验失败：$dst" }
    Write-Host ("部署 {0}" -f $it.Rel)
}

if (-not $NoBackup) { Write-Host ("旧文件备份：{0}" -f $backup) }
Write-Host "完成。先关掉旧的 MAME 和旧监视器窗口，再双击 MAME 目录下的 play_varth_2p.cmd。"
