#Requires -Version 5.1
[CmdletBinding()]
param([string]$SourceRoot, [string]$CheckpointPath)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$scriptPath = (Get-Item -LiteralPath $PSCommandPath).FullName
$repoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $scriptPath))
$defaultCheckpoint = 'configuration/larp-1.3.0-4-source.json'
if (-not $CheckpointPath) { $CheckpointPath = $defaultCheckpoint }
if ($CheckpointPath -cnotmatch '^configuration/(?:[\w.-]+/)*[\w.-]+\.json$' -or
    $CheckpointPath -match '(?:^|/)\.\.?(?:/|$)') {
    throw 'CheckpointPath must be a repository-relative JSON path under configuration/.'
}
if (-not $SourceRoot) {
    $directory = if ($CheckpointPath -ceq $defaultCheckpoint) { 'source-1.3.0-4-v131-runtime-refresh-replay' }
    else { 'replay-' + [IO.Path]::GetFileNameWithoutExtension($CheckpointPath) }
    $SourceRoot = Join-Path $repoRoot (Join-Path 'build' $directory)
}
$source = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourceRoot)
. (Join-Path $repoRoot 'scripts/resolver/BuildLog.ps1')
if (-not $LarpBuildLogWorker) {
    Invoke-LarpBuildLogging -ScriptPath $scriptPath -Parameters @{ SourceRoot = $source; CheckpointPath = $CheckpointPath } -SourceRoot $source
    return
}

function Invoke-ReplayGit {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $output = Invoke-LarpLoggedCommand git (@('-C', $source) + $Arguments) -CaptureOutput
    if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments -join ' ')" }
    $output
}

$attempt = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff')
Write-Host "Pinned build attempt $attempt"
Enter-LarpBuildStage 'Verify the minimal source checkpoint and patch hashes'
$checkpoint = Get-Content -LiteralPath (Join-Path $repoRoot $CheckpointPath) -Raw | ConvertFrom-Json
$remote = $null
if ($checkpoint.schema -ne 1 -or $checkpoint.branch -cnotmatch '^[\w./-]+$' -or
    -not [uri]::TryCreate([string]$checkpoint.upstream_repository, [UriKind]::Absolute, [ref]$remote) -or
    $remote.Scheme -cne 'https' -or -not $remote.Host -or $remote.UserInfo -or $remote.Query -or $remote.Fragment -or
    $checkpoint.upstream_ref -cnotmatch '^refs/heads/[\w./-]+$' -or
    $checkpoint.upstream -cnotmatch '^[0-9a-f]{40}$' -or $checkpoint.source_tree -cnotmatch '^[0-9a-f]{40}$' -or
    -not $checkpoint.patches.Count -or $checkpoint.patches[-1].tree -cne $checkpoint.source_tree) {
    throw "Invalid minimal source checkpoint: $CheckpointPath"
}
$ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($port in $checkpoint.patches) {
    if ($port.id -cnotmatch '^[\w.-]+$' -or -not $ids.Add($port.id) -or
        $port.patch -cnotmatch '^patches/(?:[\w.-]+/)*[\w.-]+\.patch$' -or
        $port.patch -match '(?:^|/)\.\.?(?:/|$)' -or $port.tree -cnotmatch '^[0-9a-f]{40}$' -or
        $port.sha256 -cnotmatch '^[0-9A-F]{64}$' -or
        (Get-FileHash -LiteralPath (Join-Path $repoRoot $port.patch)).Hash -cne $port.sha256) {
        throw "Invalid compatibility patch: $($port.id)"
    }
}
Write-Host "[LARP summary context] Upstream $($checkpoint.upstream). Retained ports: $($checkpoint.patches.id -join ', ')."

if (Test-Path -LiteralPath (Join-Path $source '.git')) {
    Enter-LarpBuildStage 'Verify an existing minimal source replay'
    $status = Invoke-ReplayGit @('status', '--porcelain')
    $tree = Invoke-ReplayGit @('rev-parse', 'HEAD^{tree}')
    $parents = Invoke-ReplayGit @('show', '-s', '--format=%P', 'HEAD')
    if ($status -or $tree -cne $checkpoint.source_tree -or $parents -cne $checkpoint.upstream) {
        throw 'Existing checkout differs from the checkpoint. Choose an empty SourceRoot.'
    }
} else {
    if ((Test-Path -LiteralPath $source) -and @(Get-ChildItem -LiteralPath $source -Force).Count) {
        throw 'SourceRoot must be empty.'
    }
    Enter-LarpBuildStage "Check out pinned upstream $($checkpoint.upstream_ref)"
    [void][IO.Directory]::CreateDirectory($source)
    [void](Invoke-ReplayGit @('init'))
    [void](Invoke-ReplayGit @('config', 'core.autocrlf', 'false'))
    [void](Invoke-ReplayGit @('fetch', '--depth=1', '--no-tags', $checkpoint.upstream_repository, $checkpoint.upstream))
    [void](Invoke-ReplayGit @('switch', '--detach', $checkpoint.upstream))

    foreach ($port in $checkpoint.patches) {
        Enter-LarpBuildStage "Apply $($port.id)"
        $patch = Join-Path $repoRoot $port.patch
        [void](Invoke-ReplayGit @('apply', '--index', '--whitespace=nowarn', '--', $patch))
        if ((Invoke-ReplayGit @('write-tree')) -cne $port.tree) { throw "Unexpected tree after $($port.id)." }
    }
    Enter-LarpBuildStage 'Verify and record the minimal source tree'
    if ((Invoke-ReplayGit @('write-tree')) -cne $checkpoint.source_tree) { throw 'Final tree differs from the checkpoint.' }
    [void](Invoke-ReplayGit @(
        '-c', 'user.name=LARP Custom Updater', '-c', 'user.email=larp-custom@localhost',
        'commit', '--no-gpg-sign', '-m', "Apply the LARP $($checkpoint.branch) pinned integrations"
    ))
}

$sourceCommit = Invoke-ReplayGit @('rev-parse', 'HEAD')
Write-Host "[LARP summary context] Source commit $sourceCommit. Source tree $($checkpoint.source_tree)."
Write-Host "Verified minimal source at $source"
