#Requires -Version 5.1
[CmdletBinding()]
param([string]$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),[string]$FrozenInputs)
$ErrorActionPreference = 'Stop'
$RepoRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RepoRoot)
if (-not $FrozenInputs) { $FrozenInputs = Join-Path $RepoRoot 'configuration/frozen-inputs.json' }
. (Join-Path $RepoRoot 'scripts/resolver/InputBackup.ps1')
$inputs = Get-Content -LiteralPath $FrozenInputs -Raw | ConvertFrom-Json
Assert-LarpPatchArchives $inputs $RepoRoot
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('larp-backup-create-' + [guid]::NewGuid().ToString('N'))
try {
    Invoke-LarpBackupGit @('init','--bare','--quiet',$scratch) | Out-Null
    Restore-LarpInputRefs $inputs $RepoRoot $scratch
    $bundle = Save-LarpInputBundle $inputs $RepoRoot $scratch
    Write-Output $bundle
} finally { if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force } }
