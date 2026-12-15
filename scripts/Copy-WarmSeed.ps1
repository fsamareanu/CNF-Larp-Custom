#Requires -Version 7.4
# Only for closed, isolated benchmark seeds. Never use links into a writable cache.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Seed,
    [Parameter(Mandatory)][string]$Identity,
    [Parameter(Mandatory)][string]$Output
)
$ErrorActionPreference = 'Stop'
$seedDir = Get-Item -LiteralPath $Seed
$dest = [IO.Path]::GetFullPath($Output, $PWD.Path)
$src = (Get-Item -LiteralPath "$Seed/cache").FullName
if ((Test-Path -LiteralPath $dest) -or $dest.StartsWith($seedDir.FullName + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a new isolated destination outside the seed.'
}
$expected = Get-Content -LiteralPath "$Seed/identity.json" -Raw | ConvertFrom-Json -AsHashtable
$actual = Get-Content -LiteralPath $Identity -Raw | ConvertFrom-Json -AsHashtable
$keys = 'adapter','driver','backend','pix','translation','pipeline','replacements'
foreach ($key in $keys) {
    $value = $actual[$key]
    if ($value -isnot [string] -or !$value.Trim() -or $value -cne $expected[$key]) {
        throw "Warm seed rejected for $key"
    }
}
if ($actual.Count -ne $keys.Count -or $expected.Count -ne $keys.Count) { throw 'Unknown identity fields' }
foreach ($key in 'translation','pipeline','replacements') {
    if ($actual[$key] -notmatch '^[0-9a-f]{64}$') { throw "Expected full digest for $key" }
}
$items = @(Get-Item -LiteralPath $Seed,$src) + @(Get-ChildItem -LiteralPath $src -Force -Recurse)
if ($items.Attributes | Where-Object { $_ -band [IO.FileAttributes]::ReparsePoint }) { throw 'Linked cache entry' }
$files = @($items | Where-Object { !$_.PSIsContainer })
if (!$files) { throw 'Empty seed' }
$bytes = ($files | Measure-Object Length -Sum).Sum
$volume = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($dest))
if ($volume.Name -like 'D:*' -and $volume.AvailableFreeSpace -lt (700GB + $bytes + 1GB)) { throw 'Reserve 700 GiB' }
[void](New-Item -ItemType Directory -Path $dest)
foreach ($file in $files) {
    $path = Join-Path "$dest/cache" ([IO.Path]::GetRelativePath($src, $file.FullName))
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::Copy($file.FullName, $path, $false)
    if ((Get-FileHash -LiteralPath $path).Hash -cne (Get-FileHash -LiteralPath $file.FullName).Hash) {
        throw 'Incomplete cache copy. Discard this destination.'
    }
}
# Only a complete copy receives an identity record.
$actual | ConvertTo-Json | Set-Content -LiteralPath "$dest/identity.json"
Write-Host "Verified $($files.Count) independent cache files."
