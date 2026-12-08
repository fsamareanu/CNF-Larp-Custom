#Requires -Version 5.1
[CmdletBinding()]
param([string]$MigrationRoot = $PSScriptRoot,[string]$FrozenInputs)
$ErrorActionPreference = 'Stop'
$MigrationRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($MigrationRoot)
if (-not $FrozenInputs) { $FrozenInputs = Join-Path $MigrationRoot 'frozen-inputs.json' }
. (Join-Path $MigrationRoot 'resolver/InputBackup.ps1')
$inputs = Get-Content -LiteralPath $FrozenInputs -Raw | ConvertFrom-Json
Assert-LarpPatchArchives $inputs $MigrationRoot
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('larp-backup-create-' + [guid]::NewGuid().ToString('N'))
try {
    Invoke-LarpBackupGit @('init','--bare','--quiet',$scratch) | Out-Null
    Restore-LarpInputRefs $inputs $MigrationRoot $scratch
    $bundle = Save-LarpInputBundle $inputs $MigrationRoot $scratch
    Write-Output $bundle
} finally { if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force } }
