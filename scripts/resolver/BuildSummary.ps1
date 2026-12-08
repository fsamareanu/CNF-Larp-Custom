#Requires -Version 5.1

function Get-LarpSummaryLines {
    param([string[]]$Paths, [string]$FailureStage)
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($path in $Paths) {
        if (-not $path -or -not [IO.File]::Exists($path)) { continue }
        $reader = [IO.StreamReader]::new([IO.File]::Open($path,'Open','Read','ReadWrite'))
        try {
            while ($null -ne ($line = $reader.ReadLine())) {
                if ($line -match '^\S+ \[(?<stage>[^\]]+)\] \[(?<stream>[^\]]+)\] (?<message>.*)$') {
                    $stage = $Matches.stage
                    $message = $Matches.message.TrimEnd()
                    $stream = $Matches.stream
                    $failure = $FailureStage -ceq $stage -and $stream -ceq 'stderr' -and $message -match '^[A-Za-z].+' -and $message -notmatch '^At |^System\.Management\.'
                    if ($stream -eq 'stage end' -or $failure -or $message -match '^(CONFLICT \(|Resolv(?:ed|ing) |Review #\d+ overlap|Registered the #|Copy stream|error(?:\[\w+\])?:|warning:|test result:|Verified rollback backup:|Verified installed executable SHA-256|Snapshot published:)') {
                        $record = "[$stage] $message"
                        if ($seen.Add($record)) { $record }
                    }
                }
            }
        } finally { $reader.Dispose() }
    }
}

function Get-LarpSummaryIntegrations {
    param($Manifest)
    if ($Manifest.integration_audit.integrations) { return $Manifest.integration_audit.integrations }
    foreach ($pr in $Manifest.pull_requests) { @{ id = "upstream-pr-$($pr.number)"; head = $pr.commit; action = 'retain' } }
    foreach ($pr in $Manifest.fork.pull_requests) { @{ id = "fork-pr-$($pr.number)"; head = $pr.commit; action = 'retain' } }
    foreach ($head in (@($Manifest.fork.commits) + @($Manifest.fork.extra_commits))) {
        if ($head) { @{ id = "fork-$head"; head = $head; action = 'retain' } }
    }
    if ($Manifest.fork.dlss_rr) { @{ id = 'dlss-rr'; head = $Manifest.fork.dlss_rr; action = 'retain' } }
}

