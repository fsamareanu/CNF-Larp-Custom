#Requires -Version 7.4
# Build the offline Rust tools independently of the renderer and donor sources.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Output, [switch]$Test)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$tools = Join-Path $Output 'bin/recorder'
[IO.Directory]::CreateDirectory($tools) | Out-Null
rustc --edition 2024 -O "$PSScriptRoot/recorder_inspect.rs" -o "$tools/recorder-inspect.exe"
if ($Test) {
    rustc --edition 2024 --test "$PSScriptRoot/recorder_inspect.rs" -o "$tools/recorder-tests.exe"
    & "$tools/recorder-tests.exe"
}