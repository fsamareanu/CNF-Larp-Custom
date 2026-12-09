#Requires -Version 5.1
<#
.SYNOPSIS
Installs the pinned CNF-Larp-Custom package and builds its executable from source.
.DESCRIPTION
Prompts for the installation, source checkout, and existing game folders.
Windows Package Manager installs missing build prerequisites. The NVIDIA
profile step can request administrator access. The installer never starts the game.
#>
[CmdletBinding()]
param(
    [string]$InstallDir,
    [string]$SourceDir,
    [string]$GameDir,
    [switch]$SkipNvidiaProfile
)

$ErrorActionPreference = 'Stop'

function Read-InstallPath {
    param([string]$Value, [string]$Label, [string]$Default)

    # Accept quoted paths pasted from Explorer, plus environment variables and relative paths.
    while ([string]::IsNullOrWhiteSpace($Value)) {
        if ($Default) {
            $Value = Read-Host "$Label [$Default]"
            if ([string]::IsNullOrWhiteSpace($Value)) { $Value = $Default }
        } else {
            $Value = Read-Host $Label
        }
    }
    $entered = [Environment]::ExpandEnvironmentVariables($Value.Trim().Trim('"'))
    if ([string]::IsNullOrWhiteSpace($entered)) { throw "$Label is empty." }
    $provider = $null
    $drive = $null
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
        $entered, [ref]$provider, [ref]$drive
    )
    if ($provider.Name -ne 'FileSystem') { throw "$Label must be a filesystem path." }
    return $resolved
}

function Invoke-RequiredCommand {
    param([string]$FilePath, [string[]]$CommandArguments)

    # Windows PowerShell does not turn native exit codes into terminating errors.
    & $FilePath @CommandArguments
    if ($LASTEXITCODE -ne 0) { throw "$FilePath exited with code $LASTEXITCODE." }
}

function Install-Prerequisite {
    param([string]$Id, [string[]]$ExtraArguments = @())

    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (!$winget) { throw 'Install App Installer (WinGet) from Microsoft Store and rerun, or install the prerequisites from docs/Installing.md.' }

    Write-Host "Installing prerequisite $Id"
    $wingetArguments = @('install', '--exact', '--id', $Id, '--source', 'winget',
        '--accept-package-agreements', '--accept-source-agreements')
    Invoke-RequiredCommand $winget.Source ($wingetArguments + $ExtraArguments)

    # New installers update the registry PATH. Refresh this shell without a restart.
    $env:Path = @(
        $env:Path
        [Environment]::GetEnvironmentVariable('Path', 'Machine')
        [Environment]::GetEnvironmentVariable('Path', 'User')
        (Join-Path $env:USERPROFILE '.cargo\bin')
    ) -join ';'
}

function Find-MsvcInstallation {
    param([string]$VsWhere)

    if (Test-Path -LiteralPath $VsWhere -PathType Leaf) {
        Invoke-RequiredCommand $VsWhere @('-latest', '-products', '*', '-requires',
            'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-property', 'installationPath')
    }
}

if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { throw 'Run this script in 64-bit PowerShell on Windows x64.' }

# Pin the ZIP and its matching source tree together so a fresh install cannot
# silently combine these runtime files and shaders with a newer upstream build.
$snapshot = '20261209-070501-404-b5102f7f0cac'
$sourceCommit = 'b5102f7f0cacf4db9e689946b5f32a279bc14c06'
$sourceTree = 'fcdefc43bf2c8c8965e45fd76667889e360f23c0'
$archiveHash = 'AF3235E9153632DDCB1D528E46B50A75156E5F533E55D540C80F3952E88D4DE3'
# The Git snapshot stores LF. The original Windows validation checkout used CRLF.
$lockHashes = @(
    '198DA7688F8E33B8CFBA4FC8DA367D0803025B151CB5588F9F1744B7C86B99DC'
    'D98AAF90EE0460B96E1BAA9E9834319461323417768EAECE74AFB02BBBC5AECC'
)
$archiveUrl = 'https://raw.githubusercontent.com/fsamareanu/CNF-Larp-Custom/8274d0f46621587ac7d359a85be0a25d771264f1/samples/extra/full-package.zip'
$remote = 'https://github.com/fsamareanu/CNF-Larp-Custom.git'
$toolchain = '1.98.1-x86_64-pc-windows-msvc'
$target = 'x86_64-pc-windows-msvc'

