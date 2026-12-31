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

.PARAMETER EmacsPath
    Path to emacs.exe (default: "emacs.exe" resolved from PATH).

.PARAMETER Tests
    Regexp that selects the tests (default: all).

.PARAMETER ResultFile
    File for the results (default: only printed).

.PARAMETER TimeoutSeconds
    Maximum seconds for all tests before Emacs is stopped.  Default: 300.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\run-gui-tests.ps1

.EXAMPLE
    .\scripts\run-gui-tests.ps1 -Tests "gui-cells-fit" -ResultFile result.txt
#>

[CmdletBinding()]
param(
    [string]$EmacsPath = "emacs.exe",
    [string]$Tests = "",
    [string]$ResultFile = "",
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

$emacs = Get-Command $EmacsPath -ErrorAction SilentlyContinue
if ($null -eq $emacs) {
    throw "Emacs executable not found: $EmacsPath. Pass -EmacsPath with full path."
}
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("fsb-tests-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $work | Out-Null
$failed = $true
try {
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
        Write-Host "ERROR Emacs did not finish in $TimeoutSeconds seconds"
    }
    if (Test-Path $result) {
        $lines = @(Get-Content -Encoding UTF8 $result)
        $lines | Write-Output
        if ($ResultFile) { $lines | Set-Content -Encoding UTF8 $ResultFile }
        $passed = @($lines | Where-Object { $_ -clike "PASSED*" }).Count
        $skipped = @($lines | Where-Object { $_ -clike "SKIPPED*" }).Count
        $bad = @($lines | Where-Object { $_ -cmatch "^(FAILED|ERROR)" }).Count
        $failed = ($bad -gt 0) -or ($passed -eq 0)
        Write-Host "$passed passed, $bad failed, $skipped skipped"
        if ($skipped -gt 0) { Write-Warning "$skipped tests skipped (missing fonts?)" }
    } else {
        Write-Host "ERROR no result; last progress:"
        if (Test-Path "$result.progress") { Get-Content -Encoding UTF8 -Tail 3 "$result.progress" | Write-Host }
    }
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
if ($failed) { exit 1 }
