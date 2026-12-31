<#
.SYNOPSIS
    Run the tests of font-size-beauty in a graphical Emacs on Windows.

.DESCRIPTION
    The counterpart of run-gui-tests.sh.  The tests use only fonts of the base
    installation of Windows 11, so none has to be installed.  Windows 10 lacks
    Cascadia Code and Cascadia Mono; their tests are skipped there.  An Emacs
    window opens while the tests run; leave it alone, because they measure what
    it shows.

    `HOME' is an empty temporary directory during the run, so your configuration
    is neither read nor changed.  The exit code is 1 when a test fails or none
    passes.

    The log goes to dist\logs\run-gui-tests_<yyyymmdd_hhmmss>.log, and a copy
    to dist\logs\run-gui-tests_latest.log (-LogDir changes the folder).  The
    log is UTF-8.  Its first and last lines start with `#' (command, times,
    Windows and Emacs versions, exit code); each test has a line
    `RESULT<TAB>test<TAB>PASS|FAIL|SKIP<TAB>finding'.  User names and folders
    are replaced with %USERPROFILE% and %TEMP%.

.PARAMETER EmacsPath
    Path to emacs.exe (default: "emacs.exe" resolved from PATH).

.PARAMETER Tests
    Regexp that selects the tests (default: all).

.PARAMETER ResultFile
    File for the raw results of the tests (default: none).

.PARAMETER LogDir
    Folder of the log (default: dist\logs in the repository).

.PARAMETER Tag
    Short name of this machine in the log, such as win1 (default: win).  The
    log never holds the real name of the machine.

.PARAMETER TimeoutSeconds
    Maximum seconds for all tests before Emacs is stopped.  Default: 300.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\run-gui-tests.ps1

.EXAMPLE
    .\scripts\run-gui-tests.ps1 -Tests "gui-cells-fit" -Tag win1
#>

[CmdletBinding()]
param(
    [string]$EmacsPath = "emacs.exe",
    [string]$Tests = "",
    [string]$ResultFile = "",
    [string]$LogDir = "",
    [string]$Tag = "win",
    [ValidateRange(10, 3600)]
    [int]$TimeoutSeconds = 300
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {
    # Ignore when stdout is not attached to a console host.
}

function Get-Jst {
    [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(9))
}

# Replace the places that name the user: the log is not meant to hold them.
function Hide-Personal([string]$text) {
    foreach ($pair in @(
            @($env:USERPROFILE, "%USERPROFILE%"),
            @([System.IO.Path]::GetTempPath().TrimEnd('\', '/'), "%TEMP%"))) {
        if ($pair[0]) {
            $text = $text.Replace($pair[0], $pair[1])
            $text = $text.Replace($pair[0].Replace('\', '/'), $pair[1])
        }
    }
    return $text
}

$repo = Split-Path -Parent $PSScriptRoot
if (-not $LogDir) { $LogDir = Join-Path (Join-Path $repo "dist") "logs" }
$started = Get-Jst
$stamp = $started.ToString("yyyyMMdd_HHmmss")
$log = New-Object System.Collections.Generic.List[string]
$log.Add("# command: scripts\run-gui-tests.ps1 -Tag $Tag" +
    $(if ($Tests) { " -Tests $Tests" } else { "" }))
$log.Add("# started: " + $started.ToString("yyyy-MM-ddTHH:mm:sszzz"))
$log.Add("# machine: $Tag")
$log.Add("# windows: " + [Environment]::OSVersion.Version.ToString())

$exitCode = 1
$work = $null
try {
    $emacs = Get-Command $EmacsPath -ErrorAction SilentlyContinue
    if ($null -eq $emacs) {
        throw "Emacs executable not found: $EmacsPath. Pass -EmacsPath with full path."
    }
    $item = Get-Item $emacs.Source
    $built = ([DateTimeOffset]$item.LastWriteTime).ToOffset([TimeSpan]::FromHours(9)).ToString("yyyy-MM-ddTHH:mm:sszzz")
    $version = [string]$item.VersionInfo.ProductVersion
    $log.Add(("# emacs: $version $built").Replace(":  ", ": "))
    $work = Join-Path ([System.IO.Path]::GetTempPath()) ("fsb-tests-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $work | Out-Null
    $result = Join-Path $work "result.txt"
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $emacs.Source
    $info.Arguments = "-Q -l `"$(Join-Path $PSScriptRoot 'run-gui-tests.el')`""
    $info.UseShellExecute = $false
    $info.EnvironmentVariables["HOME"] = $work
    $info.EnvironmentVariables["FONT_SIZE_BEAUTY_RESULT"] = $result.Replace('\', '/')
    if ($Tests) { $info.EnvironmentVariables["FONT_SIZE_BEAUTY_TESTS"] = $Tests }

    $process = [System.Diagnostics.Process]::Start($info)
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        $process.Kill()
        $process.WaitForExit()
        $message = "Emacs did not finish in $TimeoutSeconds seconds"
        Write-Host "ERROR $message"
        $log.Add("RESULT`trun`tFAIL`t$message")
    }
    if (Test-Path $result) {
        $lines = @(Get-Content -Encoding UTF8 $result)
        $lines | Write-Output
        if ($ResultFile) { $lines | Set-Content -Encoding UTF8 $ResultFile }
        $passed = 0
        $skipped = 0
        $bad = 0
        foreach ($line in $lines) {
            if ($line -cmatch "^(PASSED|SKIPPED|FAILED)\s+(\S+)\s?(.*)$") {
                $name = $Matches[2] -replace "^font-size-beauty-test-", ""
                $finding = Hide-Personal $Matches[3]
                if ($Matches[1] -ceq "PASSED") {
                    $passed++
                    $log.Add("RESULT`t$name`tPASS`t")
                } elseif ($Matches[1] -ceq "SKIPPED") {
                    $skipped++
                    $log.Add("RESULT`t$name`tSKIP`tmissing font or other condition")
                } else {
                    $bad++
                    $log.Add("RESULT`t$name`tFAIL`t$finding")
                }
            } elseif ($line -cmatch "^ERROR") {
                $bad++
                $log.Add("RESULT`trun`tFAIL`t" + (Hide-Personal $line))
            }
        }
        Write-Host "$passed passed, $bad failed, $skipped skipped"
        if ($skipped -gt 0) { Write-Warning "$skipped tests skipped (missing fonts?)" }
        if ($passed -eq 0) {
            $log.Add("RESULT`trun`tFAIL`tno test passed")
        }
        if (($bad -eq 0) -and ($passed -gt 0)) { $exitCode = 0 }
    } else {
        Write-Host "ERROR no result; last progress:"
        $log.Add("RESULT`trun`tFAIL`tno result file")
        if (Test-Path "$result.progress") {
            $tail = @(Get-Content -Encoding UTF8 -Tail 3 "$result.progress")
            $tail | Write-Host
            foreach ($line in $tail) { $log.Add("# progress: " + (Hide-Personal $line)) }
        }
    }
} catch {
    $message = Hide-Personal ([string]$_.Exception.Message)
    Write-Host "ERROR $message"
    $log.Add("RESULT`trun`tFAIL`t$message")
} finally {
    if ($work) { Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue }
    $log.Add("# finished: " + (Get-Jst).ToString("yyyy-MM-ddTHH:mm:sszzz"))
    $log.Add("# exit: $exitCode")
    try {
        New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
        $text = ($log -join "`r`n") + "`r`n"
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $file = Join-Path $LogDir "run-gui-tests_$stamp.log"
        [System.IO.File]::WriteAllText($file, $text, $utf8)
        [System.IO.File]::WriteAllText((Join-Path $LogDir "run-gui-tests_latest.log"), $text, $utf8)
        Write-Host ("Log: " + (Hide-Personal $file))
    } catch {
        Write-Warning ("The log was not written: " + (Hide-Personal ([string]$_.Exception.Message)))
    }
}
exit $exitCode
