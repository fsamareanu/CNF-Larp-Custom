#Requires -Version 5.1
# Narrow fallback for the frozen 2026-12-08 candidate. Original Git merges
# remain authoritative; no unrelated stage-2 content is overwritten.
function Get-LarpFrozenPatchSection {
    param([string]$Patch, [string]$Path)
    $p = [regex]::Escape($Path)
    $m = [regex]::Matches($Patch.Replace("`r`n","`n"), "(?ms)^diff --git a/$p b/$p\n.*?(?=^diff --git |\z)")
    if ($m.Count -eq 1) { return $m[0].Value }
    return $null
}

function Test-LarpFrozenPortStages {
    param([string]$Original, [hashtable]$Stages)
    $m = [regex]::Match($Original, '(?m)^index ([a-f0-9]{7,40})\.\.([a-f0-9]{7,40}) 100644$')
    if (-not $m.Success -or $Stages.Count -ne 3) { return $false }
    foreach ($n in 1..3) {
        if (-not $Stages.ContainsKey($n) -or $Stages[$n] -cnotmatch '^[a-f0-9]{40}$') { return $false }
    }
    return ($Stages[1].StartsWith($m.Groups[1].Value,[StringComparison]::Ordinal) -and
        $Stages[3].StartsWith($m.Groups[2].Value,[StringComparison]::Ordinal))
}

function Write-LarpGitBlob {
    param([string]$Sha, [string]$Destination)
    if ($Sha -cnotmatch '^[a-f0-9]{40}$') { throw 'Invalid Git blob identity.' }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = (Get-Command git -CommandType Application -ErrorAction Stop).Source
    $start.Arguments = "cat-file blob $Sha"
    $start.WorkingDirectory = (Get-Location).ProviderPath
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $proc = [Diagnostics.Process]::Start($start)
    try {
        $out = [IO.File]::Create($Destination)
        try { $proc.StandardOutput.BaseStream.CopyTo($out) } finally { $out.Dispose() }
        $err = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0) { throw "git cat-file failed: $err" }
    } finally { $proc.Dispose() }
    if ((Invoke-Checked git @('hash-object','--no-filters',$Destination)).Trim() -cne $Sha) {
        throw 'Extracted source preimage does not match stage 2.'
    }
}

function Assert-LarpFrozenPortResult {
    param([int]$Number,[string]$Path,[string]$Source)
    $Source = $Source.Replace("`r`n","`n")
    if ($Number -eq 1642 -and $Path -ceq 'crates/larp-gpu/src/pipeline/make.rs') {
        if ([regex]::Matches($Source,'dropped_frame: AtomicU64::new\(u64::MAX\)').Count -ne 2 -or
            $Source -cmatch '\bdropped_once\b|\bBoostGuard\b|\bBOOSTED_REQUESTED\b') {
            throw '#1642 retry state or obsolete worker-boost duplication.'
        }
        foreach ($required in @('boost_on_pop(lock, mark, &p','raised = after_made(lock, mark, raised);',
            'with_compile_gate_bypass','fn out_of_order_budget_misses_preserve_earliest_frame',
            'fn frame_budget_exhausts_within_frame_and_resets_next_frame')) {
            if (-not $Source.Contains($required)) { throw "#1642 missing invariant: $required" }
        }
    }
    if ($Number -eq 2843 -and $Path -ceq 'crates/larp-gpu/src/pipeline/manifest.rs') {
        Assert-LarpNvidiaManifestIdentity $Source
        foreach ($required in @('"LARP_TRACY_FINE"','"LARP_TRACY_WAIT"','"LARP_FRAME_RATE"')) {
            if (-not $Source.Contains($required)) { throw "#2843 missing runtime exclusion: $required" }
        }
    }
    if ($Number -eq 1955 -and $Path -ceq 'crates/larp-hle/src/modules/audio.rs') {
        if ($Source -cnotmatch '(?s)decoder_thread\(std::thread::Builder::new\(\)\s*\.name\("larp XMA decoder"\.into\(\)\)\s*\.spawn\(move \|\| \{\s*super::float_mode::console_float_mode\(\);') {
            throw '#1955 lost decoder placement wrapper or FTZ/DAZ initialization.'
        }
        foreach ($required in @('fn releasing_the_contexts_drops_carries_and_reusable_buffers',
            'fn xma_pool_never_retains_more_than_the_context_limit')) {
            if (-not $Source.Contains($required)) { throw "#1955 missing regression: $required" }
        }
    }
    if ($Number -eq 3157 -and $Path -ceq 'crates/larp-gpu/src/pipeline/manifest.rs') {
        Assert-LarpNvidiaManifestIdentity $Source
        $list = [regex]::Match($Source,'(?ms)^const RUNTIME_ONLY: \[&str; ([0-9]+)\] = \[\n(.*?)^\];')
        if (-not $list.Success) { throw '#3157 missing runtime-only array.' }
        $names = @([regex]::Matches($list.Groups[2].Value,'"([A-Z0-9_]+)"') | ForEach-Object { $_.Groups[1].Value })
        if ([int]$list.Groups[1].Value -ne $names.Count -or @($names | Select-Object -Unique).Count -ne $names.Count) {
            throw '#3157 invalid or duplicate runtime-only manifest entries.'
        }
        foreach ($required in @('LARP_DLSS_NR','LARP_DLSS_NR_PATH','LARP_TRACY_FINE','LARP_TRACY_WAIT','LARP_FRAME_RATE')) {
            if ($required -cnotin $names) { throw "#3157 lost runtime-only identity exclusion: $required" }
        }
    }
    if ($Number -eq 1643 -and $Path -ceq 'crates/larp-gpu/src/pipeline/make.rs') {
        if ($Source -cnotmatch 'frame <= dropped_frame \|\| \(multi_drop_mesh && is_mesh\)' -or
            $Source -cnotmatch 'fn mesh_pipelines_skip_in_flight_across_frames_only_when_multi_drop_enabled') {
            throw '#1643 lost mesh-only multi-drop or regression coverage.'
        }
    }
}

