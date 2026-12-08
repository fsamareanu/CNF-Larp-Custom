#Requires -Version 5.1
param([string[]]$GitIdentity)
$port = @(
    (Join-Path $PSScriptRoot 'compat-fd57ece24c0cdc07cedf6851964406d573a682c2-hooks.patch')
    (Join-Path $PSScriptRoot 'compat-fd57ece24c0cdc07cedf6851964406d573a682c2-modules.patch')
)
# Both patches enter the index atomically. Three-way fallback is reviewed with
# full preimage blobs and is allowed only if Git reports no unresolved paths.
Invoke-LarpLoggedCommand git (@('apply','--check','--index') + $port)
if ($LASTEXITCODE -eq 0) {
    Invoke-Checked git (@('apply','--index') + $port)
} else {
    Invoke-Checked git (@('apply','--3way','--index') + $port)
}
Assert-LarpMergeResolved
# F10 depends on the setting definitions and hooks from the base port.
$f10 = Join-Path $PSScriptRoot 'compat-fd57ece24c0cdc07cedf6851964406d573a682c2-f10.patch'
Invoke-Checked git @('apply','--3way','--index',$f10)
Assert-LarpMergeResolved
Invoke-Checked git @('diff','--cached','--check')
Invoke-Checked git ($GitIdentity + @('commit','-m','Port Rickestrickster enhanced Ray Reconstruction','-m','Source: fd57ece24c0cdc07cedf6851964406d573a682c2'))
