#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [switch]$FreshObjectUploads, [switch]$FirstSweepUploads, [switch]$RayTracingTables)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = '5ec07f8db4eebb1f01fccf9d8a498da171a82189'
if ((git -C $Source write-tree) -cne $base) { throw 'Unexpected source index' }
git -C $Source diff --quiet
$files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder" -File -Filter '*.patch' | Sort-Object Name)
if ($files.Count -ne 22) { throw 'Incomplete recorder stack' }
foreach ($file in $files) {
    git -C $Source apply --index --whitespace=nowarn $file.FullName
    Write-Host "Applied $($file.Name)"
}
if ((git -C $Source write-tree) -cne $expected) { throw 'Recorder tree mismatch' }
if ($RayTracingTables) { $FirstSweepUploads = $true }
if ($FreshObjectUploads -or $FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/fresh-object-uploads.patch"
    $expected = '304aae926e97e47ddd568c0816420652657f0beb'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Fresh upload tree mismatch' }
}
if ($FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/first-sweep-uploads.patch"
    $expected = '9043e44fab79170fea7efed8720b7dbc3f8d6111'
    if ((git -C $Source write-tree) -cne $expected) { throw 'First sweep upload tree mismatch' }
}
if ($RayTracingTables) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-768/live.patch"
    $expected = '4d4e576451452db3865a52b3595d7cd46232c1e2'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Live table tree mismatch' }
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6124/live.patch"
    $expected = 'c3accab2b3eac14881445766cca716e4551362ec'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Shared buffer tree mismatch' }
}
git -C $Source diff --quiet
Write-Host "Verified $expected"
