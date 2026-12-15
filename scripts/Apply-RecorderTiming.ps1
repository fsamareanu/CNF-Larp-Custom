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
