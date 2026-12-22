# Every gate, in one command (the PowerShell twin of tools/gates.sh; Windows PowerShell 5.1 and
# PowerShell 7). Imports the project (so class_name scripts are registered), checks that every
# script compiles and every file is where the code looks for it, runs the test layers in
# tests/layers, and, when the project has an export_presets.cfg, checks that every path the code
# names is inside the exported pack.
#
#   tools/gates.ps1                   every gate, every default layer
#   tools/gates.ps1 unit scenarios    just those layers (a group name works too)
#   tools/gates.ps1 --no-assets ...   skip the asset check (a project not ready for it)
#   tools/gates.ps1 --no-export ...   skip the export check
#   tools/gates.ps1 -h | --help       this text, and nothing is run
#
#   $env:GODOT            the Godot 4 binary (default: godot, then godot4, on PATH)
#   $env:PROJ             the project (default: the current folder if it holds a project.godot,
#                         else the first folder above this script that does)
#   $env:PYTHON           the Python 3 for the export check (default: python3, python, then py)
#   $env:RUNNER           the project's own test runner (res://tests/run.gd) instead of the layers
#   $env:RUNNER_ARGS      Godot flags for the runner's run only ("--fixed-fps 60")
#   $env:IMPORT_TIMEOUT   seconds one import may take before it is stopped and tried again (180)
#   $env:IMPORT_TRIES     how many times the import is tried (2)
#
# Exit 0: every gate passed. 1: a gate failed. 2: it could not run (no Godot, no project, an
# unknown layer name).
#
# A SCRIPT ERROR inside a layer ends that layer's run() where it happened: the checks after it
# never run, nothing counts as failed, and the summary says PASS. So the output is read as well as
# the exit code, and any script error fails the run. Each step's standard output is printed when
# the step ends, and its error output after it.

$Words = @($args)
if ($Words -contains '-h' -or $Words -contains '--help') {
    foreach ($l in [IO.File]::ReadAllLines($PSCommandPath)) {
        if (-not $l.StartsWith('#')) { break }
        Write-Output ($l -replace '^# ?', '')
    }
    exit 0
}

$Here = Split-Path -Parent $PSCommandPath
$Proj = $env:PROJ
if (-not $Proj) {
    if (Test-Path -LiteralPath (Join-Path (Get-Location).Path 'project.godot')) {
        $Proj = (Get-Location).Path
    } else {
        $d = Split-Path -Parent $Here
        while ($d) {
            if (Test-Path -LiteralPath (Join-Path $d 'project.godot')) { $Proj = $d; break }
            $d = Split-Path -Parent $d
        }
    }
}
if (-not $Proj -or -not (Test-Path -LiteralPath (Join-Path $Proj 'project.godot'))) {
    [Console]::Error.WriteLine("no project.godot found; run from the project's folder or set `$env:PROJ")
    exit 2
}
$Godot = $env:GODOT
if (-not $Godot) {
    foreach ($cand in 'godot', 'godot4') {
        $cmd = Get-Command $cand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { $Godot = $cmd.Source; break }
    }
}
if (-not $Godot) {
    [Console]::Error.WriteLine("no Godot found; set `$env:GODOT to the Godot 4 binary")
    exit 2
}

$Assets = $true
$Export = $true
$LayerWords = @()
foreach ($w in $Words) {
    if ($w -eq '--no-assets') { $Assets = $false }
    elseif ($w -eq '--no-export') { $Export = $false }
    else { $LayerWords += $w }
}
$Addon = 'res://addons/project_gates'
$Runner = if ($env:RUNNER) { $env:RUNNER } else { "$Addon/run_tests.gd" }
$RunnerArgs = @()
if ($env:RUNNER_ARGS) { $RunnerArgs = @($env:RUNNER_ARGS -split '\s+' | Where-Object { $_ }) }
$ImportTimeout = if ($env:IMPORT_TIMEOUT) { [int]$env:IMPORT_TIMEOUT } else { 180 }
$ImportTries = if ($env:IMPORT_TRIES) { [int]$env:IMPORT_TRIES } else { 2 }

