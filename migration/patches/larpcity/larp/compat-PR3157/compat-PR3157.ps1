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
    $patch = Join-Path $MigrationRoot 'patches/larpcity/larp/compat-PR3157/compat-PR3157-painted-nr.patch'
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