function Write-LarpSnapshotSummary {
    param([string]$Path, $Manifest, $Previous, $Evidence, $Discovery, [string[]]$Events,
          [string]$Deployment = 'Pending separate deployment or rollback receipt.',
          [string]$Origin = 'Generated at build validation. Publication is verified against both snapshot refs.')
    $m = $Manifest
    $previousItems = @{}
    foreach ($old in (Get-LarpSummaryIntegrations $Previous)) { $previousItems[$old.id] = $old }
    $root = $m.updater.repository -replace '\.git$',''
    $rows = @(
        'LARP BUILD SUMMARY'
        $Origin
        "Status: VALIDATED. Release exit $($m.validation.release.exit_code)."
        $timestamp = if ($m.created_utc -is [DateTime]) { $m.created_utc.ToUniversalTime().ToString('o') } else { $m.created_utc }
        "Timestamp (UTC): $timestamp"
        "Duration: $($Evidence.duration)"
        "Attempt: $($m.attempt_id) | Snapshot: $($m.snapshot_id)"
        "Previous validated upstream: $(if ($Previous.upstream.commit) { $Previous.upstream.commit } else { 'unavailable locally' })"
        "New upstream: $($m.upstream.commit)"
        "Custom updater: $($m.updater.commit)"
        "Source commit: $($m.source.commit) | Tree: $($m.source.tree)"
        "$root/tree/snapshots/source/$($m.snapshot_id)"
        "$root/tree/snapshots/build/$($m.snapshot_id)"
        ''
        'INTEGRATIONS'
        $present = @{}
        foreach ($item in (Get-LarpSummaryIntegrations $m)) {
            $present[$item.id] = $true
            $change = switch ($item.action) {
                'retire' { 'retired' }
                'remove-approved' { 'removed by request' }
                'partial' { 'partially upstreamed' }
                default {
                    if (-not $Previous) { 'recorded' }
                    elseif (-not $previousItems.ContainsKey($item.id)) { 'new' }
                    elseif ($previousItems[$item.id].head -cne $item.head) { 'updated' }
                    else { 'retained' }
                }
            }
            "$change | $($item.id) | $($item.head) | $($item.classification)"
            if ($item.review.implementation) { "  $($item.review.implementation)" }
            if ($item.review.configuration) { "  Runtime configuration: $($item.review.configuration)" }
        }
        foreach ($key in ($previousItems.Keys | Sort-Object)) {
            if (-not $present.ContainsKey($key)) { "Absent from current inventory | $key | $($previousItems[$key].head)" }
        }
        ''
        'PERFORMANCE DISCOVERY AND ESTIMATED BENEFITS'
        if ($Discovery.latest_discovery) {
            $Discovery.latest_discovery.summary
            if (-not $Discovery.latest_discovery.recommendations) { 'Pending approvals: none recorded.' }
        } else { 'No recorded discovery.' }
        foreach ($candidate in $Discovery.candidates) {
            $record = $candidate.revisions[-1]
            if ($record.status -notin @('INTEGRATED','APPROVED') -and $candidate.url -cnotin @($Discovery.latest_discovery.recommendations.url)) { continue }
            "$($record.status) | $($record.priority) | $($candidate.url) | $($record.sha)"
            "  $($record.benefit) Evidence [$($record.evidence.kind)]: $($record.evidence.summary)"
        }
        ''
        'CONFLICTS AND SOURCE ADAPTATIONS'
        @($Evidence.adaptations | Where-Object { $_ })
        @($Events | Where-Object { $_ -match 'CONFLICT|Resolv|Review #|Registered the #' })
        ''
        'RUNTIME CONFIGURATION AND SAMPLE CHANGES'
        @($Evidence.configuration | Where-Object { $_ })
        @($Evidence.samples | Where-Object { $_ })
        @($Evidence.recommendations | Where-Object { $_ })
        ''
        'COMPILATION AND TESTS'
        "Release: $($m.validation.release.status) | $($m.validation.release.duration_seconds)s | exit $($m.validation.release.exit_code)"
        @($m.validation.release.warnings)
        $counts = $m.validation.workspace.counts
        "Workspace: $($counts.passed) passed, $($counts.failed) failed, $($counts.ignored) ignored | $($m.validation.workspace.duration_seconds)s"
        @($m.validation.workspace.warnings)
        "Supplemental: $($m.validation.supplemental.passed) passed, $($m.validation.supplemental.not_applicable) not applicable | $($m.validation.supplemental.duration_seconds)s"
        foreach ($test in $m.validation.supplemental.results) {
            "$($test.status) | $($test.submission_mode) | $($test.duration_seconds)s | $($test.name)"
            @($test.warnings)
        }
        ''
        'ARTIFACTS'
        "larp.exe | $($Evidence.executable_size) bytes | SHA-256 $($m.outputs.larp_exe_sha256)"
        "Shaders: $(@($m.outputs.shaders).Count)"
        foreach ($shader in $m.outputs.shaders) { "$($shader.sha256)  $($shader.path)" }
        ''
        'DEPLOYMENT AND REMAINING VALIDATION'
        $Deployment
        'Gameplay, visual quality and frame-time gains on the installed RTX 4090 and i9-13900K require gameplay A/B evidence.'
        @($Evidence.risks | Where-Object { $_ })
    )
    [IO.File]::WriteAllText($Path, (($rows -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
}

function Write-LarpRunSummary {
    param([string]$Path, [string]$Detail, [string]$Run, [DateTime]$Started,
          [TimeSpan]$Elapsed, [int]$ExitCode, [string]$Stage, [string]$AttemptId,
          [string]$Script, [string]$SnapshotSummary, [string[]]$Context)
    $status = if ($ExitCode -ne 0) { 'FAILED' } elseif ($SnapshotSummary) { 'VALIDATED' } else { 'COMPLETED' }
    $lines = @(
        'LARP RUN SUMMARY'
        "Status: $status | Exit: $ExitCode"
        "Run: $Run | Script: $Script | Attempt: $AttemptId"
        "Started (UTC): $($Started.ToString('o')) | Duration: $Elapsed"
        "Last stage: $Stage | Detailed log: $Detail"
        if ($SnapshotSummary) { "Validated snapshot summary: $SnapshotSummary" } else { 'Validated snapshot: none in this run.' }
        $Context
        ''
        'CONFLICTS, DIAGNOSTICS, COMPILATION AND TESTS'
        Get-LarpSummaryLines @($Detail) -FailureStage $(if ($ExitCode -ne 0) { $Stage })
        if ($ExitCode -ne 0) { 'Remaining blocker: see the failing stage and detailed log.' }
    )
    [IO.File]::WriteAllText($Path, (($lines -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
}

function Get-LarpRuntimeConfigEvidence {
    param([string]$SourceRoot, [string]$SourceCommit, [string]$UpdaterRoot, $Previous,
          [string]$UpdaterCommit = 'HEAD')
    if (-not $Previous.source.commit) { return @{ configuration = @('Previous validated source unavailable.'); samples = @() } }
    Invoke-LarpLoggedCommand git @('-C',$SourceRoot,'cat-file','-e',"$($Previous.source.commit)^{commit}")
    if ($LASTEXITCODE -ne 0) { return @{ configuration = @('Previous validated source object unavailable.'); samples = @() } }
    $terms = 'LARP_[A-Z0-9_]+|#\[arg\(|--[a-z][a-z-]+|stream_budget|frame_rate'
    $changes = @(Invoke-Checked git @('-C',$SourceRoot,'diff','--no-ext-diff','-U0','-G',$terms,
        $Previous.source.commit,$SourceCommit,'--','apps','crates','docs/launchers') |
        Where-Object { $_ -cmatch '^diff --git|^[+-](?![+-]).*(LARP_[A-Z0-9_]+|#\[arg\(|--[a-z][a-z-]+|stream_budget|frame_rate)' })
    $names = @{}
    foreach ($line in $changes) {
        if ($line -notmatch '^[+-]') { continue }
        foreach ($name in [regex]::Matches($line,'\bLARP_[A-Z0-9_]+\b')) { $names[$name.Value] = $true }
    }
    $rows = @('Configuration source evidence. Review changed call sites for semantics, including defaults and hardware gates.')
    foreach ($name in ($names.Keys | Sort-Object)) {
        $presence = @(foreach ($rev in @($Previous.source.commit,$SourceCommit)) {
            Invoke-LarpLoggedCommand git @('-C',$SourceRoot,'grep','-q','-w','-F',$name,$rev,'--','apps','crates')
            if ($LASTEXITCODE -notin @(0,1)) { throw "Could not check configuration references for $name at $rev." }
            $LASTEXITCODE -eq 0
        })
        $kind = if (-not $presence[0]) { 'added reference' } elseif (-not $presence[1]) { 'removed reference' } else { 'changed reference or behavior' }
        $rows += "$kind | $name"
    }
    $rows += @($changes)
    Invoke-LarpLoggedCommand git @('-C',$UpdaterRoot,'cat-file','-e',"$($Previous.updater.commit)^{commit}")
    if ($LASTEXITCODE -eq 0) {
        $samples = @(Invoke-Checked git @('-C',$UpdaterRoot,'diff','--no-ext-diff','-U0',$Previous.updater.commit,$UpdaterCommit,
            '-M','--','samples/launch.ps1','scripts/samples/launch.ps1','samples/options.ini','migration/samples/launch.ps1','migration/samples/options.ini') |
            Where-Object { $_ -match '^diff --git|^[+-](?![+-])' })
        if (-not $samples) { $samples = @('Sample launcher and options match the previous recorded updater revision.') }
    } else { $samples = @('Previous validated updater object unavailable for sample comparison.') }
    @{ configuration = $rows; samples = $samples }
}

function Get-LarpPreviousValidatedManifest {
    param([string]$SourceRoot, [string]$Before = '')
    $dir = Join-Path $SourceRoot 'target\larp-snapshots'
    if (-not [IO.Directory]::Exists($dir)) { return }
    foreach ($path in (Get-ChildItem -LiteralPath $dir -Directory | Sort-Object Name -Descending)) {
        if ($Before -and $path.Name -cge $Before) { continue }
        $file = Join-Path $path.FullName 'build.lock.json'
        if (-not [IO.File]::Exists($file)) { continue }
        try { $m = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -ErrorAction Stop }
        catch { Write-Warning "Could not read historical comparison manifest at $file."; continue }
        if ($m.status -ceq 'BUILT' -and $m.build.tests_ran -and ($m.schema_version -eq 1 -or $m.validation.status -ceq 'PASSED')) { return $m }
    }
}

function Get-LarpRuntimeRecommendations {
    param([string]$RepoRoot)
    $text = [IO.File]::ReadAllText((Join-Path $RepoRoot 'docs/Runtime-Configuration.md'))
    $section = [regex]::Match($text, '(?ms)^## Reference profile\r?\n(.*?)(?=^## |\z)')
    if (-not $section.Success) { throw 'Missing reference profile in Runtime-Configuration.md.' }
    $section.Groups[1].Value.Trim() -split '\r?\n'
}
