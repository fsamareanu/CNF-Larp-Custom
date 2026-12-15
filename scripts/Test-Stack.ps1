#Requires -Version 7.4
# Run from a dedicated source replay. Each invocation keeps its own evidence.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Output,
    [Parameter(Mandatory)][string]$IsolationRoot,
    [ValidateSet('Check','Focused','Release','Hardware')][string]$Stage = 'Focused',
    [string[]]$Package,
    [string[]]$Filter,
    [string]$RetryFrom,
    [ValidateRange(1,64)][int]$Threads = [Math]::Min(8, [Environment]::ProcessorCount)
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Output = (Resolve-Path -LiteralPath $Output).Path
$source = (Resolve-Path -LiteralPath "$Output/source").Path
$IsolationRoot = [IO.Path]::GetFullPath($IsolationRoot, $PWD.Path)
$latest = Join-Path $Output 'validation'
$id = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [guid]::NewGuid().ToString('N')
$folder = Join-Path $latest $id
if ($RetryFrom) {
    if ($Stage -notin 'Focused','Hardware' -or $Filter) { throw 'Retry only a focused or hardware failure without another filter.' }
    $previous = Get-Content -LiteralPath $RetryFrom -Raw | ConvertFrom-Json
    if (($previous.stage -eq 'Hardware') -ne ($Stage -eq 'Hardware')) { throw 'Choose the matching retry stage.' }
    $Filter = @($previous.failures | Where-Object { $_ } | Sort-Object -Unique)
    if (!$Filter) { throw 'No named failed tests. Inspect the build or process log.' }
}
if ($Stage -eq 'Focused' -and !$Package -and !$Filter) { throw 'Choose a package or test filter.' }
if (($Stage -in 'Release','Hardware' -and $Package) -or ($Stage -in 'Check','Release' -and $Filter)) {
    throw 'Release always runs the full workspace. Check accepts packages only. Hardware uses its own inventory.'
}
foreach ($path in $Output,$IsolationRoot) {
    $volume = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))
    if ($volume.Name -like 'D:*' -and $volume.AvailableFreeSpace -lt 730GB) { throw 'Reserve 700 GiB plus build space.' }
}
if ($IsolationRoot.StartsWith($source, [StringComparison]::OrdinalIgnoreCase)) { throw 'Use an isolated directory outside the source.' }
$names = @('TEMP','TMP','CARGO_TARGET_DIR','RUSTFLAGS','CARGO_ENCODED_RUSTFLAGS','CARGO_BUILD_TARGET',
           'RUSTUP_TOOLCHAIN','CFLAGS_x86_64_pc_windows_msvc')