function Resolve-LarpFrozenPort {
    param([int]$PrNumber,[string]$MigrationRoot)
    if ($PrNumber -notin @(1108,1955,2843,3157,1642,1643)) { return $false }
    $freezePath = Join-Path $MigrationRoot 'frozen-inputs.json'
    if (-not (Test-Path -LiteralPath $freezePath -PathType Leaf)) { return $false }
    $freeze = Get-Content -LiteralPath $freezePath -Raw | ConvertFrom-Json
    $pin = @($freeze.prs | Where-Object number -eq $PrNumber)
    if ($pin.Count -ne 1 -or (Invoke-Checked git @('rev-parse','MERGE_HEAD')).Trim() -cne $pin[0].commit -or
        (Invoke-Checked git @('rev-parse','refs/remotes/origin/main')).Trim() -cne $freeze.main) { return $false }
    if ($PrNumber -eq 1643) {
        # The archived PR is stacked. Use only the exact single-commit delta.
        $parent = @($freeze.prs | Where-Object number -eq 1642)
        if ($parent.Count -ne 1 -or (Invoke-Checked git @('rev-parse',"$($pin[0].commit)^")).Trim() -cne $parent[0].commit) { return $false }
        $original = ((Invoke-Checked git @('diff','--no-ext-diff','--full-index','--no-renames',$parent[0].commit,$pin[0].commit)) -join "`n") + "`n"
        $adapted = $original
    } else {
        $original = [IO.File]::ReadAllText((Join-Path $MigrationRoot "larpcity-larp-PR$PrNumber.patch"))
        $adapted = [IO.File]::ReadAllText((Join-Path $MigrationRoot "ports\PR$PrNumber-frozen.patch"))
    }
    $conflicts = @{}
    foreach ($row in @(Invoke-Checked git @('ls-files','--unmerged'))) {
        if ($row -cnotmatch '^100644 ([a-f0-9]{40}) ([123])\t((?:crates|apps|tools)/[A-Za-z0-9_./-]+\.rs)$') { return $false }
        $sha = $Matches[1]; $stage = [int]$Matches[2]; $path = $Matches[3]
        if ($path.Contains('..')) { return $false }
        if (-not $conflicts.ContainsKey($path)) { $conflicts[$path] = @{} }
        if ($conflicts[$path].ContainsKey($stage)) { return $false }
        $conflicts[$path][$stage] = $sha
    }
    if (-not $conflicts.Count) { return $false }
    $sections = @{}
    foreach ($path in $conflicts.Keys) {
        $before = Get-LarpFrozenPatchSection $original $path
        $repair = Get-LarpFrozenPatchSection $adapted $path
        if (-not $before -or -not (Test-LarpFrozenPortStages $before $conflicts[$path])) { return $false }
        if ($PrNumber -eq 3157 -and $path -ceq 'crates/larp-gpu/src/overlay/perf.rs') {
            # #1012/#1013 replaced this text sampler. The only incoming
            # source change is the three-line NR telemetry row, ported
            # explicitly into the painted panels after the merge.
            if ([regex]::Matches($before,'(?m)^\+(?!\+\+ )').Count -ne 3 -or
                [regex]::Matches($before,'(?m)^-(?!-- )').Count -ne 0 -or
                $before -cnotmatch 'rows\.push\(line\("DLSS 5", nr, Tone::Value\)\)') { return $false }
            $sections[$path] = ''
        } else {
            if (-not $repair) { return $false }
            $sections[$path] = $repair
        }
    }
    # Work on exact stage-2 bytes in a separate directory; only update the real
    # merge index when every conflicting path passes strict apply and invariants.
    $scratch = Join-Path ([IO.Path]::GetTempPath()) ('larp-frozen-repair-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($scratch)
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        foreach ($path in $conflicts.Keys) {
            $local = Join-Path $scratch $path
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $local))
            Write-LarpGitBlob $conflicts[$path][2] $local
            if ($PrNumber -eq 3157 -and $path -ceq 'crates/larp-gpu/src/overlay/perf.rs') {
                $current = [IO.File]::ReadAllText($local)
                if ($current -cnotmatch 'super::painted::' -or $current -cmatch 'mod sampler\s*\{|crate::dlssnr::perf_line\(') { return $false }
                continue
            }
            $patch = Join-Path $scratch 'repair.patch'
            [IO.File]::WriteAllText($patch,$sections[$path],$utf8)
            $applyArgs = @('-C',$scratch,'apply','--check','--',$patch)
            if (-not (Test-LarpGitApply -Arguments $applyArgs)) {
                Write-Host "Frozen #$PrNumber port no longer matches $path; normal reviewed resolver will handle it."
                return $false
            }
            Invoke-Checked git @('-C',$scratch,'apply','--',$patch) | Out-Host
            if (-not (Test-LarpGitApply -Arguments @('-C',$scratch,'apply','--reverse','--check','--',$patch))) {
                throw "Frozen #$PrNumber port failed reverse verification: $path."
            }
            Assert-LarpFrozenPortResult $PrNumber $path ([IO.File]::ReadAllText($local))
        }
        foreach ($path in $conflicts.Keys) {
            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
            [IO.File]::Copy((Join-Path $scratch $path),$full,$true)
            Invoke-Checked git @('add','--',$path) | Out-Host
        }
        Assert-LarpMergeResolved
        Write-Host "Resolved #$PrNumber using frozen source-aware port; exact incoming stages verified."
        return $true
    } finally { Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue }
}

