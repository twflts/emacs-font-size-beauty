<#
.SYNOPSIS
    Measure `font-size-beauty-apply' startup timings on Windows GUI Emacs.

.DESCRIPTION
    Launches fresh Windows GUI Emacs processes with an isolated `--init-directory'
    overlay.  The cache of this package, `eln-cache', `recentf', `savehist',
    `saveplace', bookmarks and `tramp' are redirected.  Your init file itself runs
    as usual: what it writes on its own (`custom-file', packages it installs) goes
    to your live `~/.emacs.d/'.  The tested
    `font-size-beauty.el' and `font-size-beauty-diag.el' under `-PackageDir' take
    precedence on `load-path'.

    Each run waits until `(font-size-beauty-startup-applied-p)' becomes non-nil
    and no follow-up idle timer is pending, writes structured JSON (`run-N.json`),
    and exits with `kill-emacs-hook' disabled.  Run 1 also captures
    `M-x font-size-beauty-diag' into `diag-run-1.txt'.

    After all runs finish, computes medians (and min/max) for total time, all 7
    stages, startup timeline (separating idle delay from apply duration), and
    trigger reason counts, writing `report.md` and `summary.json` under
    `-OutputDir'.

.PARAMETER EmacsPath
    Path to emacs.exe (default: "emacs.exe" resolved from PATH).

.PARAMETER PackageDir
    Path to the font-size-beauty directory (default: parent of this script).

.PARAMETER InitDir
    Optional source .emacs.d directory (default: auto-resolved from Emacs).

.PARAMETER OutputDir
    Directory for isolated state, per-run JSON, `diag-run-1.txt', `summary.json',
    and `report.md'.  Defaults to `%TEMP%\fsb-timings-<label>-<timestamp>'.

.PARAMETER Label
    Optional condition label (for example "1-monitor" or "2-monitor").

.PARAMETER Runs
    Number of measured GUI Emacs startups.  Default: 5.

.PARAMETER WarmupRuns
    Number of unmeasured warm-up runs before measured runs.  Default: 0.

.PARAMETER TimeoutSeconds
    Maximum wall-clock seconds per Emacs process before forced termination.
    Default: 60.

.PARAMETER WaitApplySeconds
    Maximum seconds inside Emacs waiting for `font-size-beauty-startup-applied-p'.
    Default: 20.

.PARAMETER ColdCache
    Delete the isolated `font-size-beauty-cache.eld' before every run so all runs
    measure cold startup (without persistent cache hits).  By default the isolated
    cache is kept across runs (run 1 cold, runs 2..N warm).

.EXAMPLE
    .\scripts\measure-windows.ps1 -Label "2-monitor" -Runs 5

.EXAMPLE
    .\scripts\measure-windows.ps1 -Label "2-monitor-cold" -Runs 5 -ColdCache
#>

[CmdletBinding()]
param(
    [string]$EmacsPath = "emacs.exe",
    [string]$PackageDir = "",
    [string]$InitDir = "",
    [string]$OutputDir = "",
    [string]$Label = "",
    [ValidateRange(1, 50)]
    [int]$Runs = 5,
    [ValidateRange(0, 10)]
    [int]$WarmupRuns = 0,
    [ValidateRange(15, 600)]
    [int]$TimeoutSeconds = 60,
    [ValidateRange(5, 120)]
    [int]$WaitApplySeconds = 20,
    [switch]$ColdCache
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {
    # Ignore when stdout is not attached to a console host.
}

if ([string]::IsNullOrWhiteSpace($PackageDir)) {
    $PackageDir = Split-Path -Parent $PSScriptRoot
}
$PackageDir = (Resolve-Path $PackageDir).Path

$ProbePath = Join-Path $PackageDir "scripts\measure-apply-timings.el"
if (-not (Test-Path $ProbePath)) {
    throw "measure-apply-timings.el not found at: $ProbePath"
}
if (-not (Test-Path (Join-Path $PackageDir "font-size-beauty.el"))) {
    throw "font-size-beauty.el not found under: $PackageDir"
}

if ($TimeoutSeconds -le $WaitApplySeconds) {
    throw "-TimeoutSeconds ($TimeoutSeconds) must be larger than -WaitApplySeconds ($WaitApplySeconds)."
}

$EmacsCmd = Get-Command $EmacsPath -ErrorAction SilentlyContinue
if ($null -eq $EmacsCmd) {
    throw "Emacs executable not found: $EmacsPath. Pass -EmacsPath with full path."
}
$EmacsExe = $EmacsCmd.Source

function Get-EmacsPathArg {
    param([string]$WinPath)
    return ($WinPath -replace '\\', '/')
}

function Escape-ElispString {
    param([string]$Text)
    return ($Text -replace '\\', '\\' -replace '"', '\"')
}

function Stop-ProcessTreeSafe {
    param([System.Diagnostics.Process]$Process)
    if ($null -eq $Process) { return }
    try {
        if (-not $Process.HasExited) {
            $pidVal = $Process.Id
            try {
                & taskkill /PID $pidVal /T /F 2>&1 | Out-Null
            } catch {
                try { $Process.Kill() } catch {}
            }
        }
    } catch {}
}

function Get-Stats {
    param([double[]]$Values)
    if ($null -eq $Values -or $Values.Count -eq 0) {
        return [ordered]@{ count = 0; min = $null; median = $null; mean = $null; max = $null }
    }
    $sorted = @($Values | Sort-Object)
    $n = $sorted.Count
    if (($n % 2) -eq 1) {
        $median = [double]$sorted[[int][math]::Floor($n / 2)]
    } else {
        $median = ([double]$sorted[($n / 2) - 1] + [double]$sorted[($n / 2)]) / 2.0
    }
    $sum = 0.0
    foreach ($v in $sorted) { $sum += [double]$v }
    return [ordered]@{
        count  = $n
        min    = [math]::Round([double]$sorted[0], 2)
        median = [math]::Round($median, 2)
        mean   = [math]::Round($sum / $n, 2)
        max    = [math]::Round([double]$sorted[$n - 1], 2)
    }
}

function Format-Ms {
    param($Value)
    if ($null -eq $Value) { return "-" }
    return ([string]::Format([System.Globalization.CultureInfo]::InvariantCulture, "{0:F2}", [double]$Value))
}

function Get-OptionalProperty {
    param($Obj, [string]$Name)
    if ($null -eq $Obj) { return $null }
    $prop = $Obj.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

# Resolve real user-emacs-directory (read-only) by asking Emacs if -InitDir omitted.
if ([string]::IsNullOrWhiteSpace($InitDir)) {
    $resolvedUed = (& $EmacsExe -Q --batch --eval "(princ (expand-file-name user-emacs-directory))" 2>$null)
    if ([string]::IsNullOrWhiteSpace($resolvedUed)) {
        throw "Could not resolve user-emacs-directory from Emacs. Pass -InitDir explicitly."
    }
    $SourceInitDir = ($resolvedUed.Trim() -replace '/', '\')
} else {
    $SourceInitDir = (Resolve-Path $InitDir).Path
}
if (-not (Test-Path $SourceInitDir)) {
    throw "Source Emacs init directory not found: $SourceInitDir"
}

$SafeLabel = if ([string]::IsNullOrWhiteSpace($Label)) {
    "default"
} else {
    ($Label -replace '[^A-Za-z0-9._-]', '-')
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $Stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $OutputDir = Join-Path $env:TEMP "fsb-timings-$SafeLabel-$Stamp"
}
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
# .NET methods resolve a relative path from another directory than PowerShell.
$OutputDir = (Resolve-Path $OutputDir).Path

$OverlayDir = Join-Path $OutputDir "overlay"
$StateDir   = Join-Path $OutputDir "emacs-state"
New-Item -ItemType Directory -Force -Path $OverlayDir | Out-Null
New-Item -ItemType Directory -Force -Path $StateDir   | Out-Null

$pkgUnix    = Get-EmacsPathArg $PackageDir
$probeUnix  = Get-EmacsPathArg $ProbePath
$sourceUnix = Get-EmacsPathArg $SourceInitDir
$ovUnix     = Get-EmacsPathArg $OverlayDir
$stateUnix  = Get-EmacsPathArg $StateDir

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$earlyWrapper = ";;; -*- lexical-binding: t; -*-`n(load `"$(Escape-ElispString $probeUnix)`" nil t t)`n(fsb-measure-begin-early `"$(Escape-ElispString $sourceUnix)`")`n"
$initWrapper  = ";;; -*- lexical-binding: t; -*-`n(fsb-measure-run-init)`n"
[System.IO.File]::WriteAllText((Join-Path $OverlayDir "early-init.el"), $earlyWrapper, $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $OverlayDir "init.el"), $initWrapper, $utf8NoBom)

function Invoke-MeasureRun {
    param(
        [string]$RunName,
        [string]$JsonOut,
        [string]$DiagOut = ""
    )

    # A file of an earlier measurement must not pass for the one of this run.
    foreach ($old in @($JsonOut, $DiagOut)) {
        if ($old -and (Test-Path $old)) { Remove-Item -Force $old }
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $EmacsExe
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $false
    $psi.Arguments = "--init-directory=`"$ovUnix`""

    $psi.EnvironmentVariables["FSB_MEASURE_PACKAGE_DIR"] = $pkgUnix
    $psi.EnvironmentVariables["FSB_MEASURE_STATE_DIR"]   = $stateUnix
    $psi.EnvironmentVariables["FSB_MEASURE_COLD_CACHE"]  = $(if ($ColdCache) { "1" } else { "0" })
    $psi.EnvironmentVariables["FSB_MEASURE_WAIT_TIMEOUT"] = "$WaitApplySeconds"
    $psi.EnvironmentVariables["FSB_MEASURE_JSON_OUT"]    = (Get-EmacsPathArg $JsonOut)
    $psi.EnvironmentVariables["FSB_MEASURE_DIAG_OUT"]    = $(if ($DiagOut) { Get-EmacsPathArg $DiagOut } else { "" })

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $stdout = ""
    $stderr = ""
    $code = -1
    try {
        [void]$proc.Start()
        $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
        $stderrTask = $proc.StandardError.ReadToEndAsync()

        $exited = $proc.WaitForExit($TimeoutSeconds * 1000)
        $sw.Stop()

        if (-not $exited) {
            Stop-ProcessTreeSafe -Process $proc
            $partialOut = ""
            $partialErr = ""
            try { $partialOut = $stdoutTask.GetAwaiter().GetResult() } catch {}
            try { $partialErr = $stderrTask.GetAwaiter().GetResult() } catch {}
            throw "Emacs timed out after ${TimeoutSeconds}s (run=$RunName, outputDir=$OutputDir).`nSTDERR:`n$partialErr`nSTDOUT:`n$partialOut"
        }

        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()
        $code = $proc.ExitCode
    } finally {
        $proc.Dispose()
    }

    $data = $null
    if (Test-Path $JsonOut) {
        $data = Get-Content -Raw -Encoding UTF8 $JsonOut | ConvertFrom-Json
    }

    if ($code -ne 0) {
        $errDetail = if ($null -ne $data -and -not [string]::IsNullOrWhiteSpace($data.error)) {
            $data.error
        } else {
            $stderr.Trim()
        }
        throw "Emacs exited with code $code (run=$RunName): $errDetail`nSTDOUT:`n$stdout"
    }
    if ($null -eq $data) {
        throw "Measurement JSON was not created (run=$RunName): $JsonOut"
    }
    if (-not $data.ok -or -not $data.startup_applied) {
        throw "Measurement failed (run=$RunName): $($data.error)"
    }
    if (Get-OptionalProperty -Obj $data -Name "init_had_error") {
        Write-Warning "init.el stopped with an error (run=$RunName); the settings after it are missing."
    }
    $diagError = Get-OptionalProperty -Obj $data -Name "diag_error"
    if (-not [string]::IsNullOrWhiteSpace($diagError)) {
        Write-Warning "The diagnostics failed (run=$RunName): $diagError"
    }

    return [ordered]@{
        run_name   = $RunName
        wall_ms    = [math]::Round($sw.Elapsed.TotalMilliseconds, 1)
        data       = $data
        json_file  = $JsonOut
        diag_file  = $DiagOut
    }
}

Write-Host "=== font-size-beauty Windows apply timing measurement ==="
Write-Host "Emacs      : $EmacsExe"
Write-Host "PackageDir : $PackageDir"
Write-Host "InitDir    : $SourceInitDir "
Write-Host "OutputDir  : $OutputDir"
Write-Host "Label      : $SafeLabel  (Warmup=$WarmupRuns, Runs=$Runs, ColdCache=$([bool]$ColdCache))"
Write-Host ""

for ($w = 1; $w -le $WarmupRuns; $w++) {
    Write-Host "[warmup $w/$WarmupRuns] starting Emacs..."
    $wJson = Join-Path $OutputDir "warmup-$w.json"
    [void](Invoke-MeasureRun -RunName "warmup-$w" -JsonOut $wJson)
}

$results = @()
$diagPath = Join-Path $OutputDir "diag-run-1.txt"
for ($i = 1; $i -le $Runs; $i++) {
    Write-Host "[run $i/$Runs] starting Emacs..."
    $jsonOut = Join-Path $OutputDir "run-$i.json"
    $diagOut = if ($i -eq 1) { $diagPath } else { "" }
    $res = Invoke-MeasureRun -RunName "run-$i" -JsonOut $jsonOut -DiagOut $diagOut
    $results += $res

    $runTimings = @($res.data.timings)
    $firstTiming = if ($runTimings.Count -gt 0) { $runTimings[0] } else { $null }
    $firstMs = if ($null -ne $firstTiming) { Format-Ms $firstTiming.total_ms } else { "-" }
    $idleMs  = Format-Ms $res.data.timeline.schedule_to_first_start_ms
    $cacheExists = Get-OptionalProperty -Obj $res.data -Name "cache_at_start"
    Write-Host ("  -> monitors={0}, startup_runs={1}, idle_wait={2} ms, first_apply={3} ms, warm_cache={4}, timings_recorded={5}" -f `
        $res.data.monitor_count, $res.data.timeline.startup_runs, $idleMs, $firstMs, $cacheExists, $runTimings.Count)
}

# Verify loaded library came from PackageDir.
$firstData = $results[0].data
$loadedLib = [string]$firstData.loaded_library
$loadedFromPkg = $loadedLib.Replace('\', '/').ToLowerInvariant().StartsWith($pkgUnix.TrimEnd('/').ToLowerInvariant() + '/')

$stepKeys = @(
    "check-options",
    "apply-fonts",
    "set-height",
    "take-over",
    "rescale",
    "wide-symbols",
    "pad-targets"
)

$firstApplyTotals   = New-Object System.Collections.Generic.List[double]
$enableToSchedList  = New-Object System.Collections.Generic.List[double]
$schedToStartList   = New-Object System.Collections.Generic.List[double]
$startupRunsList    = New-Object System.Collections.Generic.List[double]
$stepValues         = [ordered]@{}
foreach ($k in $stepKeys) {
    $stepValues[$k] = New-Object System.Collections.Generic.List[double]
}
$reasonTotals = [ordered]@{}

foreach ($r in $results) {
    $tl = $r.data.timeline
    if ($null -ne $tl.enable_to_schedule_ms) { $enableToSchedList.Add([double]$tl.enable_to_schedule_ms) }
    if ($null -ne $tl.schedule_to_first_start_ms) { $schedToStartList.Add([double]$tl.schedule_to_first_start_ms) }
    $startupRunsList.Add([double]$tl.startup_runs)

    $timings = @($r.data.timings)
    if ($timings.Count -gt 0) {
        $t0 = $timings[0]
        if ($null -ne $t0.total_ms) { $firstApplyTotals.Add([double]$t0.total_ms) }
        foreach ($k in $stepKeys) {
            $v = Get-OptionalProperty -Obj $t0.steps -Name $k
            if ($null -ne $v) { $stepValues[$k].Add([double]$v) }
        }
    }
    foreach ($t in $timings) {
        $reason = if ([string]::IsNullOrWhiteSpace($t.reason)) { "unknown" } else { [string]$t.reason }
        if (-not $reasonTotals.Contains($reason)) {
            $reasonTotals[$reason] = 0
        }
        $reasonTotals[$reason] = [int]$reasonTotals[$reason] + 1
    }
}

$totalStats         = Get-Stats ($firstApplyTotals.ToArray())
$enableToSchedStats = Get-Stats ($enableToSchedList.ToArray())
$schedToStartStats  = Get-Stats ($schedToStartList.ToArray())
$startupRunsStats   = Get-Stats ($startupRunsList.ToArray())

$stepStats = [ordered]@{}
$maxStepName = ""
$maxStepMedian = -1.0
foreach ($k in $stepKeys) {
    $st = Get-Stats ($stepValues[$k].ToArray())
    $stepStats[$k] = $st
    if ($null -ne $st.median -and [double]$st.median -gt $maxStepMedian) {
        $maxStepMedian = [double]$st.median
        $maxStepName = $k
    }
}

$summaryObj = [ordered]@{
    generated_at       = (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz")
    label              = $SafeLabel
    runs               = $Runs
    warmup_runs        = $WarmupRuns
    cold_cache         = [bool]$ColdCache
    emacs_exe          = $EmacsExe
    emacs_version      = $firstData.emacs_version
    window_system      = $firstData.window_system
    loaded_library     = $loadedLib
    loaded_from_pkg    = $loadedFromPkg
    startup_delay      = (Get-OptionalProperty -Obj $firstData -Name "startup_delay")
    cache_file         = (Get-OptionalProperty -Obj $firstData -Name "cache_file")
    monitor_count      = $firstData.monitor_count
    monitors           = $firstData.monitors
    timeline_ms        = [ordered]@{
        enable_to_schedule      = $enableToSchedStats
        schedule_to_first_start = $schedToStartStats
        first_apply_total       = $totalStats
        startup_runs            = $startupRunsStats
    }
    steps_ms           = $stepStats
    slowest_step       = [ordered]@{ name = $maxStepName; median_ms = $(if ($maxStepMedian -ge 0) { $maxStepMedian } else { $null }) }
    reason_counts      = $reasonTotals
    diag_file          = $(if (Test-Path $diagPath) { $diagPath } else { $null })
}

$summaryJsonPath = Join-Path $OutputDir "summary.json"
[System.IO.File]::WriteAllText($summaryJsonPath, ($summaryObj | ConvertTo-Json -Depth 10) + "`n", $utf8NoBom)

# Build Markdown report.
$md = New-Object System.Text.StringBuilder
[void]$md.AppendLine("# font-size-beauty Apply Timing Report ($SafeLabel)")
[void]$md.AppendLine("")
[void]$md.AppendLine("- Generated: $($summaryObj.generated_at)")
[void]$md.AppendLine("- Emacs: $($firstData.emacs_version) (``$($firstData.window_system)``, ``$EmacsExe``)")
[void]$md.AppendLine("- Loaded library: ``$loadedLib`` (from PackageDir: $loadedFromPkg)")
[void]$md.AppendLine("- Startup delay: ``$($summaryObj.startup_delay)``, Cache file: ``$($summaryObj.cache_file)``")
[void]$md.AppendLine("- Monitors: $($firstData.monitor_count)")
[void]$md.AppendLine("- Runs: $Runs (Warmup: $WarmupRuns, ColdCache: $([bool]$ColdCache))")
[void]$md.AppendLine("- Diagnostics (run 1): ``$diagPath``")
[void]$md.AppendLine("")
if (-not $loadedFromPkg) {
    [void]$md.AppendLine("> WARNING: Loaded library is outside ``-PackageDir`` (``$PackageDir``). Verify your init.el load path.")
    [void]$md.AppendLine("")
}

[void]$md.AppendLine("## Startup Timeline & First Apply Total (ms)")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Metric | Median | Min | Max | Mean |")
[void]$md.AppendLine("|--------|-------:|----:|----:|-----:|")
[void]$md.AppendLine("| enable -> window-setup schedule | $(Format-Ms $enableToSchedStats.median) | $(Format-Ms $enableToSchedStats.min) | $(Format-Ms $enableToSchedStats.max) | $(Format-Ms $enableToSchedStats.mean) |")
[void]$md.AppendLine("| schedule -> first apply start (idle wait) | $(Format-Ms $schedToStartStats.median) | $(Format-Ms $schedToStartStats.min) | $(Format-Ms $schedToStartStats.max) | $(Format-Ms $schedToStartStats.mean) |")
[void]$md.AppendLine("| __First apply total__ | __$(Format-Ms $totalStats.median)__ | $(Format-Ms $totalStats.min) | $(Format-Ms $totalStats.max) | $(Format-Ms $totalStats.mean) |")
[void]$md.AppendLine("| startup_runs (count) | $(Format-Ms $startupRunsStats.median) | $(Format-Ms $startupRunsStats.min) | $(Format-Ms $startupRunsStats.max) | $(Format-Ms $startupRunsStats.mean) |")
[void]$md.AppendLine("")

[void]$md.AppendLine("## First Apply Per-Stage Breakdown (ms)")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Stage | Median | Min | Max | Mean |")
[void]$md.AppendLine("|-------|-------:|----:|----:|-----:|")
foreach ($k in $stepKeys) {
    $st = $stepStats[$k]
    [void]$md.AppendLine("| ``$k`` | $(Format-Ms $st.median) | $(Format-Ms $st.min) | $(Format-Ms $st.max) | $(Format-Ms $st.mean) |")
}
[void]$md.AppendLine("")
if ($maxStepName -ne "") {
    [void]$md.AppendLine("Slowest stage (by median): ``$maxStepName`` ($(Format-Ms $maxStepMedian) ms).")
    [void]$md.AppendLine("")
}

[void]$md.AppendLine("## Trigger Counts Across $Runs Runs")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Reason | Total Count | Avg / Run |")
[void]$md.AppendLine("|--------|------------:|----------:|")
foreach ($entry in $reasonTotals.GetEnumerator()) {
    $avg = [math]::Round(([double]$entry.Value / $Runs), 2)
    [void]$md.AppendLine("| ``$($entry.Key)`` | $($entry.Value) | $(Format-Ms $avg) |")
}
[void]$md.AppendLine("")

[void]$md.AppendLine("## Per-Run Details")
[void]$md.AppendLine("")
[void]$md.AppendLine("| Run | Monitors | Startup Runs | Idle Wait (ms) | First Apply (ms) | Reasons | Errors |")
[void]$md.AppendLine("|-----|---------:|-------------:|---------------:|-----------------:|---------|--------|")
foreach ($r in $results) {
    $timings = @($r.data.timings)
    $t0 = if ($timings.Count -gt 0) { $timings[0] } else { $null }
    $reasonsStr = ($timings | ForEach-Object { $_.reason }) -join ", "
    $errors = @($timings | Where-Object { -not [string]::IsNullOrWhiteSpace($_.error) } | ForEach-Object { $_.error })
    $errStr = if ($errors.Count -gt 0) { $errors -join "; " } else { "none" }
    [void]$md.AppendLine("| $($r.run_name) | $($r.data.monitor_count) | $($r.data.timeline.startup_runs) | $(Format-Ms $r.data.timeline.schedule_to_first_start_ms) | $(Format-Ms $(if ($null -ne $t0) { $t0.total_ms } else { $null })) | ``$reasonsStr`` | $errStr |")
}

$reportPath = Join-Path $OutputDir "report.md"
[System.IO.File]::WriteAllText($reportPath, $md.ToString(), $utf8NoBom)

Write-Host ""
Write-Host "=== Summary ($SafeLabel, $Runs runs, monitors=$($firstData.monitor_count)) ==="
Write-Host ("First apply total (median): {0} ms  (min={1}, max={2})" -f (Format-Ms $totalStats.median), (Format-Ms $totalStats.min), (Format-Ms $totalStats.max))
Write-Host ("Idle wait (median)        : {0} ms" -f (Format-Ms $schedToStartStats.median))
Write-Host ("Slowest stage (median)    : {0} ({1} ms)" -f $maxStepName, (Format-Ms $maxStepMedian))
if (-not $loadedFromPkg) {
    Write-Warning "Loaded font-size-beauty from '$loadedLib' (outside PackageDir '$PackageDir')."
}
Write-Host "Report : $reportPath"
Write-Host "Summary: $summaryJsonPath"
Write-Host "Diag   : $diagPath"
