# Static fallback checks for environments without the Flutter SDK.
# Real acceptance is still `flutter analyze` + `flutter build apk` in CI.
#
# Usage (from the repo root):  powershell -ExecutionPolicy Bypass -File mobile\tool\check.ps1
# If python is not on PATH:    ... -Python <python.exe>   (or set FIRETICK_PYTHON)
param(
    # Optional: path to a working python.exe
    [string]$Python = ''
)

$ErrorActionPreference = 'Stop'
$env:PYTHONIOENCODING = 'utf-8'

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$lib = Join-Path $root 'mobile\lib'

function Test-Python([string]$path) {
    if (-not $path -or -not (Test-Path $path)) { return $false }
    & $path --version *> $null
    return ($LASTEXITCODE -eq 0)
}

$candidates = @(
    $Python,
    $env:FIRETICK_PYTHON,
    (Get-Command python -ErrorAction SilentlyContinue).Source,
    (Get-Command python3 -ErrorAction SilentlyContinue).Source,
    (Get-Command py -ErrorAction SilentlyContinue).Source
) + @(
    Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs\Python') -Directory -Filter 'Python*' -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.FullName 'python.exe' }
)

$python = ''
foreach ($candidate in $candidates) {
    if (Test-Python $candidate) { $python = $candidate; break }
}
if (-not $python) {
    throw 'No working python.exe found; pass -Python <path>.'
}
Write-Host "python: $python"

$checks = @(
    @{ name = 'brackets / punctuation'; script = 'syntax_check.py' },
    @{ name = 'cross-file imports'; script = 'import_check.py' },
    @{ name = 'constructor params'; script = 'ctor_check.py' }
)

$failed = 0
foreach ($check in $checks) {
    Write-Host ''
    Write-Host "== $($check.name) ==" -ForegroundColor Cyan
    & $python (Join-Path $PSScriptRoot $check.script) $lib
    if ($LASTEXITCODE -ne 0) { $failed++ }
}

Write-Host ''
if ($failed -gt 0) {
    Write-Host "$failed check(s) failed" -ForegroundColor Red
    exit 1
}
Write-Host 'All static checks passed (flutter analyze / build still required in CI)' -ForegroundColor Green
