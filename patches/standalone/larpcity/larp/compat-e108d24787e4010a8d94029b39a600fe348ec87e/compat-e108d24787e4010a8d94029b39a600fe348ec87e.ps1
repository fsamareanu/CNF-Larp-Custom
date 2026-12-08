#Requires -Version 5.1
param([string[]]$GitIdentity)

$patch = Join-Path $PSScriptRoot 'compat-e108d24787e4010a8d94029b39a600fe348ec87e.patch'
Invoke-LarpLoggedCommand git @('apply','--check','--index',$patch)
if ($LASTEXITCODE -eq 0) {
    Invoke-Checked git @('apply','--index',$patch)
} else {
    Invoke-Checked git @('apply','--3way','--index',$patch)
}
Assert-LarpMergeResolved
Invoke-Checked git @('diff','--cached','--check')
Invoke-Checked git ($GitIdentity + @('commit','-m','Restore thick 3D guest texture slab layout (#3845)',
    '-m','Regression: larpcity/larp e108d24787e4010a8d94029b39a600fe348ec87e. Diagnosis: https://github.com/larpcity/larp/issues/3845#issuecomment-7526634702.'))
