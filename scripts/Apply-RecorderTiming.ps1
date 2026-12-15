#Requires -Version 7.4
# Attach diagnostics after the selected source stack. Only the full port has a FIFO.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Split-Path $PSScriptRoot
$targets = (Get-Content "$root/configuration/recorder.json" -Raw | ConvertFrom-Json -AsHashtable).main.timing
$inputTree = git -C $Source write-tree
$variants = @($targets.Keys | Where-Object { $targets[$_].trees.Contains($inputTree) })
if ($variants.Count -ne 1) { throw "Unexpected recorder timing input $inputTree" }
$name = $variants[0]
$entry = $targets[$name]
$patch = "$root/patches/recorder/first/compat-main/05-timing-$name.patch"
if ((Get-FileHash -LiteralPath $patch).Hash -cne $entry.sha256) { throw "Invalid timing patch $name" }
git -C $Source diff --quiet
git -C $Source apply --index --whitespace=error $patch
$tree = git -C $Source write-tree
if ($tree -cne $entry.trees[$inputTree]) { throw "Unexpected $name recorder timing result $tree" }
Write-Host "Recorder timing ($name) verified $tree"

# Keep the recorder independent of the host's one- or two-read header layout.
$packed = Get-Content "$root/configuration/packed-reads.json" -Raw | ConvertFrom-Json -AsHashtable
$steps = $packed.trees[$tree]
if ($steps.Count -ne 2) { throw "Unknown packed read input $tree" }
$i = 0
foreach ($patchName in '06-packed-reads', "07-packed-$name") {
    $file = "$root/patches/recorder/first/compat-main/$patchName.patch"
    if ((Get-FileHash -LiteralPath $file).Hash -cne $packed.hashes[$patchName]) { throw "Invalid $patchName" }
    git -C $Source apply --index --whitespace=error $file
    $actual = git -C $Source write-tree
    if ($actual -cne $steps[$i++]) { throw "Unexpected $patchName tree $actual" }
    Write-Host "$patchName verified $actual"
}
