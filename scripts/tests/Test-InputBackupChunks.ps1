#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../resolver/InputBackup.ps1')
$root = Join-Path ([IO.Path]::GetTempPath()) ('larp-chunk-test-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
try {
    $source = Join-Path $root 'inputs-test.bundle'
    $bytes = New-Object byte[] 1031
    for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = [byte]($i % 251) }
    [IO.File]::WriteAllBytes($source,$bytes)
    $parts = Join-Path $root 'parts'
    Split-LarpInputBundle $source $parts -PartBytes 256
    $out = Join-Path $root 'reconstructed.bundle'
    Join-LarpInputBundle $parts $out -ExpectedName 'inputs-test.bundle'
    if ((Get-FileHash $out).Hash -ne (Get-FileHash $source).Hash) { throw 'Round trip mismatch' }
    $p = Join-Path $parts 'part-000001.bin'
    $saved = [IO.File]::ReadAllBytes($p)
    $saved[0] = $saved[0] -bxor 1
    [IO.File]::WriteAllBytes($p,$saved)
    $rejected = $false
    $bad = Join-Path $root 'bad.bundle'
    try { Join-LarpInputBundle $parts $bad -ExpectedName 'inputs-test.bundle' } catch { $rejected = $true }
    if (-not $rejected -or (Test-Path $bad)) { throw 'Corrupt chunk accepted' }
    $saved[0] = $saved[0] -bxor 1
    [IO.File]::WriteAllBytes($p,$saved)
    Remove-Item -LiteralPath $p
    $rejected = $false
    try { Join-LarpInputBundle $parts $bad -ExpectedName 'inputs-test.bundle' } catch { $rejected = $true }
    if (-not $rejected -or (Test-Path $bad)) { throw 'Missing chunk accepted' }
    Write-Host 'Chunk round trip, corrupted chunk and missing chunk tests passed.'
} finally { Remove-Item -LiteralPath $root -Recurse -Force }
