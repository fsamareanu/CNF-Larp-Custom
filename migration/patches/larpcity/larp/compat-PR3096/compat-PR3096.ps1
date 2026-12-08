#Requires -Version 5.1
function Invoke-LarpShadowAtlasPort {
    param([string]$MigrationRoot,[string[]]$GitIdentity)
    $pin = 'c45ddd142974c1ace97c4f1b83febaaff35859e0'
    if ((Invoke-Checked git @('rev-parse','refs/remotes/origin/pr/3096')).Trim() -cne $pin) { throw '#3096 head changed; review and refresh the archived port.' }
    $archive = Join-Path $MigrationRoot 'patches/larpcity/larp/PR3096.patch'
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp,[IO.File]::ReadAllText($archive).Replace("`r`n","`n"),[Text.UTF8Encoding]::new($false))
        if ((Invoke-Checked git @('hash-object','--no-filters',$tmp)).Trim() -cne '97771a14343e98ac98c49d67c96a3595ff863363') { throw '#3096 archived patch identity mismatch.' }
        if (Test-LarpGitApply -Arguments @('apply','--reverse','--check','--index','--',$tmp)) {
            Write-Host '#3096 already present in full.'
            return
        }
        # Never split this patch: all atlas writers and readers use the same byte layout.
        Invoke-Checked git @('apply','--check','--index','--',$tmp) | Out-Host
        Invoke-Checked git @('apply','--index','--',$tmp) | Out-Host
        Assert-LarpMergeResolved
        Invoke-Checked git @('diff','--cached','--check') | Out-Host
        Invoke-Checked git ($GitIdentity + @('commit','-m','Port #3096 RT local shadow atlas layout','-m',"Source: larpcity/larp PR #3096 at $pin")) | Out-Host
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}
