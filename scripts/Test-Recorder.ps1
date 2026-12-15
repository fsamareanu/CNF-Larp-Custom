#Requires -Version 7.4
# Check the selected stage's actual library, without editing its source index.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Output = (Resolve-Path -LiteralPath $Output).Path
$source = Join-Path $Output 'source'
$tools = Join-Path $Output 'bin/recorder'
$crate = Join-Path $PSScriptRoot '../crates/larp-recorder'
$before = git -C $source write-tree
$vars = @(Get-ChildItem Env: | Where-Object Name -Match '^(LARP_|RECORDER_CONTRACT_CHILD$)')
Push-Location $source
try {
    foreach ($var in $vars) { Remove-Item -LiteralPath "Env:$($var.Name)" }
    & "$PSScriptRoot/Build-Recorder.ps1" -Output $Output -Test
    $target = Join-Path $Output 'test-target'
    cargo test --locked -p larp-recorder --target-dir $target
    cargo build --locked -p larp-recorder --target-dir $target
    $link = @('--edition','2024','--extern',"larp_recorder=$target/debug/liblarp_recorder.rlib",'-L',"dependency=$target/debug/deps")
    rustc @link --test "$crate/tests/host.rs" -o "$tools/host-tests.exe"
    & "$tools/host-tests.exe"
    rustc @link "$crate/examples/capture.rs" -o "$tools/capture-example.exe"
    Set-Location $Output
    $env:LARP_HANDOFF_CAPTURE = './capture/raw/handoff.csv'
    $env:LARP_HANDOFF_SECONDS = '1'
    $env:LARP_HANDOFF_DELAY_MS = '0'
    $env:LARP_RECORDER_FEATURES = 'presentation,mutexes,runnable'
    $first = $null
    foreach ($pass in 1,2) {
        $capture = & "$tools/capture-example.exe"
        $reports = Join-Path $Output 'capture/reports'
        & "$tools/recorder-inspect.exe" $capture --skip-ms 0 --output-dir $reports
        $run = Split-Path (Split-Path $capture) -Leaf
        if ($run -notmatch '^run-\d+-\d+-\d{3,4}$' -or $capture -eq $first -or
            (Split-Path $capture) -ne (Join-Path $Output "capture/raw/$run")) {
            throw "Unexpected raw capture location: $capture"
        }
        if ($null -eq $first) {
            $first = $capture
            $hash = (Get-FileHash -LiteralPath $first).Hash
        } elseif ((Get-FileHash -LiteralPath $first).Hash -ne $hash) {
            throw 'Second capture changed the first CSV'
        }
        Write-Host "Verified raw capture $capture"
        $page = @(Get-Item -LiteralPath "$reports/$run/index.html")
        if ($page.Count -ne 1 -or !(Select-String -LiteralPath $page[0].FullName -Quiet -SimpleMatch 'Capture coverage')) {
            throw 'Expected a single HTML report with capture coverage'
        }
        $dir = $page[0].DirectoryName
        $json = Get-Content -LiteralPath "$dir/report.json" -Raw | ConvertFrom-Json -AsHashtable
        if ($json.schema -cne 'larp.recorder.v1' -or $json.frames.Count -ne 3 -or
            $json.summary.intervals -ne $json.frames.Count -or $json.summary.over_35_ms -lt 1 -or
            $json.capture.counts.lockwait -ne 1 -or $json.capture.counts.lockfast -ne 1 -or
            $null -eq ($json.frames[1].mutexes | Where-Object { $_.owner.overlap_ns -gt 0 }) -or
            $json.capture.counts.returned -ne 4 -or $null -ne $json.frames[0].wait_us -or
            !(Select-String -LiteralPath "$dir/analysis-prompt.md" -Quiet -SimpleMatch $json.schema)) {
            throw 'Invalid machine-readable capture or missing analysis instructions'
        }
    }
    if ((git -C $source write-tree) -cne $before) { throw 'Recorder tests changed the source index' }
    git -C $source diff --quiet
} finally {
    foreach ($key in 'LARP_HANDOFF_CAPTURE','LARP_HANDOFF_SECONDS','LARP_HANDOFF_DELAY_MS','LARP_RECORDER_FEATURES') {
        [Environment]::SetEnvironmentVariable($key, $null)
    }
    foreach ($var in $vars) { [Environment]::SetEnvironmentVariable($var.Name, $var.Value) }
    Pop-Location
}