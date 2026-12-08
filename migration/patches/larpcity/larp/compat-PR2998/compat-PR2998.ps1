#Requires -Version 5.1
function Assert-LarpFogShadowRules {
    param([string]$Source,[switch]$IncludeFog)
    foreach ($key in @('40c3_10aa_bce1_82f4','342a_9848_c7dc_1377')) {
        if ([regex]::Matches($Source,"fnv:\s*0x$key\b").Count -ne 2) {
            throw "#3096 writer rule count changed for $key. Review before adding fog rules."
        }
    }
    $fog = [regex]::Matches($Source,'fnv:\s*0x344d95a200f626b7\b').Count
    if ($IncludeFog) {
        if ($fog -ne 4 -or [regex]::Matches($Source,'include!\("fog_tile_bounds\.rs"\)').Count -ne 1) {
            throw '#2998 incomplete or duplicate fog rules.'
        }
    } elseif ($fog -ne 0) { throw '#2998 overlapping or partially present fog rules; review before applying.' }
}

function Invoke-LarpFogBoundsPort {
    param([string]$MigrationRoot,[string[]]$GitIdentity)
    $pin = '1205bba80484faaed037e4627dd40ec51ed4fafc'
    if ((Invoke-Checked git @('rev-parse','refs/remotes/origin/pr/2998')).Trim() -cne $pin) {
        throw '#2998 head changed; review and refresh the archive.'
    }
    $archive = Join-Path $MigrationRoot 'patches/larpcity/larp/compat-PR2998/compat-PR2998-after-3096.patch'
    $code = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('crates/larp-shader/src/emit/by_hash/code.rs')
    if (Invoke-Checked git @('status','--porcelain')) { throw 'Clean source required before #2998.' }
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp,[IO.File]::ReadAllText($archive).Replace("`r`n","`n"),[Text.UTF8Encoding]::new($false))
        if ((Invoke-Checked git @('hash-object','--no-filters',$tmp)).Trim() -cne 'a36265f548fe2948e1cd6e3e41271ae7e59fc191') {
            throw '#2998 archived port identity mismatch.'
        }
        if (Test-LarpGitApply -Arguments @('apply','--reverse','--check','--index','--',$tmp)) {
            Assert-LarpFogShadowRules ([IO.File]::ReadAllText($code)) -IncludeFog
            Write-Host '#2998 already present in full.'
            return
        }
        Assert-LarpFogShadowRules ([IO.File]::ReadAllText($code))
        Invoke-Checked git @('apply','--check','--index','--',$tmp) | Out-Host
        try {
            Invoke-Checked git @('apply','--index','--',$tmp) | Out-Host
            Assert-LarpFogShadowRules ([IO.File]::ReadAllText($code)) -IncludeFog
            Assert-LarpMergeResolved
            Invoke-Checked git @('diff','--cached','--check') | Out-Host
            Invoke-Checked git ($GitIdentity + @('commit','-m','Port #2998 atmospheric fog bounds after #3096','-m',"Source: larpcity/larp PR #2998 at $pin")) | Out-Host
        } catch {
            Invoke-Checked git @('reset','--hard','HEAD') | Out-Host
            throw
        }
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}
