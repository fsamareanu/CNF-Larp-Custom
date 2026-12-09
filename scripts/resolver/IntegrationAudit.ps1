#Requires -Version 5.1

$larpApprovedIntegrationRemovals = @('upstream-pr-1413', 'upstream-pr-1959', 'upstream-pr-1874')

function Test-LarpCompatibilityPatchPath {
    param([string]$Path, [switch]$CurrentLayout)
    if ($Path -cmatch '^patches/(?:standalone/)?[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*/(compat-[A-Za-z0-9_-]+)/\1(?:-[A-Za-z0-9_-]+)?\.patch$') {
        return $true
    }
    return (-not $CurrentLayout -and $Path -cmatch '^ports/[A-Za-z0-9][A-Za-z0-9_.-]*\.patch$')
}

function Get-LarpAuditInventory {
    param($Attempt)
    foreach ($pr in $Attempt.prs) { [ordered]@{ id = "upstream-pr-$($pr.number)"; number = $pr.number; repository = 'larpcity/larp'; head = $pr.commit } }
    if ($Attempt.dlss_rr -ceq 'fd57ece24c0cdc07cedf6851964406d573a682c2') {
        [ordered]@{ id = 'dlss-rr'; repository = 'rickestrickster/larp'; head = $Attempt.dlss_rr }
    } else {
        [ordered]@{ id = 'dlss-rr'; repository = 'RicerBoy/DropItLikeItsHot'; head = '5e7292bb73a159731933d811bf557787719bd534' }
    }
    foreach ($commit in ($Attempt.dilih + $Attempt.extra)) {
        [ordered]@{ id = "fork-$commit"; repository = 'RicerBoy/DropItLikeItsHot'; head = $commit }
    }
    [ordered]@{ id = 'fork-pr-205'; number = 205; repository = 'RicerBoy/DropItLikeItsHot'; head = $Attempt.fork205 }
    foreach ($pr in $Attempt.fork_prs) { [ordered]@{ id = "fork-pr-$($pr.number)"; number = $pr.number; repository = 'RicerBoy/DropItLikeItsHot'; head = $pr.commit } }
    if ($Attempt.present_wait) { [ordered]@{ id = 'present-wait-433'; repository = 'Lynat1k/larp'; head = $Attempt.present_wait } }
}

