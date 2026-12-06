# 把字体装进工程并启用（不需要 Flutter）
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File mobile/tool/install_fonts.ps1 `
#       -MiSansDir 'C:\path\to\MiSans' -GeistDir 'C:\path\to\geist-font'
#
# 它做两件事：
#   1. 把需要的字重复制到 mobile/assets/fonts/（文件名固定，见下）
#   2. 取消 mobile/pubspec.yaml 里 fonts: 段的注释
#
# 之后在 mobile/ 下跑一次 `flutter pub get` 再构建即可。
# 缺文件只会警告，不会写坏 pubspec；全部缺就什么都不做。
param(
    [Parameter(Mandatory = $true)][string]$MiSansDir,
    [Parameter(Mandatory = $true)][string]$GeistDir
)

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dest = Join-Path $root 'mobile\assets\fonts'
New-Item -ItemType Directory -Path $dest -Force | Out-Null

$wanted = @(
    @{ Name = 'MiSans-Regular.ttf';   Dir = $MiSansDir },
    @{ Name = 'MiSans-Medium.ttf';    Dir = $MiSansDir },
    @{ Name = 'MiSans-Semibold.ttf';  Dir = $MiSansDir },
    @{ Name = 'GeistMono-Regular.ttf'; Dir = $GeistDir },
    @{ Name = 'GeistMono-SemiBold.ttf'; Dir = $GeistDir }
)

$copied = 0
foreach ($item in $wanted) {
    $source = Join-Path $item.Dir $item.Name
    if (Test-Path $source) {
        Copy-Item $source (Join-Path $dest $item.Name) -Force
        $copied++
        Write-Host "copied  $($item.Name)"
    }
    else {
        Write-Warning "缺文件：$source"
    }
}

if ($copied -eq 0) {
    Write-Warning '一个字体都没找到，pubspec.yaml 不动。'
    exit 1
}

$pub = Join-Path $root 'mobile\pubspec.yaml'
$text = [IO.File]::ReadAllText($pub, $utf8)

if ($text -match '(?m)^\s{2}fonts:') {
    Write-Host 'pubspec.yaml 里的 fonts 段已经是启用状态，跳过。'
}
else {
    $marker = '  # fonts:'
    $index = $text.IndexOf($marker)
    if ($index -lt 0) {
        throw 'pubspec.yaml 里找不到注释掉的 fonts 段（可能被改过），请手动取消注释。'
    }

    $head = $text.Substring(0, $index)
    $tail = $text.Substring($index)
    # 逐行去掉行首的 "  # "，保留缩进
    $enabled = ($tail -split "`r?`n" | ForEach-Object {
            if ($_ -match '^\s{2}#\s?') { $_ -replace '^(\s{2})#\s?', '$1' }
            elseif ($_ -match '^\s{2}#$') { '  ' }
            else { $_ }
        }) -join "`n"

    [IO.File]::WriteAllText($pub, $head + $enabled, $utf8)
    Write-Host '已启用 pubspec.yaml 里的 fonts 段。'
}

Write-Host ''
Write-Host "完成：$copied 个字体文件已就位。下一步：" -ForegroundColor Green
Write-Host '  cd mobile; flutter pub get; flutter build apk'
