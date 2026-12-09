#Requires -Version 5.1
. (Join-Path $PSScriptRoot '../resolver/BuildSummary.ps1')
function Save-LarpBuildSnapshot {
    param(
        [string]$RepoRoot, [string]$SourceRoot, [string]$SourceCommit,
        [string]$UpstreamCommit, [int[]]$OriginalPrs, [int[]]$PerformancePrs,
        [string[]]$DilihCommits, [string]$Fork205Head, [hashtable]$ExtraForkPrs,
        [string[]]$ExtraForkCommits, [string]$Target, [string[]]$CargoArguments,
        [string]$BuiltExe, [string]$BuiltShaders, [string]$AttemptId, $Validation, $IntegrationAudit,
        $Previous, [hashtable]$SummaryEvidence = @{}, [string]$DlssRr, $PinnedPerformancePorts, $SourceCheckpoint
    )
    $remote = 'https://github.com/fsamareanu/CNF-Larp-Custom.git'
    $updaterRoot = $RepoRoot
    $updaterCommit = (Invoke-Checked git @('-C', $updaterRoot, 'rev-parse', 'HEAD')).Trim()
    $tree = (Invoke-Checked git @('-C', $SourceRoot, 'rev-parse', "$SourceCommit^{tree}")).Trim()
    $id = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff') + '-' + $SourceCommit.Substring(0, 12)
    $sourceRef = "refs/heads/snapshots/source/$id"
    $metadataRef = "refs/heads/snapshots/build/$id"
    $prHeads = if ($SourceCheckpoint) {
        if ($SourceCheckpoint.source_commit -cne $SourceCommit -or $SourceCheckpoint.source_tree -cne $tree -or
            $SourceCheckpoint.upstream -cne $UpstreamCommit -or $SourceCheckpoint.previous_source -cne $Previous.source.commit -or
            $SourceCheckpoint.previous_validated_snapshot -cne $Previous.snapshot_id) {
            throw 'Source checkpoint does not match the validated source and previous snapshot.'
        }
        $removed = @{}
        foreach ($pr in $SourceCheckpoint.upstream_pr_removals) {
            $baseline = @($Previous.pull_requests | Where-Object number -eq $pr.number)
            if ($baseline.Count -ne 1 -or $baseline[0].commit -cne $pr.previous -or $removed.ContainsKey([int]$pr.number)) {
                throw "Invalid checkpoint PR removal for #$($pr.number)."
            }
            $removed[[int]$pr.number] = $true
        }
        $updates = @{}
        foreach ($pr in $SourceCheckpoint.upstream_pr_updates) {
            $baseline = @($Previous.pull_requests | Where-Object number -eq $pr.number)
            if ($baseline.Count -ne 1 -or $baseline[0].commit -cne $pr.previous -or
                $pr.head -cnotmatch '^[0-9a-f]{40}$' -or $updates.ContainsKey([int]$pr.number) -or $removed.ContainsKey([int]$pr.number)) {
                throw "Invalid checkpoint PR revision for #$($pr.number)."
            }
            $updates[[int]$pr.number] = $pr.head
        }
        foreach ($pr in $Previous.pull_requests) {
            if ($removed.ContainsKey([int]$pr.number)) { continue }
            $head = if ($updates.ContainsKey([int]$pr.number)) { $updates[[int]$pr.number] } else { $pr.commit }
            [ordered]@{ number = $pr.number; commit = $head; phase = $pr.phase }
        }
        $added = @{}
        foreach ($pr in $SourceCheckpoint.upstream_pr_additions) {
            if ($pr.number -le 0 -or $pr.number -in $Previous.pull_requests.number -or
                $added.ContainsKey([int]$pr.number) -or $pr.head -cnotmatch '^[0-9a-f]{40}$') {
                throw "Invalid new checkpoint PR revision for #$($pr.number)."
            }
            $added[[int]$pr.number] = $true
            [ordered]@{ number = $pr.number; commit = $pr.head; phase = 'performance' }
        }
    } else {
        foreach ($number in ($OriginalPrs + $PerformancePrs)) {
            [ordered]@{ number = $number; commit = (Invoke-Checked git @('-C', $SourceRoot, 'rev-parse', "refs/remotes/origin/pr/$number")).Trim(); phase = $(if ($number -in $OriginalPrs) { 'original' } else { 'performance' }) }
        }
    }
    $forkPrHeads = @(
        [ordered]@{ number = 205; commit = $Fork205Head }
        foreach ($number in @(197, 108)) { [ordered]@{ number = $number; commit = $ExtraForkPrs[$number] } }
    )
    $inputPaths = @(Invoke-Checked git @('-C',$updaterRoot,'ls-files','--','scripts','patches','configuration','samples',
        'docs/Environment-Variables.md','docs/Runtime-Configuration.md'))
    $inputs = @(foreach ($path in $inputPaths) {
        [ordered]@{ path = $path; sha256 = (Get-FileHash -LiteralPath (Join-Path $updaterRoot $path) -Algorithm SHA256).Hash }
    })
    if ($Validation.status -cne 'PASSED') { throw 'A validated regression result is required before publishing.' }
    $outputs = Get-LarpArtifactInventory $BuiltExe $BuiltShaders
    if (-not $DlssRr) { $DlssRr = '5e7292bb73a159731933d811bf557787719bd534' }
    $applicationOrder = @('original PRs')
    if ($DlssRr -ceq '5e7292bb73a159731933d811bf557787719bd534') { $applicationOrder += 'DLSS RR' }
    $applicationOrder += @('DILIH commits', 'DILIH PR205', 'HDR10 PQ', 'PR197', 'PR108', '9621280', 'performance PRs')
    if ('bf0388970f091445d31107907a134f4e604d4e3f' -cin $ExtraForkCommits) {
        $applicationOrder += 'approved DILIH 1.2.3 ports'
    }
    if ('ccc884247e53dfd8da05744179a3b740f9712802' -cin $ExtraForkCommits) {
        $applicationOrder += 'approved DILIH 1.2.4 DirectStorage and heap ports'
    }
    if (@($IntegrationAudit.integrations | Where-Object { $_.id -ceq 'present-wait-433' -and $_.action -ne 'retire' }).Count) {
        $applicationOrder += 'approved #433 present wait'
    }
    if (2016 -in $PerformancePrs -and 'ccc884247e53dfd8da05744179a3b740f9712802' -cin $ExtraForkCommits) {
        $applicationOrder += 'shader translation cache #2016'
    }
    if ($DlssRr -ceq 'fd57ece24c0cdc07cedf6851964406d573a682c2') { $applicationOrder += 'Rickestrickster enhanced DLSS RR' }
    if ($SourceCheckpoint) {
        if ($DlssRr -cne $SourceCheckpoint.ray_reconstruction.head) { throw 'Ray Reconstruction pin differs from the source checkpoint.' }
        $applicationOrder = @('previous validated source stack', 'ordered source checkpoint commits')
    }
    $manifest = [ordered]@{
        schema_version = 2
        snapshot_id = $id
        created_utc = [DateTime]::UtcNow.ToString('o')
        status = 'BUILT'
        attempt_id = $AttemptId
        validation = $Validation
        audit_status = if ($IntegrationAudit) { $IntegrationAudit.status } else { 'HISTORICAL_UNREVIEWED' }
        integration_audit = $IntegrationAudit
        updater = [ordered]@{ repository = $remote; commit = $updaterCommit; inputs = $inputs }
        upstream = [ordered]@{ repository = 'https://github.com/larpcity/larp.git'; commit = $UpstreamCommit }
        pull_requests = @($prHeads)
        fork = [ordered]@{
            repository = 'https://github.com/RicerBoy/DropItLikeItsHot.git'
            dlss_rr = $DlssRr
            dlss_rr_repository = if ($SourceCheckpoint -or $DlssRr -ceq 'fd57ece24c0cdc07cedf6851964406d573a682c2') { 'https://github.com/rickestrickster/larp.git' } else { 'https://github.com/RicerBoy/DropItLikeItsHot.git' }
            commits = $DilihCommits
            pull_requests = $forkPrHeads
            extra_commits = $ExtraForkCommits
            application_order = $applicationOrder
        }
        source = [ordered]@{ commit = $SourceCommit; tree = $tree; ref = $sourceRef }
        build = [ordered]@{
            target = $Target
            cargo_arguments = $CargoArguments
            tests_ran = $true
            rustc = ((Invoke-Checked rustc @('-Vv')) -join [Environment]::NewLine)
            cargo = ((Invoke-Checked cargo @('-V')) -join [Environment]::NewLine)
            cargo_lock_sha256 = (Get-FileHash -LiteralPath (Join-Path $SourceRoot 'Cargo.lock') -Algorithm SHA256).Hash
            windows_version = [Environment]::OSVersion.VersionString
        }
        outputs = $outputs
    }
    if ($PinnedPerformancePorts) { $manifest.pinned_performance_ports = $PinnedPerformancePorts }
    if ($SourceCheckpoint) { $manifest.source_checkpoint = $SourceCheckpoint }
    $localDir = Join-Path $SourceRoot "target\larp-snapshots\$id"
    New-Item -ItemType Directory -Path $localDir -Force | Out-Null
    $artifacts = Join-Path $localDir 'artifacts'
    New-Item -ItemType Directory -Path $artifacts | Out-Null
    $retainedExe = Join-Path $artifacts 'larp.exe'
    $retainedShaders = Join-Path $artifacts 'shader-replace'
    Copy-Item -LiteralPath $BuiltExe -Destination $retainedExe
    Copy-Item -LiteralPath $BuiltShaders -Destination $retainedShaders -Recurse
    Assert-LarpArtifactInventory (Get-LarpArtifactInventory $retainedExe $retainedShaders) $outputs $artifacts
    $manifestPath = Join-Path $localDir 'build.lock.json'
    $summaryPath = Join-Path $localDir 'build-summary.txt'
    $SummaryEvidence.executable_size = (Get-Item -LiteralPath $retainedExe).Length
    $SummaryEvidence.duration = if ($env:LARP_RUN_STARTED_UTC) {
        "$([DateTimeOffset]::UtcNow - [DateTimeOffset]::Parse($env:LARP_RUN_STARTED_UTC)) through artifact validation"
    } else { 'See compilation and test durations below.' }
    $baseline = $UpstreamCommit
    if ($Previous.source.commit) {
        Invoke-LarpLoggedCommand git @('-C',$SourceRoot,'cat-file','-e',"$($Previous.source.commit)^{commit}")
        if ($LASTEXITCODE -eq 0) { $baseline = $Previous.source.commit }
    }
    $base = "$baseline..$SourceCommit"
    $SummaryEvidence.adaptations = @(Invoke-Checked git @('-C',$SourceRoot,'log','--first-parent','--format=%h %s',$base))
    if ($Previous.updater.commit) {
        Invoke-LarpLoggedCommand git @('-C',$updaterRoot,'cat-file','-e',"$($Previous.updater.commit)^{commit}")
        if ($LASTEXITCODE -eq 0) {
            $SummaryEvidence.adaptations += 'Updater and resolver changes:'
            $SummaryEvidence.adaptations += @(Invoke-Checked git @('-C',$updaterRoot,'log','--format=%h %s',
                "$($Previous.updater.commit)..$updaterCommit",'--','scripts','patches','configuration','migration/resolver','migration/patches','migration/ports','migration/Update-Larp-Custom-DLSS-RR.ps1'))
        }
    }
    $catalog = Get-Content -LiteralPath (Join-Path $RepoRoot 'configuration/performance-candidates.json') -Raw | ConvertFrom-Json
    $attemptLog = if ($AttemptId -match '^\d{8}-\d{6}-\d{3}$') { Join-Path (Get-LarpLogRoot) "attempts\$AttemptId.log" }
    $events = @(Get-LarpSummaryLines @($attemptLog,$env:LARP_RUN_LOG))
    Write-LarpSnapshotSummary -Path $summaryPath -Manifest $manifest -Previous $Previous -Evidence $SummaryEvidence -Discovery $catalog -Events $events
    $manifest.summary_sha256 = (Get-FileHash -LiteralPath $summaryPath -Algorithm SHA256).Hash
    [IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 24), [Text.UTF8Encoding]::new($false))
    # Separate index: never change the compiled source's index or tree.
    $identity = @('-c', 'user.name=LARP Custom Updater', '-c', 'user.email=larp-custom@localhost', '-c', 'commit.gpgsign=false')
    $indexPath = Join-Path $localDir 'metadata.index'
    $savedIndex = $env:GIT_INDEX_FILE
    try {
        $env:GIT_INDEX_FILE = $indexPath
        $blob = (Invoke-Checked git @('-C', $SourceRoot, 'hash-object', '-w', '--no-filters', '--', $manifestPath)).Trim()
        Invoke-Checked git @('-C', $SourceRoot, 'read-tree', '--empty') | Out-Host
        Invoke-Checked git @('-C', $SourceRoot, 'update-index', '--add', '--cacheinfo', "100644,$blob,build.lock.json") | Out-Host
        $summaryBlob = (Invoke-Checked git @('-C', $SourceRoot, 'hash-object', '-w', '--no-filters', '--', $summaryPath)).Trim()
        Invoke-Checked git @('-C', $SourceRoot, 'update-index', '--add', '--cacheinfo', "100644,$summaryBlob,build-summary.txt") | Out-Host
        $metadataTree = (Invoke-Checked git @('-C', $SourceRoot, 'write-tree')).Trim()
        $metadataCommit = (Invoke-Checked git (@('-C', $SourceRoot) + $identity + @('commit-tree', $metadataTree, '-p', $SourceCommit, '-m', "Build snapshot $id"))).Trim()
    } finally {
        if ($null -eq $savedIndex) { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue } else { $env:GIT_INDEX_FILE = $savedIndex }
        Remove-Item -LiteralPath $indexPath -Force -ErrorAction SilentlyContinue
    }
    Invoke-Checked git @('-C', $SourceRoot, 'update-ref', $sourceRef, $SourceCommit) | Out-Host
    Invoke-Checked git @('-C', $SourceRoot, 'update-ref', $metadataRef, $metadataCommit) | Out-Host
    $sourceSpec = $sourceRef + ':' + $sourceRef
    $metadataSpec = $metadataRef + ':' + $metadataRef
    $retry = 'git -C "{0}" push --atomic {1} {2} {3}' -f $SourceRoot, $remote, $sourceSpec, $metadataSpec
    [IO.File]::WriteAllText((Join-Path $localDir 'publish-command.txt'), $retry, [Text.UTF8Encoding]::new($false))
    try {
        Invoke-Checked git @('-C', $SourceRoot, 'push', '--atomic', $remote, $sourceSpec, $metadataSpec) | Out-Host
        $published = @(Invoke-Checked git @('-C', $SourceRoot, 'ls-remote', '--exit-code', '--refs', $remote, $sourceRef, $metadataRef))
        if ("$SourceCommit`t$sourceRef" -cnotin $published -or "$metadataCommit`t$metadataRef" -cnotin $published) {
            throw 'Published snapshot refs did not match the verified commits.'
        }
        Write-Host "Snapshot published: $id"
        Write-Host "[LARP snapshot summary] $summaryPath"
        Write-Host "https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/build/$id"
    } catch {
        Write-Warning "Compilation succeeded; snapshot publication failed. Local manifest: $manifestPath"
        Write-Warning "Retry publication: $retry"
        throw
    }
    return $manifest
}
