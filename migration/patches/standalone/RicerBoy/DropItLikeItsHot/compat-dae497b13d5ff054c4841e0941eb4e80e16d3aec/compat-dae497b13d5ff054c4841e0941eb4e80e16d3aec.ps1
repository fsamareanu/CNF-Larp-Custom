function Apply-LarpTexturePort {
    param([string]$Commit)
    # Use the exact pinned fork diff for the texture implementation, its tests, the host drain,
    # and the new cullfirst module. Exclude the one hunk touching #1534's scratch-buffer code.
    $paths = @(
        'crates/larp-gpu/src/cullfirst.rs',
        'crates/larp-gpu/src/host.rs',
        'crates/larp-gpu/src/lib.rs',
        'crates/larp-gpu/src/texevents.rs',
        'crates/larp-gpu/src/texlevels.rs',
        'crates/larp-gpu/src/texture.rs'
    )
    $diff = (Invoke-Checked git (@('diff', '--no-ext-diff', '--no-color', '--full-index', '--binary', "${Commit}^", $Commit, '--') + $paths)) -join "`n"
    $diff += "`n"
    # Match a complete hunk, including its context. Keep all other hunks byte-for-byte.
    $pattern = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
    $hunks = @([regex]::Matches($diff, $pattern) | Where-Object {
        $_.Value.Contains('fn with_runs<R>') -and $_.Value.Contains('let mut missing = 0;')
    })
    if ($hunks.Count -ne 1) { throw 'Unexpected texture patch layout; expected exactly one with_runs hunk.' }
    $diff = $diff.Remove($hunks[0].Index, $hunks[0].Length)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp, $diff, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp) | Out-Host
        Invoke-Checked git (@('restore', '--worktree', '--') + $paths) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }

    $tex = 'crates/larp-gpu/src/texevents.rs'
    # A separate comment hunk can already have been applied by git.
    # The operational edits are independent of prose; restrict them to with_runs.
    $texPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex)
    $texRaw = [IO.File]::ReadAllText($texPath)
    $texLf = $texRaw.Replace("`r`n", "`n")
    $runPattern = '(?ms)^fn with_runs<R>\([^\n]*\n.*?^\}'
    $runMatches = [regex]::Matches($texLf, $runPattern)
    if ($runMatches.Count -ne 1) { throw 'Expected exactly one with_runs function' }
    $run = $runMatches[0].Value
    $updated = $run
    $attribute = '        #[cfg_attr(not(feature = "diagnostics"), allow(unused_mut))]' + "`n"
    if ($updated.Contains($attribute)) { $updated = $updated.Replace($attribute, '') }
    $oldMissing = @'
                #[cfg(feature = "diagnostics")]
                {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $newMissing = @'
                if cfg!(feature = "diagnostics") || filled_on() {
                    missing += (len as u64).saturating_sub(crate::texture::mapped_bytes(from as *const u8, len));
                }
'@
    $oldMissing = $oldMissing.Replace("`r`n", "`n")
    $newMissing = $newMissing.Replace("`r`n", "`n")
    if ($updated.Contains($oldMissing)) { $updated = $updated.Replace($oldMissing, $newMissing) }
    if (-not $updated.Contains($newMissing) -or -not $updated.Contains('let mut missing = 0;') -or
        -not $updated.Contains('shrink_read_scratch(&mut read)') -or -not $updated.Contains('MAX_RETAINED_READ')) {
        throw 'The filled-level read accounting or PR 1534 scratch-buffer invariant is missing'
    }
    if ($updated -cne $run) { Edit-LarpSource $tex $run $updated }
    # Use existing containers rather than add fields to every Shader constructor (#1108).
    $old = @'
    if hashes.is_empty() {
        return None;
    }
    shaders
'@
    $new = @'
    if hashes.is_empty() {
        return None;
    }
    if crate::cullfirst::on() && shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
        return None;
    }
    shaders
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' $old $new
    # Critical culling chains bypass the budget entirely. Keep all existing branches for other pipelines.
    $old = @'
        start(p, REQUESTED);
        match budgeted_wait(
'@
    $new = @'
        start(p, REQUESTED);
        if crate::cullfirst::on() && p.shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
            wait_for(p, frame);
            return p.made.get()?.as_ref();
        }
        match budgeted_wait(
'@
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' $old $new
    # The PR #1534 retained-scratch cap must still be present after the port.
    $texText = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($tex))
    foreach ($marker in @('MAX_RETAINED_READ', 'shrink_read_scratch(&mut read)', 'filled_watch()', 'q.remakes')) {
        if (-not $texText.Contains($marker)) { throw "Missing texture invariant: $marker" }
    }
}
