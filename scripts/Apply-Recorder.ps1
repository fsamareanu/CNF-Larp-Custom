#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [switch]$FreshObjectUploads, [switch]$FirstSweepUploads, [switch]$RayTracingTables, [switch]$MipLock, [switch]$MipReserve, [switch]$RampSnapshot)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = '08c2c9ca82d176c3c0348f36b459bcfd39e4d006'
if ((git -C $Source write-tree) -cne $base) { throw 'Unexpected source index' }
git -C $Source diff --quiet
$files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder" -File -Filter '*.patch' | Sort-Object Name)
if ($files.Count -ne 25) { throw 'Incomplete recorder stack' }
foreach ($file in $files) {
    git -C $Source apply --index --whitespace=nowarn $file.FullName
    Write-Host "Applied $($file.Name)"
}
if ((git -C $Source write-tree) -cne $expected) { throw 'Recorder tree mismatch' }
if ($RampSnapshot) { $MipReserve = $true }
if ($MipReserve) { $MipLock = $true }
if ($MipLock) { $RayTracingTables = $true }
if ($RayTracingTables) { $FirstSweepUploads = $true }
if ($FreshObjectUploads -or $FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/fresh-object-uploads.patch"
    $expected = 'e3f1becbd4776a8b5975eef0fee5b366dbd30ef7'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Fresh upload tree mismatch' }
}
if ($FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/first-sweep-uploads.patch"
    $expected = '4d95526ae52ac8366f41fb4bd39ea997586716ed'
    if ((git -C $Source write-tree) -cne $expected) { throw 'First sweep upload tree mismatch' }
}
if ($RayTracingTables) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-768/live.patch"
    $expected = 'ae297332a9f13a85f52a22464f7b76482a6744a9'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Live table tree mismatch' }
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6124/live.patch"
    $expected = '95034b53babde50c527cba0a11c37ce41e6c0110'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Shared buffer tree mismatch' }
}
if ($MipLock) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6276/mip-lock.patch"
    $expected = 'e485af59d0a35d45cadf1ee55032939c5ff612cb'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip read allocation tree mismatch' }
}
if ($MipReserve) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/mip-reserve.patch"
    $expected = '29ca178afce24163a4aa2cf531d1b8440bb30b33'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip reserve tree mismatch' }
}
if ($RampSnapshot) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/ramp-snapshot.patch"
    $expected = '1abe0c37e8c7a98ef882eee2749e0bb70c2b315e'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Colour ramp snapshot tree mismatch' }
}
git -C $Source diff --quiet
Write-Host "Verified $expected"
