#Requires -Version 7.4
# Private runtime inputs from https://github.com/RicerBoy/DropItLikeItsHot/releases/tag/v1.4.1
# Read the embedded blocks as data only. Never run the donor executable.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$Output
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Archive = (Get-Item -LiteralPath $Archive).FullName
$Output = [IO.Path]::GetFullPath($Output, $PWD.Path)
$expected = 'B56F969F8A7409AB5228EAAD29E9DE359F7DBD6FBB2C1B2FDB219577C6B2A1B2'
if ((Get-FileHash -LiteralPath $Archive).Hash -ne $expected) { throw 'DILIH 1.4.1 archive SHA-256 mismatch' }
$dest = Join-Path $Output 'cache/pipelines'
foreach ($path in $Output, (Join-Path $Output 'cache'), $dest) {
    if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Refusing linked directory $path"
    }
}
$null = [IO.Directory]::CreateDirectory($dest)
$temp = Join-Path $Output ("private-tables-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $temp
$data = Join-Path $temp 'donor.data'
$stage = Join-Path $temp 'tables'
$null = New-Item -ItemType Directory -Path $stage
$added = [Collections.Generic.List[string]]::new()
try {
    $zip = [IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('dilih-stable/bin/larp.exe'), $data)
    } finally { $zip.Dispose() }
    & node "$PSScriptRoot/Tables.cjs" $data $stage
    if ($LASTEXITCODE -ne 0) { throw 'Table extraction failed' }
    $files = @(Get-ChildItem -LiteralPath $stage -File)
    if ($files.Count -ne 5) { throw 'Incomplete private table set' }
    # Check all conflicts before installing anything. Preserve identical inputs.
    foreach ($file in $files) {
        $target = Join-Path $dest $file.Name
        if (Test-Path -LiteralPath $target) {
            if (((Get-Item -Force -LiteralPath $target).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                (Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
                throw "Refusing to replace $target"
            }
        }
    }
    foreach ($file in $files) {
        $target = Join-Path $dest $file.Name
        if (!(Test-Path -LiteralPath $target)) {
            [IO.File]::Copy($file.FullName, $target, $false)
            $added.Add($target)
        }
        if ((Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
            throw "Verification failed for $target"
        }
    }
    Write-Output "Verified 5 DILIH tables in $dest ($($added.Count) added)"
} catch {
    foreach ($target in $added) { Remove-Item -LiteralPath $target }
    throw
} finally {
    # Only remove files in the fresh scratch directory owned by this invocation.
    foreach ($file in Get-ChildItem -LiteralPath $stage -File) { Remove-Item -LiteralPath $file.FullName }
    if (Test-Path -LiteralPath $data) { Remove-Item -LiteralPath $data }
    [IO.Directory]::Delete($stage)
    [IO.Directory]::Delete($temp)
}