function New-LarpIntegrationAudit {
    param($Attempt, [string]$OutputPath, [switch]$OfflineEvidence, [string]$RepoRoot, [switch]$AllowArchivedMetadata)
    $OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
    $OutputEncoding = [Text.UTF8Encoding]::new($false)
    $rows = @(Get-LarpAuditInventory $Attempt)
    $headers = @{ Accept = 'application/vnd.github+json'; 'User-Agent' = 'CNF-Larp-Custom-Integration-Audit' }
    if ($env:GITHUB_TOKEN) { $headers.Authorization = "Bearer $env:GITHUB_TOKEN" }
    # The pinned head is the identity of the upstream evidence. A recent audit
    # from the same pinned main can supply GitHub metadata if REST throttles a
    # retry. Ancestry, patch equivalence and source paths are recomputed below.
    $priorMetadata = @{}
    $cutoff = [DateTime]::UtcNow.AddMinutes(-30)
    foreach ($file in (Get-ChildItem -LiteralPath (Split-Path -Parent $OutputPath) -Filter '*.json' -File |
            Where-Object { $_.FullName -ne $OutputPath -and $_.LastWriteTimeUtc -ge $cutoff } |
            Sort-Object LastWriteTimeUtc -Descending)) {
        $prior = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
        if ($prior.schema_version -ne 1 -or $prior.evidence_only -or $prior.upstream -cne $Attempt.main) { continue }
        foreach ($old in $prior.integrations | Where-Object { $_.number -and $_.state -cin @('open', 'closed') }) {
            $key = "$($old.repository)/$($old.number)@$($old.head)"
            if (-not $priorMetadata.ContainsKey($key)) { $priorMetadata[$key] = $old }
        }
    }
    $restThrottled = $false
    $archiveIndex = if ($AllowArchivedMetadata) { Get-Content -LiteralPath (Join-Path $RepoRoot 'configuration/patch-archive-index.json') -Raw | ConvertFrom-Json }
    $entries = @(foreach ($row in $rows) {
        Write-Host "Inspecting integration $($row.id) at $($row.head) against $($Attempt.main)"
        $pr = $null
        $metadataSource = 'not-requested'
        if ($row.number -and -not $OfflineEvidence) {
            $key = "$($row.repository)/$($row.number)@$($row.head)"
            if (-not $restThrottled) {
                try {
                    $pr = Invoke-RestMethod -Headers $headers -Uri "https://api.github.com/repos/$($row.repository)/pulls/$($row.number)" -TimeoutSec 30
                    $metadataSource = 'live'
                } catch {
                    $response = $_.Exception.Response
                    $status = if ($response) { [int]$response.StatusCode } else { 0 }
                    $throttle = $status -eq 429 -or ($status -eq 403 -and "$($_.ErrorDetails.Message)" -match 'rate limit')
                    if ($throttle) { $restThrottled = $true }
                    elseif (-not $AllowArchivedMetadata -or ($status -notin @(0,404,410,500,502,503,504))) { throw }
                    Write-Warning "Live PR metadata unavailable for $key; checking exact pinned local evidence."
                }
            }
            if ($restThrottled) {
                $old = $priorMetadata[$key]
                if ($old) {
                    $pr = [pscustomobject]@{ head = @{ sha = $old.head }; state = $old.state; merged = $old.merged; merge_commit_sha = $old.merge_commit }
                    $metadataSource = 'recent-audit'
                    Write-Host "Reusing recent PR metadata for $key."
                }
            }
            if ($pr -and $pr.head.sha -cne $row.head) {
                if ($Attempt.input_source -cnotin @('frozen','pinned-recovery')) {
                    throw "PR $($row.id) moved after the attempt was pinned. Restart the fresh audit."
                }
                Write-Host "Live head $($pr.head.sha) differs from the frozen revision of $($row.id). Checking archived evidence."
                $pr = $null
            }
            if ($pr) {
                Write-Host "PR state=$($pr.state), merged=$($pr.merged), merge_commit=$($pr.merge_commit_sha)"
            } else {
                if (-not $AllowArchivedMetadata -or @($archiveIndex.selected | Where-Object { $_.id -ceq $row.id -and $_.head -ceq $row.head }).Count -ne 1 -or
                    -not (Test-LarpBackupGit @('cat-file','-e',"$($row.head)^{commit}"))) {
                    throw "No exact archived input evidence for $key."
                }
                $metadataSource = 'archive-object'
                Write-Warning "No live PR status for $key. Source ancestry and diff are recomputed; review remains mandatory."
            }
        }
        $object = Invoke-LarpLoggedCommand git @('rev-parse', '--verify', "$($row.head)^{commit}")
        $local = $LASTEXITCODE -eq 0 -and $object -ceq $row.head
        $ancestor = $false
        $base = $null
        $paths = @()
        $patchId = $null
        $rebased = @()
        $squashMatches = @()
        $differentPaths = @()
        $recentUpstreamChanges = @()
        $dependencies = @()
        $mergeAncestor = $null
        if ($pr.merged -and $pr.merge_commit_sha) {
            Invoke-LarpLoggedCommand git @('merge-base', '--is-ancestor', $pr.merge_commit_sha, $Attempt.main)
            $mergeAncestor = $LASTEXITCODE -eq 0
        }
        if ($local) {
            $candidateBase = Invoke-LarpLoggedCommand git @('merge-base', $Attempt.main, $row.head) -CaptureOutput
            if ($LASTEXITCODE -notin @(0,1)) { throw "Could not check ancestry for $($row.id)." }
            # Some fork commits have independent roots but still merit a source and patch comparison.
            $base = if ($candidateBase) { $candidateBase.Trim() }
            $ancestor = $base -ceq $row.head
            $parent = (Invoke-Checked git @('rev-parse', "$($row.head)^")).Trim()
            $diffBase = if (-not $base -or $ancestor -or -not $row.number -or $row.repository -ne 'larpcity/larp') { $parent } else { $base }
            $paths = @(Invoke-Checked git @('diff', '--name-only', $diffBase, $row.head))
            if ($paths.Count) {
                $differentPaths = @(Invoke-Checked git (@('diff','--name-only',$Attempt.main,$row.head,'--') + $paths))
                $recentUpstreamChanges = @(Invoke-Checked git (@('log','--first-parent','-n','12','--format=%H %s',$Attempt.main,'--') + $paths))
            }
            $patch = Invoke-Checked git @('diff', '--no-ext-diff', '--full-index', $diffBase, $row.head)
            $patchId = ($patch | git patch-id --stable) -split ' ' | Select-Object -First 1
            if ($LASTEXITCODE -ne 0) { throw "Could not compute patch ID for $($row.id)." }
            if (-not $ancestor) {
                $rebased = @(Invoke-Checked git @('cherry', $Attempt.main, $row.head, $diffBase) | Where-Object { $_ -like '- *' })
                $dependencyBase = if ($base) { $base } else { $diffBase }
                $lineage = @(Invoke-Checked git @('rev-list', "$dependencyBase..$($row.head)"))
                $dependencies = @($rows | Where-Object { $_.id -cne $row.id -and $_.head -cne $row.head -and $_.head -cin $lineage } | ForEach-Object { $_.id })
                if ($patchId -and $paths.Count) {
                    # Path-limited first-parent diffs also cover the net change of a squash or merge.
                    $upstreamRange = if ($base) { "$base..$($Attempt.main)" } else { $Attempt.main }
                    $squashMatches = @(Invoke-Checked git (@('log', '--first-parent', '--diff-merges=first-parent', '--no-ext-diff', '-p',
                        $upstreamRange, '--') + $paths) | git patch-id --stable |
                        Where-Object { $_.StartsWith("$patchId ") } | ForEach-Object { ($_ -split ' ')[1] })
                    if ($LASTEXITCODE -ne 0) { throw "Could not compare upstream patch IDs for $($row.id)." }
                }
            }
        } elseif ($row.id -eq 'dlss-rr') {
            # Historical RR had only an adapted archive locally. The enhanced port carries the exact source object.
            $paths = @(git apply --numstat (Join-Path $RepoRoot "patches/standalone/RicerBoy/DropItLikeItsHot/$($row.head).patch") |
                ForEach-Object { ($_ -split "`t")[-1] })
            if ($LASTEXITCODE -ne 0) { throw 'Could not inspect the DLSS RR port archive.' }
        }
        [ordered]@{
            id = $row.id; head = $row.head; repository = $row.repository; number = $row.number
            classification = 'REVIEW_REQUIRED'; action = 'retain'; local_object = $local
            metadata_source = $metadataSource; state = $pr.state; merged = $pr.merged; merge_commit = $pr.merge_commit_sha
            merge_commit_in_upstream = $mergeAncestor; ancestor = $ancestor; merge_base = $base
            stable_patch_id = $patchId; rebased_commits = $rebased; upstream_patch_id_matches = $squashMatches
            source_paths = $paths; differing_upstream_paths = $differentPaths
            upstream_path_history = $recentUpstreamChanges; selected_dependencies = $dependencies
        }
    })
    $audit = [ordered]@{
        schema_version = 1; attempt_id = $Attempt.id; upstream = $Attempt.main
        evidence_only = [bool]$OfflineEvidence; status = 'REVIEW_REQUIRED'; integrations = $entries
    }
    [IO.File]::WriteAllText($OutputPath, ($audit | ConvertTo-Json -Depth 12), [Text.UTF8Encoding]::new($false))
    Write-Host "Integration audit evidence: $OutputPath"
    $audit
}

