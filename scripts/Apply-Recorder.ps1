#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [switch]$FreshObjectUploads, [switch]$FirstSweepUploads, [switch]$RayTracingTables, [switch]$MipLock, [switch]$MipReserve, [switch]$RampSnapshot, [switch]$ComputePriming, [switch]$Baseline)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = 'f8361a1e7cbe3b96eefe4832936f0a24a248fc5b'
if ((git -C $Source write-tree) -cne $base) { throw 'Unexpected source index' }
git -C $Source diff --quiet
$files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder" -File -Filter '*.patch' | Sort-Object Name)
if ($files.Count -ne 29) { throw 'Incomplete recorder stack' }
foreach ($file in $files) {
    git -C $Source apply --index --whitespace=nowarn $file.FullName
    Write-Host "Applied $($file.Name)"
}
if ((git -C $Source write-tree) -cne $expected) { throw 'Recorder tree mismatch' }
if ($Baseline) { $ComputePriming = $true }
if ($ComputePriming) { $RampSnapshot = $true }
if ($RampSnapshot) { $MipReserve = $true }
if ($MipReserve) { $MipLock = $true }
if ($MipLock) { $RayTracingTables = $true }
if ($RayTracingTables) { $FirstSweepUploads = $true }
if ($FreshObjectUploads -or $FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/fresh-object-uploads.patch"
    $expected = '4cd8e9e8f6a0495d8367dd8d538c22cd8300fa5e'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Fresh upload tree mismatch' }
}
if ($FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/first-sweep-uploads.patch"
    $expected = '253e36a2e2534b3d127c167d7082111892524aa1'
    if ((git -C $Source write-tree) -cne $expected) { throw 'First sweep upload tree mismatch' }
}
if ($RayTracingTables) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-768/live.patch"
    $expected = '0ff84a606ce82918e64be09ec390cbdc324782d9'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Live table tree mismatch' }
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6124/live.patch"
    $expected = 'cb5af7884087f4818a03808ceb1ae8629149481b'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Shared buffer tree mismatch' }
}
if ($MipLock) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6276/mip-lock.patch"
    $expected = '0097e22a2c88ff33450e526b83a30e95a1e11e1d'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip read allocation tree mismatch' }
}
if ($MipReserve) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/mip-reserve.patch"
    $expected = 'd7097324afea0dc26f53eae72cfbd6769b9e09b6'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip reserve tree mismatch' }
}
if ($RampSnapshot) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/ramp-snapshot.patch"
    $expected = '269fa403fdf400031d8bc88469e64534df88928c'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Colour ramp snapshot tree mismatch' }
}
if ($ComputePriming) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compute-priming.patch"
    $expected = 'c5c3a495702bd719c5f7c06a540d9db63ff90b25'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Compute priming tree mismatch' }
}
if ($Baseline) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-1780/preparation.patch"
    $expected = '692379004740509b92e091519c4b6d7e8178ac2d'
    if ((git -C $Source write-tree) -cne $expected) { throw 'RT preparation tree mismatch' }
}
git -C $Source diff --quiet
Write-Host "Verified $expected"
