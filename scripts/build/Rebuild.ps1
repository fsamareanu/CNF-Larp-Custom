#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
    [string]$SourceRoot = (Join-Path $RepoRoot 'build'),
    [string]$GameRoot,
    [switch]$RunTests,
    [switch]$Resume,
    [switch]$PinnedPerformancePorts,
    [switch]$Latest,
    [switch]$AuditOnly,
    [switch]$PerformanceDiscoveryOnly,
    [string]$AuditReview,
    [string]$FrozenInputs,
    [ValidatePattern('^[0-9a-f]{40}$')][string]$ExpectedSourceTree,
    [switch]$BuildOnly,
    [switch]$PatchOnly,
    [switch]$SkipPrecompile,
    [ValidateRange(1,64)][int]$PrecompileJobs = 8
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $RepoRoot 'scripts/resolver/BuildLog.ps1')
if (-not $LarpBuildLogWorker) {
    Invoke-LarpBuildLogging -ScriptPath $PSCommandPath -Parameters $PSBoundParameters -SourceRoot $SourceRoot -Resume:$Resume
    return
}
if ($PerformanceDiscoveryOnly) {
    if ($Resume -or $Latest -or $AuditOnly -or $AuditReview -or $FrozenInputs -or $PatchOnly -or $BuildOnly -or $RunTests -or $PinnedPerformancePorts) {
        throw 'Use -PerformanceDiscoveryOnly separately from rebuild options.'
    }
    . (Join-Path $RepoRoot 'scripts/resolver/PerformanceDiscovery.ps1')
    Write-LarpPerformanceDiscovery (Join-Path $RepoRoot 'configuration/performance-candidates.json')
    return
}
Enter-LarpBuildStage 'Update custom repository'
$repo = 'https://github.com/fsamareanu/CNF-Larp-Custom.git'
function Run-Git {
    $capture = 'get-url' -in $args -or 'status' -in $args -or '--show-current' -in $args
    Invoke-LarpLoggedCommand git $args -CaptureOutput:$capture
    if ($LASTEXITCODE -ne 0) { throw "git failed (exit $LASTEXITCODE): $args" }
}
if (-not (Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) { throw 'Git is required.' }
if ($Resume -and $Latest) { throw 'Choose -Resume or -Latest, not both.' }
if ($PatchOnly -and $BuildOnly) { throw 'Choose either -PatchOnly or -BuildOnly.' }
if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot '.git'))) {
    if ((Test-Path -LiteralPath $RepoRoot) -and @(Get-ChildItem -LiteralPath $RepoRoot -Force).Count -gt 0) {
        throw "Refusing to overwrite existing non-Git directory $RepoRoot."
    }
    Run-Git clone --branch main --single-branch $repo $RepoRoot
} else {
    $origin = Run-Git -C $RepoRoot remote get-url origin
    if ($origin -notin @($repo, 'https://github.com/fsamareanu/CNF-Larp-Custom', 'git@github.com:fsamareanu/CNF-Larp-Custom.git')) {
        throw "Unexpected origin in $RepoRoot : $origin"
    }
    if (Run-Git -C $RepoRoot status --porcelain --untracked-files=no) {
        throw "Tracked local modifications exist in $RepoRoot. Refusing to overwrite them."
    }
    $branch = Run-Git -C $RepoRoot branch --show-current
    if ($branch -cnotin @('main', 'larp-rr', '1.3.0-1') -and -not ($PinnedPerformancePorts -and $branch -ceq 'codex/performance-audit-20261209')) {
        throw "Unexpected updater branch in $RepoRoot : $branch"
    }
    try { Run-Git -C $RepoRoot pull --ff-only origin $branch }
    catch {
        $pullError = $_
        # A reachable remote with a rejected fast-forward is not an outage.
        & git -C $RepoRoot ls-remote --exit-code origin "refs/heads/$branch" | Out-Null
        if ($LASTEXITCODE -eq 0) { throw $pullError }
        if (Run-Git -C $RepoRoot status --porcelain --untracked-files=no) { throw $pullError }
        Write-Warning 'Custom remote unavailable; retaining the clean local updater and pinned inputs.'
        if (-not $FrozenInputs -and -not $Resume) { $FrozenInputs = Join-Path $RepoRoot 'configuration/frozen-inputs.json' }
    }
}
$script = Join-Path $RepoRoot 'scripts/build/Update-Larp-Custom-DLSS-RR.ps1'
if (-not (Test-Path -LiteralPath $script -PathType Leaf)) { throw "Missing updater: $script" }
$opts = @{ SourceRoot = $SourceRoot }
if ($PSBoundParameters.ContainsKey('GameRoot')) { $opts.GameRoot = $GameRoot }
if ($RunTests) { $opts.RunTests = $true }
if ($Resume) { $opts.Resume = $true }
if ($PinnedPerformancePorts) { $opts.PinnedPerformancePorts = $true }
if ($Latest) { $opts.Latest = $true }
if ($AuditOnly) { $opts.AuditOnly = $true }
if ($AuditReview) { $opts.AuditReview = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($AuditReview) }
if ($FrozenInputs) { $opts.FrozenInputs = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($FrozenInputs) }
if ($ExpectedSourceTree) { $opts.ExpectedSourceTree = $ExpectedSourceTree }
if ($BuildOnly) { $opts.BuildOnly = $true }
if ($PatchOnly) { $opts.PatchOnly = $true }
if ($SkipPrecompile) { $opts.SkipPrecompile = $true }
$opts.PrecompileJobs = $PrecompileJobs
& $script @opts