function Complete-LarpIntegrationAudit {
    param($Audit, [string]$ReviewPath, [string]$OutputPath)
    $OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
    if (-not $ReviewPath) { throw "Integration source review is required. See $OutputPath." }
    $review = Get-Content -LiteralPath $ReviewPath -Raw | ConvertFrom-Json
    if ($review.schema_version -ne 1 -or $review.attempt_id -cne $Audit.attempt_id -or $review.upstream -cne $Audit.upstream -or
        $Audit.evidence_only -or @($review.integrations).Count -ne @($Audit.integrations).Count) {
        throw 'The integration review does not cover this fresh upstream and attempt.'
    }
    foreach ($entry in $Audit.integrations) {
        $rows = @($review.integrations | Where-Object id -ceq $entry.id)
        if ($rows.Count -ne 1 -or $rows[0].head -cne $entry.head) { throw "Invalid review row for $($entry.id)." }
        $decision = $rows[0]
        if ($decision.classification -cnotin @('ACTIVE','UPSTREAMED','PARTIALLY_UPSTREAMED','SUPERSEDED','REVERTED','REVIEW_REQUIRED')) {
            throw "Unknown classification for $($entry.id)."
        }
        foreach ($field in @('implementation','configuration','dependencies','regression_tests')) {
            if ([string]::IsNullOrWhiteSpace($decision.evidence.$field)) { throw "Missing $field evidence for $($entry.id)." }
        }
        if ($decision.approved_removal -and ($entry.id -cnotin $larpApprovedIntegrationRemovals -or $decision.classification -cne 'ACTIVE')) {
            throw "No explicit removal approval for $($entry.id)."
        }
        if ($decision.approved_removal -or $decision.classification -cin @('UPSTREAMED','SUPERSEDED','PARTIALLY_UPSTREAMED')) {
            if (-not @($decision.upstream_paths | Where-Object { $_ }).Count -or
                -not @($decision.required_tests | Where-Object { $_ }).Count) {
                throw "Audited upstream source paths and exact regression test names are required for $($entry.id)."
            }
            foreach ($path in $decision.upstream_paths) {
                Invoke-LarpLoggedCommand git @('cat-file','-e',"$($Audit.upstream):$path") | Out-Host
                if ($LASTEXITCODE -ne 0) { throw "Reviewed upstream source path is missing for $($entry.id) : $path" }
            }
            Add-Member -InputObject $entry -NotePropertyName upstream_paths -NotePropertyValue @($decision.upstream_paths) -Force
        }
        if ($decision.required_tests) {
            foreach ($test in $decision.required_tests) {
                if ($test -cnotmatch '^[A-Za-z0-9_]+(?:::[A-Za-z0-9_]+)+$') { throw "Invalid exact regression name: $test" }
            }
            Add-Member -InputObject $entry -NotePropertyName required_tests -NotePropertyValue @($decision.required_tests) -Force
        }
        $entry.classification = $decision.classification
        Add-Member -InputObject $entry -NotePropertyName review -NotePropertyValue $decision.evidence -Force
        switch ($entry.classification) {
            'ACTIVE' { $entry.action = if ($decision.approved_removal) { 'remove-approved' } else { 'retain' } }
            { $_ -cin @('UPSTREAMED','SUPERSEDED') } { $entry.action = 'retire' }
            'PARTIALLY_UPSTREAMED' {
                if (-not (Test-LarpCompatibilityPatchPath $decision.port) -or
                    $decision.port_sha256 -cnotmatch '^[a-fA-F0-9]{64}$') { throw "A reviewed partial port and SHA-256 are required for $($entry.id)." }
                $entry.action = 'partial'
                Add-Member -InputObject $entry -NotePropertyName port -NotePropertyValue $decision.port -Force
                Add-Member -InputObject $entry -NotePropertyName port_sha256 -NotePropertyValue $decision.port_sha256 -Force
            }
            { $_ -cin @('REVERTED','REVIEW_REQUIRED') } { $entry.action = 'blocked' }
        }
        Write-Host "$($entry.id) $($entry.classification) [$($entry.action)]"
        foreach ($field in @('implementation','configuration','dependencies','regression_tests')) {
            Write-Host "  $field $($entry.review.$field)"
        }
    }
    $Audit.status = if (@($Audit.integrations | Where-Object action -eq 'blocked').Count) { 'REVIEW_REQUIRED' } else { 'REVIEWED' }
    [IO.File]::WriteAllText($OutputPath, ($Audit | ConvertTo-Json -Depth 12), [Text.UTF8Encoding]::new($false))
    if ($Audit.status -ne 'REVIEWED') { throw "Reverted or unresolved integrations require a reviewed replacement before building. See $OutputPath." }
}

