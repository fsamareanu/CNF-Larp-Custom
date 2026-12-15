#Requires -Version 7.4
# Internal stage of Test-Stack. Use Cargo's artifacts, never a wildcard matching an older binary.
[CmdletBinding()]
param([string]$Folder, [string]$Output, [string[]]$Filter, [System.Collections.IDictionary]$Record)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$cases = Get-Content "$PSScriptRoot/../configuration/hardware-tests.json" -Raw | ConvertFrom-Json -AsHashtable
if ($Filter) {
    foreach ($name in $Filter) {
        if ($name -cnotin $cases.test) { throw "No hardware case for $name" }
    }
    $cases = @($cases | Where-Object { $_.test -cin $Filter })
}
$bins = @{}
$Record.binaries = @{}
$Record.command = @('test','--workspace','--locked','--release','--no-run','--message-format=json-render-diagnostics')
$argsForCargo = $Record.command
cargo @argsForCargo | ForEach-Object {
    $message = $_ | ConvertFrom-Json
    if ($message.reason -eq 'compiler-artifact' -and $message.profile.test -and $message.executable) {
        $name = $message.target.name
        if ($name -in $cases.target) {
            if ($bins.ContainsKey($name)) { throw "Ambiguous test target $name" }
            $bins[$name] = $message.executable
            $Record.binaries[$name] = (Get-FileHash -LiteralPath $message.executable).Hash
        }
    }
}

# Each test gets a fresh process. Flags and device caches cannot cross cases.
$Record.results = @()
foreach ($case in $cases) {
    $n = $Record.results.Count + 1
    Set-TestEnvironment "hardware-$n" 0
    if ($case.flags) {
        foreach ($item in $case.flags.GetEnumerator()) {
            if ($item.Key -cnotmatch '^LARP_[A-Z0-9_]+$' -or $item.Value -cnotmatch '^(1|2|8|off|cvv|verify)$') {
                throw "Unexpected test flag $($item.Key)"
            }
            [Environment]::SetEnvironmentVariable($item.Key, $item.Value)
        }
    }
    if ($case.live) { $env:LARP_LIVE_FILE = Join-Path $env:TEMP 'test.env' }
    if ($case.shader) {
        if ($case.shader -notmatch '^(heap-\d+/)?[0-9a-f]{16}\.compute\.dxil$') { throw 'Invalid test shader path' }
        $env:LARP_RAY_TILES_DXIL = (Resolve-Path -LiteralPath "$Output/bin/shader-replace/$($case.shader)").Path
    }
    $exe = $bins[$case.target]
    if (!$exe) { throw "Missing target $($case.target)" }
    $path = "$Folder/hardware-$n.log"
    $PSNativeCommandUseErrorActionPreference = $false
    & $exe --exact $case.test --ignored --nocapture *> $path
    $rc = $LASTEXITCODE
    $PSNativeCommandUseErrorActionPreference = $true
    $text = Get-Content $path -Raw
    $ok = $rc -eq 0 -and $text -match 'test result: ok\. 1 passed;' -and $text -notmatch '(?im)^\s*skipped:'
    $Record.results += @{ case = $n; test = $case.test; passed = $ok; exitCode = $rc }
    if (!$ok) { $Record.failures += $case.test }
    if ($rc -lt 0 -or $text -match 'DXGI_ERROR_DEVICE_(HUNG|RESET|REMOVED)|0x887a000[567]|GPU crash') {
        $Record.status = 'device or process fault'
        throw "Stopped at $path. Inspect the device and process failure before continuing."
    }
}
if (!$Record.results.Count -or $Record.failures) {
    $Record.status = 'hardware checks incomplete'
    throw "Inspect hardware test logs in $Folder"
}
Write-Host "Verified $($Record.results.Count) isolated hardware cases."
