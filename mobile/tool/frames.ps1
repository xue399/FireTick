# 动效抽帧：录屏 → 按帧导出 → 挑关键帧入库
#
# 用法（在本仓库根目录）：
#   powershell -File mobile\tool\frames.ps1
#   powershell -File mobile\tool\frames.ps1 -Scene delete -Seconds 2
#
# 需要：adb（Android SDK platform-tools）、ffmpeg（PATH 里能找到）
# 产物：docs\motion\<场景>-<时间戳>\frame-000.png ...
param(
    [string]$Scene = 'motion',
    [int]$Seconds = 3,
    [int]$Fps = 60,
    [string]$Device = ''
)

$ErrorActionPreference = 'Stop'

function Require-Command([string]$name) {
    if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
        throw "找不到 $name：请先装好并加进 PATH"
    }
}

Require-Command 'adb'
Require-Command 'ffmpeg'

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outRoot = Join-Path $root "docs\motion\$Scene-$stamp"
New-Item -ItemType Directory -Path $outRoot -Force | Out-Null

$deviceArgs = @()
if ($Device) { $deviceArgs = @('-s', $Device) }

$remote = "/sdcard/firetick-$stamp.mp4"
Write-Host "录屏 ${Seconds}s（请在手机上完成一次 $Scene 操作）..." -ForegroundColor Cyan
& adb @deviceArgs shell screenrecord --bit-rate 12000000 --time-limit $Seconds $remote
if ($LASTEXITCODE -ne 0) { throw 'screenrecord 失败（模拟器不支持，需要真机）' }

$local = Join-Path $outRoot 'raw.mp4'
& adb @deviceArgs pull $remote $local | Out-Null
& adb @deviceArgs shell rm $remote | Out-Null

Write-Host "抽帧 $Fps fps ..." -ForegroundColor Cyan
& ffmpeg -hide_banner -loglevel error -i $local -vf "fps=$Fps" (Join-Path $outRoot 'frame-%03d.png')
if ($LASTEXITCODE -ne 0) { throw 'ffmpeg 抽帧失败' }

$count = (Get-ChildItem $outRoot -Filter 'frame-*.png').Count
Write-Host "完成：$count 帧 → $outRoot" -ForegroundColor Green
Write-Host "挑 6–8 帧（起手 / 中段 ×2–3 / 收尾）改名成 01-before.png 这种形式再提交。" -ForegroundColor DarkGray
