#Requires -Version 5.1
function Save-LarpBuildAttempt {
    param([string]$Path,[string]$MainCommit,[int[]]$PrNumbers,[string[]]$DilihCommits,[string]$Fork205Head,[hashtable]$ExtraForkPrs,[string[]]$ExtraForkCommits,[string]$PresentWait,[string]$FrozenInputs,[string]$RepoRoot,[string]$SourceRoot,[string]$InputSource = 'online')
    $id = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff')
    $prs = @(foreach ($n in $PrNumbers) {
        [ordered]@{ number = $n; commit = (Invoke-Checked git @('rev-parse',"refs/remotes/origin/pr/$n")).Trim() }
    })
    $forkPrs = @(foreach ($n in @(197,108)) { [ordered]@{ number = $n; commit = $ExtraForkPrs[$n] } })
    $attempt = [ordered]@{ schema = 1; id = $id; main = $MainCommit; prs = $prs; dilih = $DilihCommits; fork205 = $Fork205Head; fork_prs = $forkPrs; extra = $ExtraForkCommits; audit_required = $true }
    if ($PresentWait) { $attempt.present_wait = $PresentWait }
    $attempt.dlss_rr = if ($FrozenInputs) {
        (Get-Content -LiteralPath $FrozenInputs -Raw | ConvertFrom-Json).dlss_rr
    } else { 'fd57ece24c0cdc07cedf6851964406d573a682c2' }
    if ($attempt.dlss_rr -ceq 'fd57ece24c0cdc07cedf6851964406d573a682c2') {
        $rrRef = 'refs/larp-updater/rickestrickster/dlss-rr'
        if (-not (Test-LarpBackupGit @('-C',$SourceRoot,'cat-file','-e',"$($attempt.dlss_rr)^{commit}"))) {
            Invoke-Checked git @('fetch','--no-tags','https://github.com/rickestrickster/larp.git',"$($attempt.dlss_rr):$rrRef") | Out-Null
        }
        Invoke-Checked git @('update-ref',$rrRef,$attempt.dlss_rr) | Out-Null
    }
    if ($FrozenInputs) { Assert-LarpFrozenAttempt $attempt $FrozenInputs }
    $attempt.input_source = $InputSource
    Assert-LarpPatchArchives $attempt $RepoRoot
    $attempt.input_bundle = [IO.Path]::GetFileName((Save-LarpInputBundle $attempt $RepoRoot $SourceRoot))
    # Keep all input commits reachable independently of moving fetch refs.
    $refs = @([ordered]@{ name = 'main'; commit = $MainCommit },[ordered]@{ name = 'fork205'; commit = $Fork205Head })
    $refs += @(foreach ($p in $prs) { [ordered]@{ name = "pr/$($p.number)"; commit = $p.commit } })
    $refs += @(foreach ($p in $forkPrs) { [ordered]@{ name = "fork-pr/$($p.number)"; commit = $p.commit } })
    $refs += @(foreach ($c in ($DilihCommits + $ExtraForkCommits)) { [ordered]@{ name = "fork/$c"; commit = $c } })
    if ($PresentWait) { $refs += @{ name = 'present-wait'; commit = $PresentWait } }
    if ($attempt.dlss_rr -ceq 'fd57ece24c0cdc07cedf6851964406d573a682c2') { $refs += @{ name = 'dlss-rr'; commit = $attempt.dlss_rr } }
    foreach ($ref in $refs) { Invoke-Checked git @('update-ref',"refs/larp-updater/attempts/$id/$($ref.name)",$ref.commit) | Out-Null }
    $temp = "$Path.tmp"
    [IO.File]::WriteAllText($temp,($attempt | ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
    if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp,$Path,[NullString]::Value) } else { [IO.File]::Move($temp,$Path) }
    Write-Host "Pinned build attempt $id : $Path"
    return [pscustomobject]$attempt
}
function Read-LarpBuildAttempt {
    param([string]$Path,[int[]]$PrNumbers,[string[]]$DilihCommits,[hashtable]$ExtraForkPrs,[string[]]$ExtraForkCommits,[int[]]$HistoricalPrNumbers,[string[]]$HistoricalExtraForkCommits,[string]$ApprovedPresentWait,[int[]]$PreviousPrNumbers,[int[]]$PreDecember8PrNumbers,[string[]]$PreDecember8ExtraForkCommits,[int[]]$PreviousValidatedPrNumbers,[int[]]$PreviousHeapPrNumbers,[int[]]$PreviousReviewPrNumbers,[int[]]$PreviousAudioPrNumbers,[int[]]$PreviousPipelinePrNumbers,[string[]]$PreviousWeatherExtraForkCommits,[int[]]$PreviousShadowAtlasPrNumbers,[int[]]$PreviousFogBoundsPrNumbers,[string]$RepoRoot,[string]$SourceRoot)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw 'No pinned attempt exists. Run a normal rebuild first.' }
    $a = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $allowedStacks = @(($PrNumbers -join ','))
    if ($HistoricalPrNumbers.Count) { $allowedStacks += ($HistoricalPrNumbers -join ',') }
    if ($PreviousPrNumbers.Count) { $allowedStacks += ($PreviousPrNumbers -join ',') }
    if ($PreDecember8PrNumbers.Count) { $allowedStacks += ($PreDecember8PrNumbers -join ',') }
    if ($PreviousValidatedPrNumbers.Count) { $allowedStacks += ($PreviousValidatedPrNumbers -join ',') }
    if ($PreviousHeapPrNumbers.Count) { $allowedStacks += ($PreviousHeapPrNumbers -join ',') }
    if ($PreviousReviewPrNumbers.Count) { $allowedStacks += ($PreviousReviewPrNumbers -join ',') }
    if ($PreviousAudioPrNumbers.Count) { $allowedStacks += ($PreviousAudioPrNumbers -join ',') }
    if ($PreviousPipelinePrNumbers.Count) { $allowedStacks += ($PreviousPipelinePrNumbers -join ',') }
    if ($PreviousShadowAtlasPrNumbers.Count) { $allowedStacks += ($PreviousShadowAtlasPrNumbers -join ',') }
    if ($PreviousFogBoundsPrNumbers.Count) { $allowedStacks += ($PreviousFogBoundsPrNumbers -join ',') }
    $allowedExtras = @(($ExtraForkCommits -join ','))
    if ($HistoricalExtraForkCommits.Count) { $allowedExtras += ($HistoricalExtraForkCommits -join ',') }
    if ($PreDecember8ExtraForkCommits.Count) { $allowedExtras += ($PreDecember8ExtraForkCommits -join ',') }
    if ($PreviousWeatherExtraForkCommits.Count) { $allowedExtras += ($PreviousWeatherExtraForkCommits -join ',') }
    if ($a.schema -ne 1 -or $a.id -cnotmatch '^\d{8}-\d{6}-\d{3}$' -or
        ($a.prs.number -join ',') -cnotin $allowedStacks -or
        ($a.dilih -join ',') -cne ($DilihCommits -join ',') -or
        ($a.extra -join ',') -cnotin $allowedExtras) { throw 'Attempt schema or selected stack changed; start a new build with -Latest.' }
    foreach ($n in @(197,108)) {
        $p = @($a.fork_prs | Where-Object { $_.number -eq $n })
        if ($p.Count -ne 1 -or (-not $a.audit_required -and $p[0].commit -cne $ExtraForkPrs[$n])) {
            throw 'Missing fork input or a changed reviewed head for a historical attempt.'
        }
    }
    $refs = @([ordered]@{ name = 'main'; commit = $a.main; dest = 'refs/remotes/origin/main' },[ordered]@{ name = 'fork205'; commit = $a.fork205; dest = 'refs/larp-updater/dilih/pr/205' })
    $refs += @(foreach ($p in $a.prs) { [ordered]@{ name = "pr/$($p.number)"; commit = $p.commit; dest = "refs/remotes/origin/pr/$($p.number)" } })
    $refs += @(foreach ($p in $a.fork_prs) { [ordered]@{ name = "fork-pr/$($p.number)"; commit = $p.commit; dest = "refs/larp-updater/dilih/pr/$($p.number)" } })
    $refs += @(foreach ($c in ($DilihCommits + @($a.extra))) { [ordered]@{ name = "fork/$c"; commit = $c; dest = "refs/larp-updater/dilih/$c" } })
    if ($a.present_wait) {
        if ($a.present_wait -cne $ApprovedPresentWait -or -not $a.audit_required) {
            throw 'Unexpected pinned #433 present-wait integration.'
        }
        $refs += @{ name = 'present-wait'; commit = $a.present_wait; dest = 'refs/larp-updater/lynat1k/present-wait' }
    }
    if ($a.dlss_rr -ceq 'fd57ece24c0cdc07cedf6851964406d573a682c2') {
        $refs += @{ name = 'dlss-rr'; commit = $a.dlss_rr; dest = 'refs/larp-updater/rickestrickster/dlss-rr' }
    } elseif ($a.dlss_rr -and $a.dlss_rr -cne '5e7292bb73a159731933d811bf557787719bd534') {
        throw 'Unknown Ray Reconstruction port in pinned attempt.'
    }
    $missingRefs = @()
    foreach ($r in $refs) {
        if ($r.commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Invalid pinned commit.' }
        $name = "refs/larp-updater/attempts/$($a.id)/$($r.name)"
        if (Test-LarpBackupGit @('-C',$SourceRoot,'show-ref','--verify','--quiet',$name)) {
            $actual = (Invoke-LarpBackupGit @('-C',$SourceRoot,'rev-parse',$name)).Trim()
            if ($actual -cne $r.commit) { throw "Pinned ref mismatch: $($r.name)" }
        } else { $missingRefs += $r }
    }
    Restore-LarpInputObjects $a $RepoRoot $SourceRoot
    foreach ($r in $missingRefs) { Invoke-Checked git @('update-ref',"refs/larp-updater/attempts/$($a.id)/$($r.name)",$r.commit) | Out-Null }
    foreach ($r in $refs) { Invoke-Checked git @('update-ref',$r.dest,$r.commit) | Out-Null }
    return $a
}