# Complete the #3157 feature port after its native merge. Never reintroduce
# the removed text sampler or drop NR timing from the painted medium HUD.
function Invoke-LarpFrozenNrOverlayPort {
    param([string]$MigrationRoot,[string[]]$GitIdentity)
    $freezePath = Join-Path $MigrationRoot 'frozen-inputs.json'
    if (-not (Test-Path -LiteralPath $freezePath -PathType Leaf)) { return }
    $freeze = Get-Content -LiteralPath $freezePath -Raw | ConvertFrom-Json
    $nr = @($freeze.prs | Where-Object number -eq 3157)
    if ($nr.Count -ne 1 -or (Invoke-Checked git @('rev-parse','refs/remotes/origin/main')).Trim() -cne $freeze.main -or
        (Invoke-Checked git @('rev-parse','refs/remotes/origin/pr/3157')).Trim() -cne $nr[0].commit) { return }
    Invoke-Checked git @('merge-base','--is-ancestor',$nr[0].commit,'HEAD') | Out-Null
    Assert-LarpFrozenPortResult 3157 'crates/larp-gpu/src/pipeline/manifest.rs' ([IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('crates/larp-gpu/src/pipeline/manifest.rs')))
    $perf = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('crates/larp-gpu/src/overlay/perf.rs'))
    if ($perf -cnotmatch 'super::painted::' -or $perf -cmatch 'mod sampler\s*\{|crate::dlssnr::perf_line\(') {
        throw 'Unexpected #3157 HUD source; reconcile the NR status port with the painted panels.'
    }
    $patch = Join-Path $MigrationRoot 'ports\PR3157-painted-nr.patch'
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp,[IO.File]::ReadAllText($patch).Replace("`r`n","`n"),[Text.UTF8Encoding]::new($false))
        if (Test-LarpGitApply -Arguments @('apply','--reverse','--check','--index','--',$tmp)) {
            Write-Host 'Painted NR status port already present.'
            return
        }
        Invoke-Checked git @('apply','--check','--index','--',$tmp) | Out-Host
        Invoke-Checked git @('apply','--index','--',$tmp) | Out-Host
        Assert-LarpMergeResolved
        Invoke-Checked git ($GitIdentity + @('commit','-m','Port #3157 NR status into painted F9 panels')) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}