function Confirm-LarpAuditedRegressions {
    param($Audit, $Validation)
    if ($Audit) {
        $passed = @($Validation.workspace.passed_tests) + @($Validation.supplemental.results | Where-Object status -eq 'PASSED' | ForEach-Object name)
        foreach ($entry in $Audit.integrations) {
            foreach ($test in $entry.required_tests) {
                if ($test -cnotin $passed) { throw "Audit decision for $($entry.id) requires passing regression $test." }
            }
        }
    }
    $Validation.workspace.Remove('passed_tests')
}

function Assert-LarpAuditInputs {
    param($Audit, $Attempt)
    if ($Audit.schema_version -ne 1 -or $Audit.evidence_only -or $Audit.attempt_id -cne $Attempt.id -or $Audit.upstream -cne $Attempt.main) {
        throw 'Integration audit does not match this attempt and upstream revision.'
    }
    $expected = @(Get-LarpAuditInventory $Attempt)
    if (@($Audit.integrations).Count -ne $expected.Count) { throw 'Integration audit inventory is incomplete.' }
    foreach ($row in $expected) {
        $entries = @($Audit.integrations | Where-Object id -ceq $row.id)
        if ($entries.Count -ne 1 -or $entries[0].head -cne $row.head) { throw "Integration audit head mismatch for $($row.id)." }
        if ($Audit.status -ne 'REVIEWED') { continue }
        $entry = $entries[0]
        $actions = @{ ACTIVE = 'retain'; UPSTREAMED = 'retire'; SUPERSEDED = 'retire'; PARTIALLY_UPSTREAMED = 'partial' }
        $approvedRemoval = $entry.action -ceq 'remove-approved' -and $entry.classification -ceq 'ACTIVE' -and
            $entry.id -cin $larpApprovedIntegrationRemovals
        if (-not $approvedRemoval -and (-not $entry.classification -or $entry.action -cne $actions[$entry.classification])) {
            throw "Invalid reviewed classification or action for $($row.id)."
        }
        foreach ($field in @('implementation','configuration','dependencies','regression_tests')) {
            if ([string]::IsNullOrWhiteSpace($entry.review.$field)) { throw "Missing reviewed $field evidence for $($row.id)." }
        }
        if ($entry.action -ne 'retain' -and
            (-not @($entry.required_tests | Where-Object { $_ }).Count -or -not @($entry.upstream_paths | Where-Object { $_ }).Count)) {
            throw "A source and test record is required for $($row.id)."
        }
    }
}

