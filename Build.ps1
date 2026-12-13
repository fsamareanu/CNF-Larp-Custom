#Requires -Version 7.4
[CmdletBinding()]
param(
    [string]$Output = (Join-Path $PSScriptRoot 'build'),
    [string]$LarpZip,
    [string]$DilihZip,
    [switch]$SourceOnly,
    [switch]$Test
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Output = [IO.Path]::GetFullPath($Output, $PWD.Path)
if (Test-Path -LiteralPath $Output) { throw "Use a fresh output directory: $Output" }
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Output))
if ($drive.Name -like 'D:*' -and $drive.AvailableFreeSpace -lt 730GB) { throw 'Reserve 700 GiB plus build space on D:' }
$lock = Get-Content "$PSScriptRoot/configuration/stack.json" -Raw | ConvertFrom-Json
$src = Join-Path $Output 'source'
$patches = Join-Path $Output 'patches'
New-Item -ItemType Directory -Path $src,$patches | Out-Null
function Assert-Equal($Actual, $Expected, $Label) {
    if ($Actual -cne $Expected) { throw "$Label mismatch: $Actual expected $Expected" }
}
function Get-Archive($Info, $Local, $Name) {
    if (!$Local) {
        $Local = Join-Path $Output "$Name.zip"
        Invoke-WebRequest -Uri $Info.zip -OutFile $Local
    }
    $file = (Resolve-Path -LiteralPath $Local).Path
    Assert-Equal (Get-FileHash -LiteralPath $file).Hash $Info.sha256 $Name
    return $file
}
git init -q $src
git -C $src config core.autocrlf true
git -C $src config diff.algorithm myers
git -C $src config diff.context 3
git -C $src config diff.mnemonicPrefix false
git -C $src config diff.noprefix false
foreach ($source in $lock.base,$lock.dilih) {
    git -C $src fetch --no-tags --depth=1 $source.url "refs/tags/$($source.tag)"
    Assert-Equal (git -C $src rev-parse 'FETCH_HEAD^{commit}') $source.commit $source.tag
    git -C $src update-ref "refs/tags/$($source.tag)" $source.commit
}
$base = $lock.base.commit
$donor = $lock.dilih.commit
git -C $src checkout -q --detach $base
# Export upstream deltas locally. Never publish source archives or shader deletions.
foreach ($stage in $lock.series) {
    $file = Join-Path $patches "$($stage.name).patch"
    $paths = @($stage.paths)
    $opts = @('--no-renames','--no-ext-diff','--no-textconv','--binary','--full-index',"--output=$file")
    if ($stage.name -eq '08-exact') {
        # Include removals. DILIH wins every overlap except repository administration.
        git -C $src diff @opts (git -C $src write-tree) $donor -- @paths
    } else {
        git -C $src diff @opts --diff-filter=AM $base $donor -- @paths
    }
    Assert-Equal (Get-FileHash -LiteralPath $file).Hash $stage.sha256 $stage.name
    git -C $src apply --index --whitespace=nowarn $file
    Assert-Equal (git -C $src write-tree) $stage.tree $stage.name
    Write-Host "$($stage.name) verified $($stage.tree)"
}
git -C $src diff --cached --exit-code $donor -- . ':!AGENTS.md' ':!.github' ':!.githooks'
git -C $src diff --exit-code
Get-ChildItem $patches -Filter '*.patch' | Get-FileHash | ConvertTo-Json | Set-Content "$Output/replay.json"
if ($SourceOnly) { return }
if (!$IsWindows) { throw 'The native build requires Windows x64.' }
$baseZip = Get-Archive $lock.base $LarpZip 'larp'
$runtimeZip = Get-Archive $lock.dilih $DilihZip 'dilih'
& "$PSScriptRoot/scripts/Compile.ps1" -Source $src -Output $Output -Test:$Test
& "$PSScriptRoot/scripts/Package.ps1" -Output $Output -BaseZip $baseZip -RuntimeZip $runtimeZip
