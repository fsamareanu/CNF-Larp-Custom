#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$SourceRoot,
    [string]$GameRoot = 'D:\Games\Grand Theft Auto VI\CNF-Larp',
    [ValidatePattern('^\d{8}-\d{6}-\d{3}-[0-9a-f]{12}$')][string]$SnapshotId,
    [switch]$Rollback
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (-not $PSBoundParameters.ContainsKey('SourceRoot')) {
    $SourceRoot = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'build'
}
. (Join-Path $PSScriptRoot '../resolver/BuildLog.ps1')
. (Join-Path $PSScriptRoot '../resolver/RuntimeDeployment.ps1')
if (-not $LarpBuildLogWorker) {
    Invoke-LarpBuildLogging -ScriptPath $PSCommandPath -Parameters $PSBoundParameters -SourceRoot $SourceRoot
    return
}

function Read-SnapshotGit {
    $result = Invoke-LarpLoggedCommand git (@('-C', $SourceRoot) + $args)
    if ($LASTEXITCODE -ne 0) { throw "Could not read snapshot metadata: git $args" }
    $result
}

$SourceRoot = (Resolve-Path -LiteralPath $SourceRoot).ProviderPath
$GameRoot = (Resolve-Path -LiteralPath $GameRoot).ProviderPath
Assert-LarpPhysicalPath $SourceRoot
Assert-LarpClosed

