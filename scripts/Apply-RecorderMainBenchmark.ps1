param(
    [Parameter(Mandatory)][string]$Source,
    [switch]$NeighborControl,
    [switch]$SparseControl,
    [switch]$MeshControl,
    [switch]$LargeReads,
    [switch]$RetryControl,
    [switch]$UploadControl,
    [switch]$ShapeControl,
    [switch]$PrimeControl,
    [switch]$MaterialControl,
    [switch]$SchedulerControl,
    [switch]$MeshHistoryControl,
    [switch]$SpanPairControl,
    [switch]$WakeControl,
    [switch]$IndexOnly
)
# Use a disposable checkout. Verification uses a separate index and never writes source files.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$recipe = Get-Content "$root/configuration/recorder-main.json" -Raw | ConvertFrom-Json
$baseline = Get-Content "$root/configuration/production.json" -Raw | ConvertFrom-Json
$series = $baseline.'recorder-main-neighbors'
if ($LargeReads -and ($NeighborControl -or $SparseControl -or $MeshControl)) {
    throw "The large-read experiment requires the complete benchmark stack."
}
$mode = if ($IndexOnly) { '--cached' } else { '--index' }
if ($IndexOnly -and !$env:GIT_INDEX_FILE) { throw 'Provide a private GIT_INDEX_FILE for verification.' }

function Confirm-SourceTree([string]$Expected) {
    $tree = git -C $Source write-tree
    if ($LASTEXITCODE -or $tree -cne $Expected) { throw "Expected $Expected, found $tree" }
}

function Add-VerifiedPatch([string]$Path, [string]$Hash) {
    $file = Join-Path $root $Path
    if ((Get-FileHash -LiteralPath $file).Hash -ne $Hash) { throw "Unexpected hash for $Path" }
    git -C $Source apply $mode --whitespace=error $file
    if ($LASTEXITCODE) { throw "Could not apply $Path" }
}

$base = git -C $Source rev-parse "$($recipe.vanilla)^{tree}"
if ($LASTEXITCODE) { throw 'Missing upstream revision' }
Confirm-SourceTree $base
foreach ($name in 'patch','dispatchPatch','rtPatch','pendingPatch','executePatch','texturePatch','rtManifestPatch') {
    $prefix = $name -replace 'Patch$', ''
    $treeKey = switch ($name) {
        'patch' { 'integrationTree' }
        'rtManifestPatch' { 'tree' }
        default { "${prefix}Tree" }
    }
    Add-VerifiedPatch "patches/$($recipe.$name).patch" $recipe."${prefix}Sha256"
    Confirm-SourceTree $recipe.$treeKey
}
foreach ($step in $series.control) {
    Add-VerifiedPatch $step.path $step.sha256
    Confirm-SourceTree $step.tree
}
Add-VerifiedPatch $series.path $series.sha256
Confirm-SourceTree $series.tree
if (!$NeighborControl) {
    $series = $baseline.'recorder-main-sparse'
    Add-VerifiedPatch $series.path $series.sha256
    Confirm-SourceTree $series.tree
    $series = $series.manifest
    Add-VerifiedPatch $series.path $series.sha256
    Confirm-SourceTree $series.tree
    if (!$SparseControl) {
        $series = $baseline.'recorder-main-mesh'
        Add-VerifiedPatch $series.path $series.sha256
        Confirm-SourceTree $series.tree
    }
}
if (!$NeighborControl -and !$SparseControl -and !$MeshControl) {
    $series = $baseline.'recorder-main-words'
    # The archived upstream patch is provenance only. Replay the complete bridge once.
    if ((Get-FileHash -LiteralPath (Join-Path $root $series.original)).Hash -ne $series.originalSha256) {
        throw 'Unexpected single-table source archive'
    }
    foreach ($step in $series.control) {
        Add-VerifiedPatch $step.path $step.sha256
        Confirm-SourceTree $step.tree
    }
    Add-VerifiedPatch $series.path $series.sha256
    Confirm-SourceTree $series.tree
}
if ($LargeReads) {
    $series = $baseline.'recorder-main-large-reads'
    Add-VerifiedPatch $series.path $series.sha256
    Confirm-SourceTree $series.tree
}
# The large-read experiment and historical controls have distinct pinned trees.
if (!$NeighborControl -and !$SparseControl -and !$MeshControl -and !$LargeReads) {
    $retry = $baseline.'recorder-main-retry'
    $steps = @($retry.control)
    if (!$RetryControl) { $steps += $retry.fix }
    if (!$RetryControl -and !$UploadControl) {
        $lookup = $baseline.'recorder-main-upload-lookup'
        if ((Get-FileHash -LiteralPath (Join-Path $root $lookup.original)).Hash -ne $lookup.originalSha256) {
            throw 'Unexpected upload lookup source archive'
        }
        $steps += $lookup.steps
        if (!$ShapeControl) { $steps += $baseline.'recorder-main-shape' }
    }
    if (!$RetryControl -and !$UploadControl -and !$ShapeControl -and !$PrimeControl) {
        $steps += $baseline.'recorder-main-graphics-prime'
        if (!$MaterialControl) {
            $material = $baseline.'recorder-main-material'
            if ((Get-FileHash -LiteralPath (Join-Path $root $material.original)).Hash -ne $material.originalSha256) {
                throw 'Unexpected material constants source archive'
            }
            $steps += $material
            if (!$SchedulerControl) {
                $steps += $baseline.'recorder-main-scheduler'
                if (!$MeshHistoryControl) {
                    $steps += $baseline.'recorder-main-mesh-history'
                    if (!$SpanPairControl) {
                        $steps += $baseline.'recorder-main-inline-span-pair'
                        if (!$WakeControl) { $steps += $baseline.'recorder-main-wake-anchor' }
                    }
                }
            }
        }
    }
    foreach ($step in $steps) {
        Add-VerifiedPatch $step.path $step.sha256
        Confirm-SourceTree $step.tree
        $series = $step
    }
}
Write-Output "RecorderMain benchmark tree $($series.tree)"
