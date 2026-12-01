# Runs the GUT suite and fails on anything GUT's own exit code lets through:
# runtime SCRIPT ERRORs, parse errors, engine ERROR lines, and test files that
# were silently skipped because they failed to parse (#204).
#
# Usage:  make test      (or)  pwsh -File scripts/run_tests.ps1
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

$godot = & "$PSScriptRoot/godot_path.ps1"
$log = '.godot/gut_last_run.log'

$ErrorActionPreference = 'Continue'   # Godot writes errors to stderr; keep them in the log.
& $godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/ -gexit 2>&1 |
    ForEach-Object { "$_" } | Tee-Object -FilePath $log
$gutExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'

$text = Get-Content -LiteralPath $log
$problems = @()

if ($gutExit -ne 0) { $problems += "GUT exited with code $gutExit" }

$errors = $text | Select-String -Pattern 'SCRIPT ERROR|Parse Error|^\s*ERROR:'
if ($errors) { $problems += "$($errors.Count) error line(s) in the log:"; $problems += $errors | ForEach-Object { "  $($_.Line.Trim())" } }

$expected = (Get-ChildItem -Path tests -Filter 'test_*.gd' -File).Count
$scriptsLine = $text | Select-String -Pattern '^\s*Scripts\s+(\d+)' | Select-Object -Last 1
if (-not $scriptsLine) {
    $problems += "No 'Scripts' count in the GUT summary"
} elseif ([int]$scriptsLine.Matches[0].Groups[1].Value -ne $expected) {
    $problems += "GUT ran $($scriptsLine.Matches[0].Groups[1].Value) scripts, but tests/ has $expected test_*.gd files (parse error?)"
}

if ($problems) {
    Write-Host "`nmake test FAILED:" -ForegroundColor Red
    $problems | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    exit 1
}
Write-Host "`nmake test passed ($expected scripts, no errors)." -ForegroundColor Green