# Explicit freeze: reject any drift before an attempt is saved or resumed.
function Assert-LarpFrozenAttempt {
    param($Attempt, [string]$Path)
    $frozen = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($frozen.schema -ne 1) { throw 'Unknown frozen input schema.' }
    foreach ($field in @('main','fork205','present_wait')) {
        if ($frozen.$field -cnotmatch '^[0-9a-f]{40}$' -or $Attempt.$field -cne $frozen.$field) {
            throw "Frozen input mismatch: $field; do not silently refresh."
        }
    }
    foreach ($field in @('dilih','extra')) {
        if (($Attempt.$field -join ',') -cne ($frozen.$field -join ',')) { throw "Frozen input mismatch: $field." }
    }
    foreach ($field in @('prs','fork_prs')) {
        $actual = @($Attempt.$field | ForEach-Object { "$($_.number):$($_.commit)" })
        $wanted = @($frozen.$field | ForEach-Object { "$($_.number):$($_.commit)" })
        if (($actual -join ',') -cne ($wanted -join ',')) { throw "Frozen input mismatch: $field; review moved heads before retrying." }
    }
    $wantedRr = if ($frozen.dlss_rr) { $frozen.dlss_rr } else { '5e7292bb73a159731933d811bf557787719bd534' }
    $actualRr = if ($Attempt.dlss_rr) { $Attempt.dlss_rr } else { '5e7292bb73a159731933d811bf557787719bd534' }
    if ($wantedRr -cne $actualRr) { throw 'Frozen input mismatch: dlss_rr.' }
    Write-Host 'Frozen input identities verified.'
}
