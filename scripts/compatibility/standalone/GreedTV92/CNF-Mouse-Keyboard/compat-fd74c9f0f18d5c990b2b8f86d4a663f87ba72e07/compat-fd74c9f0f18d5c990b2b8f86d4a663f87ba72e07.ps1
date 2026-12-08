param([string]$RepoRoot)

Enter-LarpBuildStage 'Integrate approved GreedTV92 wheelchair input fix'
$wheelchairPatch = Join-Path $RepoRoot 'patches/standalone/GreedTV92/CNF-Mouse-Keyboard/compat-fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07/compat-fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07.patch'
if (Test-LarpGitApply -Arguments @('apply','--reverse','--check','--index','--',$wheelchairPatch)) {
    Write-Host 'Wheelchair input patch already present in source.'
} else {
    Invoke-Checked git @('apply','--check','--index','--',$wheelchairPatch) | Out-Host
    Invoke-Checked git @('apply','--index','--',$wheelchairPatch) | Out-Host
    Assert-LarpMergeResolved
    Invoke-Checked git ($gitIdentity + @('commit','-m','Port wheelchair passenger input classification','-m','Source: GreedTV92/CNF-Mouse-Keyboard fd74c9f0f18d5c990b2b8f86d4a663f87ba72e07 (GPL-3.0-or-later).')) | Out-Host
}
