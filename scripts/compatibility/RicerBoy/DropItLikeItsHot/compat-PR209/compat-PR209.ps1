param([string]$RepoRoot)

Enter-LarpBuildStage 'Integrate approved DILIH #209 weather fix'
if (Test-LarpRetainIntegration "fork-$weatherCommit" $audit $gitIdentity $RepoRoot) {
    $weatherPatch = Join-Path $RepoRoot 'patches/RicerBoy/DropItLikeItsHot/compat-PR209/compat-PR209.patch'
    $weatherTmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($weatherTmp,[IO.File]::ReadAllText($weatherPatch).Replace("`r`n","`n"),[Text.UTF8Encoding]::new($false))
        if (Test-LarpGitApply -Arguments @('apply','--reverse','--check','--index','--',$weatherTmp)) {
            Write-Host 'DILIH #209 weather port already present.'
        } else {
            Invoke-Checked git @('apply','--check','--index','--',$weatherTmp) | Out-Host
            Invoke-Checked git @('apply','--index','--',$weatherTmp) | Out-Host
            Assert-LarpMergeResolved
            Invoke-Checked git ($gitIdentity + @('commit','-m','Port DILIH #209 dynamic weather and seasons','-m',"Source: RicerBoy/DropItLikeItsHot@$weatherCommit; original sov87 PR #209.")) | Out-Host
        }
    } finally { Remove-Item -LiteralPath $weatherTmp -Force -ErrorAction SilentlyContinue }
}