# Runs a program with no input, waits (at most $TimeoutSec when given) and returns its exit code,
# whether it ran out of time, and what it printed.
function Invoke-Step([string]$Program, [string[]]$Arguments, [int]$TimeoutSec = 0) {
    $out = [IO.Path]::GetTempFileName()
    $err = [IO.Path]::GetTempFileName()
    $in = [IO.Path]::GetTempFileName()
    $quoted = @($Arguments | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } })
    try {
        $p = Start-Process -FilePath $Program -ArgumentList $quoted -NoNewWindow -PassThru `
            -RedirectStandardOutput $out -RedirectStandardError $err -RedirectStandardInput $in
        $null = $p.Handle
        $timedOut = $false
        if ($TimeoutSec -gt 0) {
            if (-not $p.WaitForExit($TimeoutSec * 1000)) {
                $timedOut = $true
                try { $p.Kill() } catch { }
                $p.WaitForExit()
            }
        } else {
            $p.WaitForExit()
        }
        $text = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8)
        $errors = [IO.File]::ReadAllText($err, [Text.Encoding]::UTF8)
        return @{ Code = $p.ExitCode; TimedOut = $timedOut; Out = $text; Err = $errors }
    } finally {
        Remove-Item -LiteralPath $out, $err, $in -Force -ErrorAction SilentlyContinue
    }
}

function Write-Step($r) {
    if ($r.Out) { Write-Output $r.Out.TrimEnd() }
    if ($r.Err) { Write-Output $r.Err.TrimEnd() }
}

# The first import of a fresh project can hang: give it a time limit and try again.
for ($try = 1; $try -le $ImportTries; $try++) {
    $r = Invoke-Step $Godot @('--headless', '--path', $Proj, '--import') $ImportTimeout
    if (-not $r.TimedOut) { break }
    [Console]::Error.WriteLine("the import did not finish in $ImportTimeout s (try $try of $ImportTries)")
}

$r = Invoke-Step $Godot @('--headless', '--path', $Proj, '--script', "$Addon/check_scripts.gd")
Write-Step $r
if ($r.Code -ne 0) { exit 1 }
if ($Assets) {
    $r = Invoke-Step $Godot @('--headless', '--path', $Proj, '--script', "$Addon/check_assets.gd")
    Write-Step $r
    if ($r.Code -ne 0) { exit 1 }
}
$r = Invoke-Step $Godot (@('--headless') + $RunnerArgs + @('--path', $Proj, '--script', $Runner, '--') + $LayerWords)
Write-Step $r
$status = $r.Code
if (($r.Out + $r.Err) -match 'SCRIPT ERROR') {
    Write-Output 'FAIL  a script error stopped a layer part-way (above); its later checks never ran'
    $status = 1
}
if ($status -ne 0) { exit $status }

if ($Export -and (Test-Path -LiteralPath (Join-Path $Proj 'export_presets.cfg'))) {
    $Python = $null
    foreach ($cand in @($env:PYTHON, 'python3', 'python', 'py') | Where-Object { $_ }) {
        $cmd = Get-Command $cand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cmd) { continue }
        $probe = Invoke-Step $cmd.Source @('-c', 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)') 30
        if ($probe.Code -eq 0 -and -not $probe.TimedOut) { $Python = $cmd.Source; break }
    }
    if (-not $Python) {
        [Console]::Error.WriteLine("the project has an export_presets.cfg and no Python 3 was found for the export check; set `$env:PYTHON, or pass --no-export")
        exit 2
    }
    $env:GODOT = $Godot
    $r = Invoke-Step $Python @((Join-Path $Here 'check_export.py'), '--project', $Proj)
    Write-Step $r
    if ($r.Code -ne 0) { exit $r.Code }
}
exit 0
