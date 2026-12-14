#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [switch]$FreshObjectUploads, [switch]$FirstSweepUploads, [switch]$RayTracingTables, [switch]$MipLock, [switch]$MipReserve, [switch]$RampSnapshot)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = '10ce9000a286280f45e9f6a414801d01dd3ad505'
if ((git -C $Source write-tree) -cne $base) { throw 'Unexpected source index' }
git -C $Source diff --quiet
$files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder" -File -Filter '*.patch' | Sort-Object Name)
if ($files.Count -ne 28) { throw 'Incomplete recorder stack' }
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
    $expected = '76aec7fcdaa416398f225c4663fd95f4b1507df5'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Fresh upload tree mismatch' }
}
if ($FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/first-sweep-uploads.patch"
    $expected = 'd0630b1527382a1610fbd84f4292b5dd0a39b38f'
    if ((git -C $Source write-tree) -cne $expected) { throw 'First sweep upload tree mismatch' }
}
if ($RayTracingTables) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-768/live.patch"
    $expected = '6bf92339b2b4211c9186ae3c035279d52ff604e1'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Live table tree mismatch' }
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6124/live.patch"
    $expected = '4223f62b22c991b345541c3f9ba5c501a1c603f9'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Shared buffer tree mismatch' }
}
if ($MipLock) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6276/mip-lock.patch"
    $expected = 'fe6555793988315ee45a7dda471264ec4f7ea73f'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip read allocation tree mismatch' }
}
if ($MipReserve) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/mip-reserve.patch"
    $expected = 'ebf7b8ac1a7b393d824f5ea14cdf0cdfe66c6c92'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip reserve tree mismatch' }
}
if ($RampSnapshot) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/ramp-snapshot.patch"
    $expected = '142a77c816cf0c47be3954516d0cb444781cd554'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Colour ramp snapshot tree mismatch' }
}
git -C $Source diff --quiet
Write-Host "Verified $expected"
