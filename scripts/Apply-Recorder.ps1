#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [switch]$FreshObjectUploads, [switch]$FirstSweepUploads, [switch]$RayTracingTables, [switch]$MipLock, [switch]$MipReserve)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = '498c160fbcaa2bd4a5fad32f01e570f8b1303f79'
if ((git -C $Source write-tree) -cne $base) { throw 'Unexpected source index' }
git -C $Source diff --quiet
$files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder" -File -Filter '*.patch' | Sort-Object Name)
if ($files.Count -ne 24) { throw 'Incomplete recorder stack' }
foreach ($file in $files) {
    git -C $Source apply --index --whitespace=nowarn $file.FullName
    Write-Host "Applied $($file.Name)"
}
if ((git -C $Source write-tree) -cne $expected) { throw 'Recorder tree mismatch' }
if ($MipReserve) { $MipLock = $true }
if ($MipLock) { $RayTracingTables = $true }
if ($RayTracingTables) { $FirstSweepUploads = $true }
if ($FreshObjectUploads -or $FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/fresh-object-uploads.patch"
    $expected = 'ed075b42a25dc606d68f4ec4b988ce2e67704e53'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Fresh upload tree mismatch' }
}
if ($FirstSweepUploads) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/first-sweep-uploads.patch"
    $expected = '8409c81c603b623f3e5b7afdcf7f17911d7c3cae'
    if ((git -C $Source write-tree) -cne $expected) { throw 'First sweep upload tree mismatch' }
}
if ($RayTracingTables) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-768/live.patch"
    $expected = '548a00bd0b95ecaad7c22d260beb0190b4aa08b2'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Live table tree mismatch' }
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6124/live.patch"
    $expected = '90c57c3eb3131d9d8608a206b79d9e81961d110b'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Shared buffer tree mismatch' }
}
if ($MipLock) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/compat-pr-6276/mip-lock.patch"
    $expected = 'eec96666dc69e1799e3d22df4918b4bb104558ee'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip read allocation tree mismatch' }
}
if ($MipReserve) {
    git -C $Source apply --index "$PSScriptRoot/../patches/experiments/mip-reserve.patch"
    $expected = '846f2aa344d2b36e8aed6b1549905fa46a59c447'
    if ((git -C $Source write-tree) -cne $expected) { throw 'Mip reserve tree mismatch' }
}
git -C $Source diff --quiet
Write-Host "Verified $expected"
