#Requires -Version 7.4
# Called after the recorder series. A checkpoint never replaces a clean acceptance replay.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Output,
    [string]$ResumeFrom,
    [ValidateSet('RecorderDilihPreview','RecorderDilihPerformance','RecorderDilihThanontos')][string]$Series
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Split-Path $PSScriptRoot
$stack = Get-Content "$root/configuration/dilih-main.json" -Raw | ConvertFrom-Json
$inputTree = git -C $Source write-tree
if ($inputTree -cne $stack.inputTree) { throw 'DILIH input mismatch' }
$entries = @($stack.patches)
if ($Series -in 'RecorderDilihPerformance','RecorderDilihThanontos') {
    $perf = Get-Content "$root/configuration/production-main.json" -Raw | ConvertFrom-Json
    if ($entries[-1].tree -cne $perf.inputTree) { throw 'Performance input mismatch' }
    if ($Series -eq 'RecorderDilihThanontos') {
        # Production patch bytes stay unchanged, but each resulting tree includes the translator.
        $translator = Get-Content "$root/configuration/thanontos.json" -Raw | ConvertFrom-Json
        if ($translator.inputTree -cne $perf.inputTree -or $translator.production.Count -ne $perf.patches.Count) {
            throw 'Thanontos inputs differ from the verified performance series'
        }
        $entries += $translator.patches
        for ($i = 0; $i -lt $perf.patches.Count; $i++) {
            if ($translator.production[$i].key -cne $perf.patches[$i].key) { throw "Port order changed at $i" }
            $perf.patches[$i].tree = $translator.production[$i].tree
        }
    }
    $entries += $perf.patches
}

# Compare every predecessor, including patch bytes. Import only a known Git
# tree into the fresh checkout. Never copy an old working directory or index.
$receipt = Join-Path $Output 'ports.txt'
$previous = @()
if ($ResumeFrom) {
    $previous = @(Get-Content -LiteralPath "$ResumeFrom/ports.txt")
}
$prefix = 0
$lines = for ($i = 0; $i -lt $entries.Count; $i++) {
    $port = $entries[$i]
    $path = if ($port.name) { "$($port.name).patch" } else { "prod/$($port.path)" }
    $file = Join-Path "$root/patches" $path
    $hash = (Get-FileHash -LiteralPath $file).Hash
    if ($hash -cne $port.sha256 -or $port.tree -cnotmatch '^[0-9a-f]{40}$') { throw "Invalid port $path" }
    $line = "$inputTree $hash $($port.tree) $path"
    if ($i -eq $prefix -and $i -lt $previous.Count -and $previous[$i] -ceq $line) { $prefix++ }
    [pscustomobject]@{ File = $file; Name = $path; Line = $line; Tree = $port.tree }
    $inputTree = $port.tree
}
if ($prefix) {
    $tree = $lines[$prefix - 1].Tree
    $prior = (Resolve-Path -LiteralPath "$ResumeFrom/source").Path
    git -C $Source fetch --no-tags --no-write-fetch-head $prior $tree
    git -C $Source read-tree -m -u $tree
    if ((git -C $Source write-tree) -cne $tree) { throw 'Checkpoint tree mismatch' }
    $lines[0..($prefix - 1)].Line | Set-Content -LiteralPath $receipt
    Write-Host "Reused $prefix verified ports at $tree"
}
for ($i = $prefix; $i -lt $lines.Count; $i++) {
    $port = $lines[$i]
    git -C $Source apply --index --whitespace=error $port.File
    if ((git -C $Source write-tree) -cne $port.Tree) { throw "Tree mismatch at $($port.Name)" }
    Add-Content -LiteralPath $receipt -Value $port.Line
    Write-Host "$($port.Name) verified $($port.Tree)"
}