$names += @(Get-ChildItem Env: | Where-Object Name -Match '^(LARP_|CARGO_PROFILE_|CARGO_TARGET_.*_RUSTFLAGS)' | Select-Object -ExpandProperty Name)
$saved = @{}
function Set-TestEnvironment([string]$Case, [int]$Mode) {
    foreach ($var in Get-ChildItem Env:LARP_*) { Remove-Item -LiteralPath "Env:$($var.Name)" }
    $dir = Join-Path $IsolationRoot "$id/$Case"
    $env:TEMP = $env:TMP = $dir
    $env:LARP_CACHE_DIR = "$dir/cache"
    $env:LARP_PIPELINE_CACHE_DIR = "$dir/pipeline"
    $env:LARP_DATA_DIR = "$dir/data"
    $env:LARP_SUBMIT_AHEAD = "$Mode"
    foreach ($path in $env:LARP_CACHE_DIR,$env:LARP_PIPELINE_CACHE_DIR,$env:LARP_DATA_DIR) {
        [void][IO.Directory]::CreateDirectory($path)
    }
}
function Assert-TestSource {
    git diff --quiet
    if (git ls-files --others --exclude-standard) { throw 'Untracked source. Stage intended inputs in the isolated replay.' }
    if ((git write-tree) -cne $tree) { throw 'Source changed during validation.' }
}
Push-Location $source
try {
    foreach ($name in $names) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        if (Test-Path -LiteralPath "Env:$name") { Remove-Item -LiteralPath "Env:$name" }
    }
    $env:CARGO_TARGET_DIR = Join-Path $Output 'target'
    if (Test-Path 'crates/larp-hle/src/modules/dstorage/inflate.rs') { $env:CFLAGS_x86_64_pc_windows_msvc = '/std:c11' }
    $tree = git write-tree
    Assert-TestSource
    [void](New-Item -ItemType Directory -Path $folder)
    Write-Host "Validation evidence in $folder"
    $packages = if ($Package) { foreach ($pkg in $Package) { '-p'; $pkg } } else { '--workspace' }
    $modes = if ($Stage -eq 'Release') { 0; 1 } else { 0 }
    foreach ($mode in $modes) {
        Set-TestEnvironment "mode-$mode" $mode
        $record = [ordered]@{
            tree = $tree; lock = (Get-FileHash Cargo.lock).Hash; compiler = (rustc -Vv) -join ' '
            cargo = (cargo -V); stage = $Stage; submission = $mode; threads = $Threads
            packages = @($packages); filter = @($Filter | Where-Object { $_ }); cflags = $env:CFLAGS_x86_64_pc_windows_msvc
            script = (Get-FileHash $PSCommandPath).Hash; startedUtc = [datetime]::UtcNow
            status = 'incomplete'; failures = @()
        }
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $log = "$folder/mode-$mode.log"
        try {
            if ($Stage -eq 'Hardware') {
                $record.inventory = (Get-FileHash "$PSScriptRoot/../configuration/hardware-tests.json").Hash
                $record.runner = (Get-FileHash "$PSScriptRoot/Test-Hardware.ps1").Hash
                & "$PSScriptRoot/Test-Hardware.ps1" -Folder $folder -Output $Output -Filter $Filter -Record $record
            } else {
                $opts = if ($Stage -eq 'Check') {
                    'check'; '--locked'; $packages
                } else {
                    'test'; '--locked'; '--no-fail-fast'; $packages
                    if ($Stage -eq 'Release') { '--release' }
                    '--'; "--test-threads=$Threads"
                    if ($RetryFrom) { '--exact' }
                    if ($Filter) { $Filter }
                }
                $record.command = @($opts)
                $PSNativeCommandUseErrorActionPreference = $false
                cargo @opts 2>&1 | Tee-Object -FilePath $log
                $record.exitCode = $LASTEXITCODE
                $PSNativeCommandUseErrorActionPreference = $true
                $record.failures = @(Select-String -Path $log -Pattern '^test (.+) \.\.\. FAILED$' |
                    ForEach-Object { $_.Matches[0].Groups[1].Value })
                if ($record.exitCode -ne 0) {
                    $record.status = if ($record.failures) { 'test failure' } else { 'build or process failure' }
                    throw "Validation failed. See $log"
                }
                if ($Stage -ne 'Check') {
                    $passed = @(Select-String -Path $log -Pattern '^test (.+) \.\.\. ok$' |
                        ForEach-Object { $_.Matches[0].Groups[1].Value })
                    if (!$passed) { throw 'No tests executed.' }
                    foreach ($requested in $Filter) {
                        if (!($passed | Where-Object { if ($RetryFrom) { $_ -ceq $requested } else { $_.Contains($requested) } })) {
                            throw "No test passed for $requested"
                        }
                    }
                }
            }
            Assert-TestSource
            $record.status = 'passed'
        } finally {
            $record.seconds = $timer.Elapsed.TotalSeconds
            $record | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "$folder/mode-$mode.json"
        }
    }
} finally {
    foreach ($var in Get-ChildItem Env:LARP_*) { Remove-Item -LiteralPath "Env:$($var.Name)" }
    foreach ($entry in $saved.GetEnumerator()) {
        if ($null -ne $entry.Value) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value) }
        elseif (Test-Path -LiteralPath "Env:$($entry.Key)") { Remove-Item -LiteralPath "Env:$($entry.Key)" }
    }
    Pop-Location
}
