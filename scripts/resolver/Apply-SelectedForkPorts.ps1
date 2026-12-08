# Targeted ports: retain LARP's current architecture and reviewed fork provenance.
function Apply-ReviewedForkPatch {
    param([string]$Patch, [scriptblock]$Adapt)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        $text = [IO.File]::ReadAllText($Patch).Replace("`r`n", "`n")
        if ($Adapt) { $text = & $Adapt $text }
        [IO.File]::WriteAllText($tmp, $text, [Text.UTF8Encoding]::new($false))
        Invoke-Checked git @('apply', '--cached', '--check', '-C1', $tmp) | Out-Host
        Invoke-Checked git @('apply', '--cached', '-C1', $tmp) | Out-Host
        $changed = @(Invoke-Checked git @('diff', '--cached', '--name-only'))
        if ($changed.Count -eq 0) { throw "No changes from $Patch" }
        Invoke-Checked git (@('restore', '--worktree', '--') + $changed) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Invoke-SelectedForkPorts {
    param([string[]]$GitIdentity, [string]$RepoRoot, $Audit, [hashtable]$ForkHeads, [hashtable]$ReviewedHeads)
    $gpu = 'crates/larp-gpu/src'
    $ids = @{
        'HDR10 PQ' = 'fork-c1b903f36dedec2bd14ef5f8d8454bbbc4148a52'; PR197 = 'fork-pr-197'
        PR108 = 'fork-pr-108'; '9621280' = 'fork-96212805248c2b83531fc4c0b1dab54c24e73082'
    }
    foreach ($item in @('HDR10 PQ', 'PR197', 'PR108', '9621280')) {
        if (-not (Test-LarpRetainIntegration $ids[$item] $Audit $GitIdentity $RepoRoot)) { continue }
        if ($item -match '^PR(197|108)$') {
            $number = [int]$Matches[1]
            if ($ForkHeads[$number] -cne $ReviewedHeads[$number]) {
                throw "Fork PR #$number changed to $($ForkHeads[$number]); refresh its targeted port before building."
            }
        }
        Write-Host "Porting selected fork change: $item"
        try {
            switch ($item) {
                'HDR10 PQ' {
                    Apply-ReviewedForkPatch (Join-Path $RepoRoot 'patches/standalone/RicerBoy/DropItLikeItsHot/compat-c1b903f36dedec2bd14ef5f8d8454bbbc4148a52/compat-c1b903f36dedec2bd14ef5f8d8454bbbc4148a52.patch')
                    $source = 'c1b903f36dedec2bd14ef5f8d8454bbbc4148a52'
                }
                'PR197' {
                    . (Join-Path $RepoRoot 'scripts/compatibility/RicerBoy/DropItLikeItsHot/compat-PR197/compat-PR197.ps1')
                }
                'PR108' {
                    . (Join-Path $RepoRoot 'scripts/compatibility/RicerBoy/DropItLikeItsHot/compat-PR108/compat-PR108.ps1')
                }
                '9621280' {
                    . (Join-Path $RepoRoot 'scripts/compatibility/standalone/RicerBoy/DropItLikeItsHot/compat-96212805248c2b83531fc4c0b1dab54c24e73082/compat-96212805248c2b83531fc4c0b1dab54c24e73082.ps1')
                }
            }
            if (@(Invoke-Checked git @('ls-files', '-u')).Count -ne 0) { throw 'Unmerged index entries remain' }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Invoke-Checked git ($GitIdentity + @('commit', '-m', "Port DropItLikeItsHot $item", '-m', "Adapted from RicerBoy/DropItLikeItsHot@$source (GPL-3.0-or-later).")) | Out-Host
        } catch {
            $portError = $_
            Invoke-LarpLoggedCommand git @('diff', '--cached', '--stat')
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "Could not port $item. No build or install attempted. $portError"
        }
    }
}