# Resolve and validate the three folders before installing tools or writing files.
$install = (Read-InstallPath $InstallDir 'New CNF-Larp installation folder' (Join-Path $env:LOCALAPPDATA 'CNF-Larp')).TrimEnd('\', '/')
$src = (Read-InstallPath $SourceDir 'Build source checkout folder' (Join-Path $env:LOCALAPPDATA "CNF-Larp-source-$snapshot")).TrimEnd('\', '/')
$game = Read-InstallPath $GameDir 'Game folder containing game_scarlett_master.exe'
if (!(Test-Path -LiteralPath (Join-Path $game 'game_scarlett_master.exe') -PathType Leaf)) {
    throw "game_scarlett_master.exe was not found in $game."
}
if ((Test-Path -LiteralPath $install) -or $install -match '^[A-Za-z]:$') {
    throw "The installation folder must be new: $install."
}
if ($src -match '^[A-Za-z]:$' -or $install -eq $src -or
    $src.StartsWith("$install\", [StringComparison]::OrdinalIgnoreCase) -or
    $install.StartsWith("$src\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose separate installation and source folders that do not contain one another.'
}

# Install missing native tools and locate the Visual Studio developer shell.
$vsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (!(Get-Command git.exe -ErrorAction SilentlyContinue)) { Install-Prerequisite 'Git.Git' }
$vs = Find-MsvcInstallation $vsWhere
if (!$vs) {
    $vsOptions = '--wait --passive --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --add Microsoft.VisualStudio.Component.Windows11SDK.26100'
    Install-Prerequisite 'Microsoft.VisualStudio.2022.BuildTools' @('--override', $vsOptions)
    $vs = Find-MsvcInstallation $vsWhere
}
if (!$vs) { throw 'The Visual Studio C++ build tools were not found. Check Desktop development with C++ in Visual Studio Installer and rerun.' }

# Prefer an explicit DXC override, otherwise use the pinned SDK's x64 compiler.
if (!$env:DXC) {
    $env:DXC = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin\10.0.26100.0\x64\dxc.exe'
    if (!(Test-Path -LiteralPath $env:DXC -PathType Leaf)) {
        Install-Prerequisite 'Microsoft.WindowsSDK.10.0.26100'
    }
}
if (!(Test-Path -LiteralPath $env:DXC -PathType Leaf)) {
    $env:DXC = Read-InstallPath '' 'Full path to your x64 dxc.exe'
}
if (!(Test-Path -LiteralPath $env:DXC -PathType Leaf)) { throw "DXC was not found at $env:DXC." }
Invoke-RequiredCommand $env:DXC @('--version')

if (!(Get-Command rustup.exe -ErrorAction SilentlyContinue)) { Install-Prerequisite 'Rustlang.Rustup' }
$git = (Get-Command git.exe -ErrorAction Stop).Source
$rustup = (Get-Command rustup.exe -ErrorAction Stop).Source
# Reuse the pinned Rust toolchain when it is already installed.
$installedToolchains = Invoke-RequiredCommand $rustup @('toolchain', 'list')
if (!($installedToolchains -match ('^' + [regex]::Escape($toolchain) + '(\s|$)'))) {
    Invoke-RequiredCommand $rustup @('toolchain', 'install', $toolchain, '--profile', 'minimal')
}
$cargo = (Get-Command cargo.exe -ErrorAction Stop).Source

# A retry can reuse a clean checkout of the exact snapshot. Never reset or
# overwrite an existing source directory with different contents.
if (!(Test-Path -LiteralPath $src)) {
    Invoke-RequiredCommand $git @('clone', '--config', 'core.autocrlf=false', '--single-branch',
        '--branch', "snapshots/source/$snapshot", $remote, $src)
} elseif (!(Test-Path -LiteralPath (Join-Path $src '.git'))) {
    throw "Choose a new source directory or an existing pinned Git checkout: $src."
}
$commit = Invoke-RequiredCommand $git @('-C', $src, 'rev-parse', 'HEAD')
$tree = Invoke-RequiredCommand $git @('-C', $src, 'rev-parse', 'HEAD^{tree}')
if ($commit -ne $sourceCommit -or $tree -ne $sourceTree) { throw 'The source checkout does not match the pinned package snapshot.' }
if (Invoke-RequiredCommand $git @('-C', $src, 'status', '--porcelain')) { throw "The source checkout has local changes: $src." }
if ((Get-FileHash -LiteralPath (Join-Path $src 'Cargo.lock') -Algorithm SHA256).Hash -notin $lockHashes) {
    throw 'Cargo.lock does not match the build snapshot.'
}

# Load the x64 compiler environment and reuse the validated release options.
& (Join-Path $vs 'Common7\Tools\Launch-VsDevShell.ps1') -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
Get-Command cl.exe, link.exe -ErrorAction Stop | Out-Null
$targetDir = Join-Path $src 'target'
$cargoArguments = @(
    "+$toolchain", 'rustc', '--locked', '--release', '--no-default-features',
    '--config', 'profile.release.opt-level=3', '--config', 'profile.release.debug=0',
    '--config', 'profile.release.debug-assertions=false', '--config', 'profile.release.strip=true',
    '-p', 'larp', '--bin', 'larp', '--target', $target, '--target-dir', $targetDir,
    '--', '-C', 'link-arg=/DEBUG:NONE'
)
Write-Host "Compiling LARP from $src"
Push-Location -LiteralPath $src
try { Invoke-RequiredCommand $cargo $cargoArguments } finally { Pop-Location }
$built = Join-Path $targetDir "$target\release\larp.exe"
if (!(Test-Path -LiteralPath $built -PathType Leaf)) { throw "The build did not produce $built." }

# Extract to a sibling staging folder. Publish the installation only after the
# ZIP, executable copy, and game path have been verified.
$parent = Split-Path -Parent $install
$staging = Join-Path $parent ('.cnf-larp-install-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $staging -Force | Out-Null
$zip = Join-Path $staging 'full-package.zip'
try {
    Write-Host 'Downloading and verifying the launcher package'
    $curl = (Get-Command curl.exe -ErrorAction Stop).Source
    Invoke-RequiredCommand $curl @('--fail', '--location', '--retry', '2', '--silent', '--show-error', '--output', $zip, $archiveUrl)
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $archiveHash) { throw 'The package SHA-256 did not match.' }
    Expand-Archive -LiteralPath $zip -DestinationPath $staging
    $package = Join-Path $staging 'full-package'
    $exeInPackage = Join-Path $package 'bin\larp.exe'
    Copy-Item -LiteralPath $built -Destination $exeInPackage
    $exeHash = (Get-FileHash -LiteralPath $built -Algorithm SHA256).Hash
    if ((Get-FileHash -LiteralPath $exeInPackage -Algorithm SHA256).Hash -ne $exeHash) { throw 'The copied executable SHA-256 did not match.' }

    # configure.cmd calls this same script. Provide the path directly to avoid
    # a duplicate prompt and the batch launcher's pause.
    & (Join-Path $package 'bin\configure.ps1') -GameDir $game
    if ((Get-Content -LiteralPath (Join-Path $package 'game-dir.txt') -Raw).Trim() -ne (Resolve-Path -LiteralPath $game).Path) {
        throw 'The configured game folder did not match.'
    }
    [IO.Directory]::Move($package, $install)
} catch {
    throw "Installation failed. Staging files are in '$staging'. $($_.Exception.Message)"
}
Remove-Item -LiteralPath $zip
Remove-Item -LiteralPath $staging

# Install the NVIDIA profile only after staging is complete. Elevate just the
# profile command and read back the result from the ordinary shell.
$larpExe = Join-Path $install 'bin\larp.exe'
Write-Host "Installed in $install"
Write-Host "larp.exe SHA-256 $exeHash"
if (!$SkipNvidiaProfile) {
    $answer = Read-Host 'Set the NVIDIA shader heap to 2048 MiB now? [Y/n]'
    if ($answer -match '^(y|yes)?$') {
        try {
            $profileProcess = Start-Process -FilePath $larpExe -ArgumentList @('nv-profile', '--mb', '2048') -Verb RunAs -WindowStyle Hidden -Wait -PassThru
            if ($profileProcess.ExitCode -ne 0) { throw "The elevated command exited with code $($profileProcess.ExitCode)." }
            $profileStatus = Invoke-RequiredCommand $larpExe @('nv-profile')
            $profileStatus | Write-Host
            if (($profileStatus -join "`n") -notmatch '(?i)shader heap\s+2048\s+MiB\b') {
                throw 'The NVIDIA profile did not report a 2048 MiB shader heap.'
            }
        } catch {
            Write-Warning "The package is installed, but the NVIDIA profile step needs attention. In an administrator PowerShell, run: & '$larpExe' nv-profile --mb 2048"
            throw
        }
    }
}
Write-Host "When ready, run series-x.cmd or series-s.cmd in $install."