if ($Rollback) {
    if ($SnapshotId) { throw 'Rollback selects the latest completed deployment for the specified installation.' }
    $lock = Open-LarpDeploymentLock $GameRoot
    try {
        Enter-LarpBuildStage 'Verify rollback receipt and current installation'
        $backups = Join-Path $GameRoot 'backups'
        Assert-LarpPhysicalPath $backups
        $latest = Get-ChildItem -LiteralPath $backups -Directory | Where-Object {
            -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'deployment.json') -PathType Leaf)
        } | Sort-Object Name -Descending | Select-Object -First 1
        if ($latest) {
            $receiptPath = Join-Path $latest.FullName 'deployment.json'
            $backup = $latest.FullName
        } else {
            $legacy = Join-Path $SourceRoot 'target\larp-deployments\legacy-deployment.json'
            if (-not (Test-Path -LiteralPath $legacy -PathType Leaf)) { throw 'No verified deployment receipt exists for this installation.' }
            Assert-LarpPhysicalPath $legacy
            $legacyRecord = Get-Content -LiteralPath $legacy -Raw | ConvertFrom-Json
            if ($legacyRecord.backup_name -notmatch '^\d{8}-\d{6}-\d{3}-[0-9a-f]{7}$') { throw 'Invalid legacy backup name.' }
            $receiptPath = $legacy
            $backup = Join-Path $backups $legacyRecord.backup_name
        }
        Assert-LarpPhysicalPath $receiptPath
        $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
        if ($receipt.schema_version -ne 1 -or $receipt.operation -cne 'deploy' -or $receipt.game_root -ine $GameRoot -or
            $receipt.snapshot_id -notmatch '^\d{8}-\d{6}-\d{3}-[0-9a-f]{12}$') {
            throw 'The latest receipt is inapplicable or the deployment has already been rolled back.'
        }
        if ($receipt.attempt_id -match '^\d{8}-\d{6}-\d{3}$') { Write-Host "Pinned build attempt $($receipt.attempt_id) : rollback" }
        Assert-LarpArtifactInventory (Get-LarpArtifactInventory (Join-Path $GameRoot 'bin\larp.exe') (Join-Path $GameRoot 'bin\shader-replace')) $receipt.installed $GameRoot
        Invoke-LarpRuntimeSwap -GameRoot $GameRoot -Exe (Join-Path $backup 'larp.exe') -Shaders (Join-Path $backup 'shader-replace') `
            -Expected $receipt.previous -SnapshotId $receipt.snapshot_id -Operation rollback -RestoredFrom $backup -AttemptId $receipt.attempt_id
    } finally { $lock.Dispose() }
    return
}

Enter-LarpBuildStage 'Verify published build snapshot'
$remote = 'https://github.com/fsamareanu/CNF-Larp-Custom.git'
$suffix = if ($SnapshotId) { $SnapshotId } else { '*' }
$refs = @{}
foreach ($line in (Read-SnapshotGit ls-remote --exit-code --refs $remote "refs/heads/snapshots/build/$suffix" "refs/heads/snapshots/source/$suffix")) {
    $commit, $ref = $line -split '\s+', 2
    $refs[$ref] = $commit
}
$buildPrefix = 'refs/heads/snapshots/build/'
$candidates = @($refs.Keys | Where-Object { $_ -like "$buildPrefix*" } | Sort-Object -Descending)
$manifest = $null
foreach ($metadataRef in $candidates) {
    $id = $metadataRef.Substring($buildPrefix.Length)
    if ($id -notmatch '^\d{8}-\d{6}-\d{3}-[0-9a-f]{12}$') { continue }
    $sourceRef = "refs/heads/snapshots/source/$id"
    if (-not $refs.ContainsKey($sourceRef)) { throw "Published snapshot $id is missing its source ref." }
    $metadata = $refs[$metadataRef]
    $candidate = ((Read-SnapshotGit show "$($metadata):build.lock.json") -join "`n") | ConvertFrom-Json
    if ($candidate.schema_version -notin @(1,2) -or $candidate.snapshot_id -cne $id -or $candidate.status -cne 'BUILT' -or
        $candidate.source.ref -cne $sourceRef -or $refs[$sourceRef] -cne $candidate.source.commit -or
        (Read-SnapshotGit rev-parse "$metadata^") -cne $candidate.source.commit -or
        (Read-SnapshotGit rev-parse "$($candidate.source.commit)^{tree}") -cne $candidate.source.tree) {
        throw "Invalid published source and build snapshot pairing: $id."
    }
    if ($candidate.build.tests_ran -and ($candidate.schema_version -eq 1 -or $candidate.validation.status -ceq 'PASSED')) {
        $manifest = $candidate
        break
    }
}
if (-not $manifest) { throw 'No published validated build was found.' }
$attemptId = $manifest.attempt_id
if (-not $attemptId) {
    $attemptPath = Join-Path $SourceRoot '.git\larp-build-attempt.json'
    if (Test-Path -LiteralPath $attemptPath -PathType Leaf) {
        $attempt = Get-Content -LiteralPath $attemptPath -Raw | ConvertFrom-Json
        if ($attempt.main -ceq $manifest.upstream.commit -and
            (($attempt.prs | ForEach-Object { "$($_.number)=$($_.commit)" }) -join ',') -ceq
            (($manifest.pull_requests | ForEach-Object { "$($_.number)=$($_.commit)" }) -join ',')) { $attemptId = $attempt.id }
    }
}
if ($attemptId -match '^\d{8}-\d{6}-\d{3}$') { Write-Host "Pinned build attempt $attemptId : deployment" }
$target = Join-Path $SourceRoot 'target'
$retained = Join-Path $target "larp-snapshots\$($manifest.snapshot_id)\artifacts"
$exe = Join-Path $retained 'larp.exe'
$shaders = Join-Path $retained 'shader-replace'
if ($manifest.schema_version -eq 1 -and -not (Test-Path -LiteralPath $retained)) {
    $exe = Join-Path $target 'larp-deploy\larp.exe'
    $shaders = Join-Path $target 'shader-replace'
}
$lock = Open-LarpDeploymentLock $GameRoot
try {
    Invoke-LarpRuntimeSwap -GameRoot $GameRoot -Exe $exe -Shaders $shaders -Expected $manifest.outputs `
        -SnapshotId $manifest.snapshot_id -AttemptId $attemptId
} finally { $lock.Dispose() }