function Test-LarpRetainIntegration {
    param([string]$Id, $Audit, [string[]]$GitIdentity, [string]$RepoRoot)
    if (-not $Audit) { return $true }
    $entry = @($Audit.integrations | Where-Object id -ceq $Id)
    if ($entry.Count -ne 1) { throw "Missing audited integration $Id." }
    if ($entry[0].action -eq 'retain') { return $true }
    if ($entry[0].action -eq 'retire') {
        Write-Host "Retired $Id on reviewed upstream $($Audit.upstream)."
        return $false
    }
    if ($entry[0].action -ceq 'remove-approved' -and $Id -cin $larpApprovedIntegrationRemovals) {
        Write-Host "Omitted $Id by explicit user approval. The change remains distinct from upstream."
        return $false
    }
    if ($entry[0].action -ne 'partial') { throw "Invalid integration action for $Id." }
    if (-not (Test-LarpCompatibilityPatchPath $entry[0].port) -or
        $entry[0].port_sha256 -cnotmatch '^[a-fA-F0-9]{64}$') { throw "Invalid reviewed partial port for $Id." }
    $port = $entry[0].port
    $legacyPort = $port.StartsWith('ports/')
    if ($legacyPort) {
        $index = Get-Content -LiteralPath (Join-Path $RepoRoot 'configuration/patch-archive-index.json') -Raw | ConvertFrom-Json
        $mapped = @($index.files | Where-Object legacy_path -CEQ $port)
        if ($mapped.Count -ne 1 -or -not (Test-LarpCompatibilityPatchPath $mapped[0].path -CurrentLayout)) {
            throw "No unique compatibility patch for historical path $port."
        }
        $port = $mapped[0].path
    }
    $path = Join-Path $RepoRoot $port
    $patchText = [IO.File]::ReadAllText($path).Replace("`r`n","`n")
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $entry[0].port_sha256) {
        # Historical reviews could hash either Git's LF or Windows' CRLF checkout.
        if (-not $legacyPort) { throw "Reviewed port checksum mismatch for $Id." }
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $utf8 = [Text.UTF8Encoding]::new($false)
            $matches = @($patchText, $patchText.Replace("`n","`r`n")) | Where-Object {
                [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($_))).Replace('-','') -ieq $entry[0].port_sha256
            }
            if (-not $matches) { throw "Reviewed port checksum mismatch for $Id." }
        } finally { $sha.Dispose() }
    }
    if (Invoke-Checked git @('status','--porcelain')) { throw "The source checkout must be clean before applying $Id." }
    $temp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($temp, $patchText, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply','--check','--index','--',$temp) | Out-Host
        Invoke-Checked git @('apply','--index','--',$temp) | Out-Host
        Assert-LarpMergeResolved
        Invoke-Checked git ($GitIdentity + @('commit','-m',"Apply remaining functionality for $Id",'-m',"Reviewed source: $($entry[0].head); upstream: $($Audit.upstream)")) | Out-Host
    } catch {
        Invoke-Checked git @('reset','--hard','HEAD') | Out-Host
        throw
    } finally { Remove-Item -LiteralPath $temp -Force }
    return $false
}
