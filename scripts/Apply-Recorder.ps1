#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [switch]$FreshObjectUploads, [switch]$FirstSweepUploads, [switch]$RayTracingTables, [switch]$MipLock, [switch]$MipReserve, [switch]$RampSnapshot)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = '4d40e81f8937c6d44b8252d09a862b326e607731'
if ((git -C $Source write-tree) -cne $base) { throw 'Unexpected source index' }
git -C $Source diff --quiet
$files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder" -File -Filter '*.patch' | Sort-Object Name)
if ($files.Count -ne 27) { throw 'Incomplete recorder stack' }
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
    $expected = 'bc88dba54967ed07c67b3f89d76e3b28798055fa'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Fresh upload tree mismatch' }
}
if ($FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/first-sweep-uploads.patch"
    $expected = 'a77ad4c4c900add8fbcd036dac86698994df643c'
    if ((git -C $Source write-tree) -cne $expected) { throw 'First sweep upload tree mismatch' }
}
if ($RayTracingTables) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-768/live.patch"
    $expected = '6aba7212dff517283092b261527a04402a648cd1'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Live table tree mismatch' }
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6124/live.patch"
    $expected = '6381eef1db2d62066ddfc37a800f2b3c19bbf3e4'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Shared buffer tree mismatch' }
}
if ($MipLock) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6276/mip-lock.patch"
    $expected = '6260f1a8f876891c74ec6647e86c6b4370d96767'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip read allocation tree mismatch' }
}
if ($MipReserve) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/mip-reserve.patch"
    $expected = '33c39d8580f0fbf9a9727102c07f467b8e44a137'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip reserve tree mismatch' }
}
if ($RampSnapshot) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/ramp-snapshot.patch"
    $expected = '79fab180bd8539f1c48bde9cd118aa90e76b47ab'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Colour ramp snapshot tree mismatch' }
}
git -C $Source diff --quiet
Write-Host "Verified $expected"
