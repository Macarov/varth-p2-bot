[CmdletBinding()]
param(
    [string]$MameDir = 'D:\Games\MAME'
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$app = Join-Path $project 'app'
$problems = New-Object System.Collections.Generic.List[string]

$required = @(
    'app\play_varth_2p.cmd',
    'app\monitor_varth_2p.cmd',
    'app\scripts\varth_p2_bot.lua',
    'app\scripts\watch_varth_p2.ps1',
    'app\scripts\README_varth_p2.md'
)
foreach ($rel in $required) {
    if (-not (Test-Path -LiteralPath (Join-Path $project $rel))) { $problems.Add("缺少文件：$rel") }
}

$ps1 = Join-Path $app 'scripts\watch_varth_p2.ps1'
if (Test-Path -LiteralPath $ps1) {
    $bytes = [System.IO.File]::ReadAllBytes($ps1)
    if ($bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) {
        $problems.Add('watch_varth_p2.ps1 缺少 UTF-8 BOM（Windows PowerShell 5.1 会把中文当 ANSI）')
    }
    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($ps1, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count -gt 0) {
        foreach ($err in $errors) { $problems.Add("监视器语法错误：$($err.Message)") }
    }
}

$bot = Join-Path $app 'scripts\varth_p2_bot.lua'
if (Test-Path -LiteralPath $bot) {
    $text = Get-Content -LiteralPath $bot -Raw -Encoding UTF8
    if ($text -match 'main:write_|main\.write_|gfx:write_|gfx\.write_') {
        $problems.Add('正式 bot 出现了写 RAM 调用；正式脚本只能写输入端口')
    }
    foreach ($needle in @('K_BOXES = 0x08F246', 'TERRAIN_BASE = 0x18000', 'podOffType', 'delta16', 'nonHittingSpark')) {
        if ($text -notmatch [regex]::Escape($needle)) { $problems.Add("正式 bot 缺少预期内容：$needle") }
    }
}

foreach ($file in @('app\play_varth_2p.cmd', 'app\monitor_varth_2p.cmd')) {
    $p = Join-Path $project $file
    if (Test-Path -LiteralPath $p) {
        $t = Get-Content -LiteralPath $p -Raw
        if ($t -notmatch '%~dp0') { $problems.Add("$file 没有使用 %~dp0 相对路径") }
    }
}

if (Test-Path -LiteralPath $MameDir) {
    foreach ($rel in @('play_varth_2p.cmd','monitor_varth_2p.cmd','scripts\varth_p2_bot.lua','scripts\watch_varth_p2.ps1','scripts\README_varth_p2.md')) {
        $src = Join-Path $app $rel
        $dst = Join-Path $MameDir $rel
        if (Test-Path -LiteralPath $dst) {
            $h1 = (Get-FileHash -Algorithm SHA256 -LiteralPath $src).Hash
            $h2 = (Get-FileHash -Algorithm SHA256 -LiteralPath $dst).Hash
            if ($h1 -ne $h2) { Write-Host ("提示：MAME 里的 {0} 与包内不同（尚未部署最新版，或正在开发）" -f $rel) -ForegroundColor Yellow }
        } else {
            Write-Host ("提示：MAME 里还没有 {0}" -f $rel) -ForegroundColor Yellow
        }
    }
}

if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host ("错误：" + $_) -ForegroundColor Red }
    exit 1
}
Write-Host "项目文件检查通过：BOM、PS1 语法、正式 bot 无 RAM 写入、启动器相对路径都正常。" -ForegroundColor Green
