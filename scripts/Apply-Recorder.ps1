#Requires -Version 7.4
# Apply only to a fresh, isolated SourceOnly build. Never alter an installed copy.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$base = '17ed4c1d53f6e6154d10b5fa9620f57eafe24336'
$expected = 'd6969c0f2e39685bc51bf43f9817a869775c6524'
if ((git -C $Source write-tree) -cne $base) { throw 'Unexpected source index' }
git -C $Source diff --quiet
$files = @(Get-ChildItem "$PSScriptRoot/../patches/recorder" -File -Filter '*.patch' | Sort-Object Name)
if ($files.Count -ne 17) { throw 'Incomplete recorder stack' }
foreach ($file in $files) {
    git -C $Source apply --index --whitespace=nowarn $file.FullName
    Write-Host "Applied $($file.Name)"
}
if ((git -C $Source write-tree) -cne $expected) { throw 'Recorder tree mismatch' }
git -C $Source diff --quiet
Write-Host "Verified $expected"
