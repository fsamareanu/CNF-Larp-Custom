<#
.SYNOPSIS
Installs the CNF-Larp-Custom package and builds the matching release from source by default.
.DESCRIPTION
Prompts for the installation, source checkout, and existing game folders.
Windows Package Manager installs missing build prerequisites. The NVIDIA
profile step can request administrator access. The installer never starts the game.
.PARAMETER InstallDir
New installation folder. If omitted, prompts with %LOCALAPPDATA%\CNF-Larp as the default.
The installer refuses to overwrite an existing folder.
.PARAMETER SourceDir
Build checkout folder. If omitted, prompts with %LOCALAPPDATA%\CNF-Larp-source-<snapshot> as the default.
Use a new folder or a clean checkout of the pinned source snapshot. Ignored with -SkipBuild.
.PARAMETER GameDir
Existing folder containing game_scarlett_master.exe. If omitted, prompts for the folder without a default.
.PARAMETER PackagePath
Path to a local preview ZIP. If omitted, downloads the package pinned to this installer.
The installer verifies the same pinned SHA-256 in either case.
.PARAMETER SkipBuild
Skip the LARP source checkout, compilation, and copying larp.exe.
Selected runtimes are still installed. DLSS 5 Neural Rendering may still require native build tools.
.PARAMETER SkipDlss
Skip the standard DLSS Super Resolution, Ray Reconstruction, and Frame Generation models.
.PARAMETER SkipDlssNr
Skip building and installing the DLSS 5 Neural Rendering compatibility DLL.
.PARAMETER SkipStreamline
Skip NVIDIA Streamline plugins and their local Frame Generation model copy.
.PARAMETER SkipAgilitySdk
Skip the DirectX 12 Agility SDK download and its app-local D3D12Core.dll.
.PARAMETER SkipVcRuntime
Skip copying the signed x64 Visual C++ runtime from Visual Studio Build Tools.
.PARAMETER SkipMfgUnlocker
Skip the optional MFG Unlocker download and its prompt. Without this switch, the prompt defaults
to downloading the DLL. The launcher leaves the unlocker disabled until you enable it.
.PARAMETER SkipNvidiaProfile
Skip the NVIDIA shader-heap prompt and administrator operation. Without this switch, the prompt
defaults to setting and verifying a 2048 MiB shader heap.
.EXAMPLE
.\Install-CnfLarp.ps1 -GameDir 'D:\Games\YOURGAME\game' -SkipMfgUnlocker -SkipNvidiaProfile
Prompts for the install and source folders, downloads the preview ZIP, and skips both optional steps.
#>
#Requires -Version 5.1

[CmdletBinding()]
param(
    [string]$InstallDir,
    [string]$SourceDir,
    [string]$GameDir,
    [string]$PackagePath,
    [switch]$SkipBuild,
    [switch]$SkipDlss,
    [switch]$SkipDlssNr,
    [switch]$SkipStreamline,
    [switch]$SkipAgilitySdk,
    [switch]$SkipVcRuntime,
    [switch]$SkipMfgUnlocker,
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

function Save-VerifiedDownload {
    param([string]$Uri, [string]$Destination, [string]$Sha256)

    $curl = (Get-Command curl.exe -ErrorAction Stop).Source
    Invoke-RequiredCommand $curl @('--fail', '--location', '--retry', '2', '--silent', '--show-error', '--output', $Destination, $Uri)
    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ne $Sha256) {
        throw "SHA-256 verification failed for $Uri."
    }
}

function Install-VerifiedRuntimeFiles {
    param([string]$Uri, [string]$ArchiveHash, [string]$Package, [string]$Staging, [object[]]$Files)

    # Extract only named x64 files and verify them before publishing the staged install.
    $archive = Join-Path $Staging ([IO.Path]::GetFileName(([uri]$Uri).AbsolutePath))
    Save-VerifiedDownload $Uri $archive $ArchiveHash
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        foreach ($file in $Files) {
            $entry = $zip.GetEntry($file.Entry)
            if (!$entry) { throw "Missing $($file.Entry) in $Uri." }
            $destination = Join-Path $Package $file.Path
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $destination))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $destination)
            if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $file.Hash) {
                throw "SHA-256 verification failed for $($file.Path)."
            }
        }
    } finally {
        $zip.Dispose()
    }
    Remove-Item -LiteralPath $archive
}

function Install-RuntimeDependencies {
    param([string]$Package, [string]$Staging, [string]$VcRedist,
        [switch]$SkipDlss, [switch]$SkipStreamline, [switch]$SkipAgilitySdk,
        [switch]$SkipVcRuntime, [switch]$SkipMfgUnlocker)

    # NVIDIA distributes both categories in one SDK. Copy the FG model
    # beside Streamline only when both categories are selected.
    $fgHash = '8D59D49B36410DD6B62FEF2503A5871D347415BD85D943FA0848563A95DD50C7'
    $nvidia = @(if (!$SkipDlss) {
        @{ Entry='bin/x64/nvngx_dlss.dll'; Path='bin/dlss/nvngx_dlss.dll'; Hash='D00B5B0AB29C3CA101B70C3A5ECB3A01B7EF33766A3383A28A18623083E6123E' }
        @{ Entry='bin/x64/nvngx_dlssd.dll'; Path='bin/dlss/nvngx_dlssd.dll'; Hash='B49435AE346F227FEAFE7BBE937D88277EA0EE7323975EC06488F377FDB46CEE' }
        @{ Entry='bin/x64/nvngx_dlssg.dll'; Path='bin/dlss/nvngx_dlssg.dll'; Hash=$fgHash }
    })
    if (!$SkipStreamline) {
        $nvidia += @(
            @{ Entry='bin/x64/sl.common.dll'; Path='bin/streamline/sl.common.dll'; Hash='38EEA3B4209AFC455636EA372B5933D65FCC13BECEC6C84D101DCFC4D8648F75' }
            @{ Entry='bin/x64/sl.dlss_g.dll'; Path='bin/streamline/sl.dlss_g.dll'; Hash='3ED9538DF724993BEA8A050195A6A78B9C8C8A566D5B05ADE477AAB3C390E90F' }
            @{ Entry='bin/x64/sl.interposer.dll'; Path='bin/streamline/sl.interposer.dll'; Hash='B1D7395AEBD7B9722841D64DCF7433680020B6A8E421F851C16D5BA0C2182EDF' }
            @{ Entry='bin/x64/sl.pcl.dll'; Path='bin/streamline/sl.pcl.dll'; Hash='5698C38E722318681F215C9FE68E45B9BEDD51378ACC699D8EEE26E961E57770' }
            @{ Entry='bin/x64/sl.reflex.dll'; Path='bin/streamline/sl.reflex.dll'; Hash='443577E869352436FF7EC8F4D9C90418D3E95368436CE219261E0F4F07A38122' }
        )
        if (!$SkipDlss) {
            $nvidia += @{ Entry='bin/x64/nvngx_dlssg.dll'; Path='bin/streamline/nvngx_dlssg.dll'; Hash=$fgHash }
        }
    }
    if ($nvidia.Count) {
        Write-Host 'Installing NVIDIA runtime files from Streamline SDK 2.14.16'
        $url = 'https://github.com/NVIDIA-RTX/Streamline/releases/download/v2.14.16/streamline-sdk-v2.14.16.zip'
        Install-VerifiedRuntimeFiles $url '32041E51DB0CAB709A271B72A352281B690C2ABBD669A827809401A5DD23956B' $Package $Staging $nvidia
    }
    if (!$SkipAgilitySdk) {
        Write-Host 'Installing Microsoft DirectX 12 Agility SDK 1.620.2'
        $url = 'https://api.nuget.org/v3-flatcontainer/microsoft.direct3d.d3d12/1.620.2/microsoft.direct3d.d3d12.1.620.2.nupkg'
        $file = @{ Entry='build/native/bin/x64/D3D12Core.dll'; Path='bin/D3D12/D3D12Core.dll'; Hash='70A6D47D335B4A15180544C01A35B84474522A369DC582D85FE057313A3AEAA0' }
        Install-VerifiedRuntimeFiles $url '70489669C2BBEAF318B62D72B0AC3E753D521387BFC848C9763791C4E920BFCC' $Package $Staging @($file)
    }
    if (!$SkipVcRuntime) {
        # Use the selected build tools' signed runtime without a system-wide install.
        Write-Host 'Copying the Microsoft Visual C++ runtime from Build Tools'
        $crt = @(if ($VcRedist) {
            Get-ChildItem -Path (Join-Path $VcRedist 'x64/Microsoft.VC*.CRT') -Directory
        })
        if ($crt.Count -ne 1) {
            throw 'Could not locate the selected MSVC x64 redist. Install the official Microsoft x64 redistributable and retry with -SkipVcRuntime.'
        }
        foreach ($name in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
            $source = Join-Path $crt[0].FullName $name
            $signature = Get-AuthenticodeSignature -LiteralPath $source
            if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') {
                throw "Microsoft signature verification failed for $source."
            }
            $destination = Join-Path $Package "bin/$name"
            Copy-Item -LiteralPath $source -Destination $destination
            if ((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $destination).Hash) {
                throw "The installed runtime copy differs: $destination."
            }
        }
    }
    if (!$SkipMfgUnlocker) {
        Write-Host 'Installing the optional MFG Unlocker v1.7.3 DLL'
        $url = 'https://github.com/dashdogy/MFG-Unlocker/releases/download/v1.7.3/MFGUnlocker-v1.7.3.zip'
        $file = @{ Entry='MFGUnlocker.dll'; Path='bin/mfg/MFGUnlocker.dll'; Hash='AE31D1D40AD47C017E7A61C94B40EE828475EBC544BF4A84711C70B7FA46DB7C' }
        Install-VerifiedRuntimeFiles $url '004A22747FD00AA0EA906B5D9A6F2F7EF35578631B7F3849DA73CBA811CD1222' $Package $Staging @($file)
    }
}

function Initialize-OpenNrSource {
    # Check out the pinned source before loading the Visual Studio environment.
    # Use a short temporary path for MSBuild's nested tracking files.
    $temp = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).ProviderPath
    $workName = 'cnf-nr-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    $work = Join-Path $temp $workName
    New-Item -ItemType Directory -Path $work | Out-Null
    Write-Host "openNR build files: $work"
    $source = Join-Path $work 'openNR'
    $revision = '57ca170cb836f549f0e64544f282d535666b0f7d'
    $git = (Get-Command git.exe -ErrorAction Stop).Source
    Invoke-RequiredCommand $git @('init', '--quiet', $source) | Out-Host
    Invoke-RequiredCommand $git @('-C', $source, 'fetch', '--depth', '1', '--no-tags', 'https://github.com/clshortfuse/openNR.git', $revision) | Out-Host
    Invoke-RequiredCommand $git @('-C', $source, '-c', 'core.autocrlf=false', 'checkout', '--quiet', '--detach', 'FETCH_HEAD') | Out-Host
    if ((Invoke-RequiredCommand $git @('-C', $source, 'rev-parse', 'HEAD')) -cne $revision) {
        throw 'openNR checkout did not match the pinned revision.'
    }
    return $work
}

function Install-DlssNeuralRendering {
    param([string]$Package, [string]$VsInstallation, [string]$Work)

    # Build the Ada/Ampere/Turing compatibility DLL locally from pinned publisher inputs.
    $source = Join-Path $Work 'openNR'
    $nvidiaInput = @{
        Entry = 'nvngx_dlssnr.dll'
        Path = 'input/nvngx_dlssnr.dll'
        Hash = '2BC19BC09A7B89DD44F73E2AC0108FCC586E2154BDD0830F242F4F040E28789F'
    }
    $remix = 'https://github.com/NVIDIAGameWorks/RTX-Remix/releases/download/remix-1.6.1/rtx-remix-for-x64-games-release-remix-1.6.1.zip'
    Install-VerifiedRuntimeFiles $remix '7DD1D44492A609050E44B0E3581CEC31135D1ED88B4A91123B4FAAE91955716A' $work $work @($nvidiaInput)
    $inputDll = Join-Path $work $nvidiaInput.Path
    $signature = Get-AuthenticodeSignature -LiteralPath $inputDll
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=NVIDIA Corporation(?:,|$)') {
        throw 'The DLSS 5 NR input DLL did not have a valid NVIDIA signature.'
    }

    $cuda = Join-Path $work 'cuda'
    $cudaUrl = 'https://developer.download.nvidia.com/compute/cuda/redist'
    $nvccArchive = 'cuda_nvcc-windows-x86_64-13.4.92-archive'
    $dumpArchive = 'cuda_cuobjdump-windows-x86_64-13.4.92-archive'
    $nvccTools = @(
        @{ Entry = "$nvccArchive/bin/ptxas.exe"; Path = 'cuda/ptxas.exe'; Hash = 'BA758767DA154A6BE6FE798CD906DBC4B69E79AA9138237A9E79FEC782461EF7' }
        @{ Entry = "$nvccArchive/bin/fatbinary.exe"; Path = 'cuda/fatbinary.exe'; Hash = '385C73160A7977FB6F5FDB2BD130A88D0A7A31102A9EB39D7D623446B5A97F6D' }
    )
    $dumpTool = @{ Entry = "$dumpArchive/bin/cuobjdump.exe"; Path = 'cuda/cuobjdump.exe'; Hash = 'FBE2B7BA92D15B514D9E707B6B033BBF3640DE73EB57A5C8F0D1F75CB101614D' }
    # The CUDA archives are verified as a whole before extracting just the three tools.
    Install-VerifiedRuntimeFiles "$cudaUrl/cuda_nvcc/windows-x86_64/$nvccArchive.zip" '23950047AA5405993129A982A99924B4E6D5EB9BC312300030F3AFD9B3B49EA4' $work $work $nvccTools
    Install-VerifiedRuntimeFiles "$cudaUrl/cuda_cuobjdump/windows-x86_64/$dumpArchive.zip" 'CE9B95893719E0B070C6ABEF2ED90FB2438CFBC4F44E561CD72C933B839C616D' $work $work @($dumpTool)

    $cmake = Join-Path $VsInstallation 'Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe'
    if (!(Test-Path -LiteralPath $cmake -PathType Leaf)) {
        if (!(Get-Command cmake.exe -ErrorAction SilentlyContinue)) { Install-Prerequisite 'Kitware.CMake' }
        $cmake = (Get-Command cmake.exe -ErrorAction Stop).Source
    }
    $tools = Join-Path $work 'tools'
    Invoke-RequiredCommand $cmake @('-S', $source, '-B', $tools, '-G', 'Visual Studio 17 2022', '-A', 'x64',
        "-DCMAKE_GENERATOR_INSTANCE=$VsInstallation")
    Invoke-RequiredCommand $cmake @('--build', $tools, '--config', 'Release')
    $output = Join-Path $work 'output'
    Push-Location -LiteralPath $source
    try {
        Invoke-RequiredCommand (Join-Path $tools 'Release/opennr.exe') @('build', '--profile', 'compat-fp16-310.9.16',
            '--input', $inputDll, '--output', $output, '--cuda-bin', $cuda, '--cuobjdump-bin', $cuda)
    } finally { Pop-Location }

    $dll = Join-Path $output 'nvngx_dlssnr.dll'
    $expected = 'CDFA6C1EC784867182164C7836F324F087B5C9F374D0C9FE46F54999FEABF3ED'
    if ((Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash -cne $expected) {
        throw 'The built openNR DLL did not match the pinned compatibility hash.'
    }
    $destination = Join-Path $Package 'bin/dlss/nvngx_dlssnr.dll'
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $destination))
    [IO.File]::Copy($dll, $destination, $false)
    if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -cne $expected) {
        throw 'The staged openNR DLL did not match the pinned compatibility hash.'
    }
    $temp = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).ProviderPath.TrimEnd('\')
    $workPath = (Resolve-Path -LiteralPath $Work).ProviderPath
    if ((Split-Path -Parent $workPath) -ine $temp -or (Split-Path -Leaf $workPath) -cnotmatch '^cnf-nr-[a-f0-9]{12}$' -or
        ((Get-Item -LiteralPath $workPath).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Unexpected openNR temporary path.'
    }
    Remove-Item -LiteralPath $workPath -Recurse -Force
    Write-Host "Installed verified DLSS 5 Neural Rendering runtime ($expected). Enable it in F10."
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
$snapshot = '20261209-140256-270-37203b0ad13b'
$sourceCommit = '37203b0ad13b90537c938c4388794fbf286a061a'
$sourceTree = '3463b3c9d61d68c00859ca954f3308bbd67070ed'
$archiveHash = 'CC7A496F39C29904EA9CB5CAAF75896A7A6FBDC79B8EAD0B175D47A1B7F88192'
$lockHash = '198DA7688F8E33B8CFBA4FC8DA367D0803025B151CB5588F9F1744B7C86B99DC'
$archiveName = 'full-package.zip'
$archiveUrl = "https://github.com/fsamareanu/CNF-Larp-Custom/releases/download/v1.3.0-3/$archiveName"
$remote = 'https://github.com/fsamareanu/CNF-Larp-Custom.git'
$toolchain = '1.98.1-x86_64-pc-windows-msvc'
$target = 'x86_64-pc-windows-msvc'

# Resolve and validate the three folders before installing tools or writing files.
$install = (Read-InstallPath $InstallDir 'New CNF-Larp installation folder' (Join-Path $env:LOCALAPPDATA 'CNF-Larp')).TrimEnd('\', '/')
$game = Read-InstallPath $GameDir 'Game folder containing game_scarlett_master.exe'
if ($PackagePath) {
    $PackagePath = Read-InstallPath $PackagePath 'Local preview ZIP'
    if (!(Test-Path -LiteralPath $PackagePath -PathType Leaf)) { throw "Preview ZIP not found: $PackagePath." }
}
if (!(Test-Path -LiteralPath (Join-Path $game 'game_scarlett_master.exe') -PathType Leaf)) {
    throw "game_scarlett_master.exe was not found in $game."
}
if ((Test-Path -LiteralPath $install) -or $install -match '^[A-Za-z]:$') {
    throw "The installation folder must be new: $install."
}
if (!$SkipBuild) {
    $src = (Read-InstallPath $SourceDir 'Build source checkout folder' (Join-Path $env:LOCALAPPDATA "CNF-Larp-source-$snapshot")).TrimEnd('\', '/')
    if ($src -match '^[A-Za-z]:$' -or $install -eq $src -or
        $src.StartsWith("$install\", [StringComparison]::OrdinalIgnoreCase) -or
        $install.StartsWith("$src\", [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Choose separate installation and source folders that do not contain one another.'
    }
}
$downloadMfg = !$SkipMfgUnlocker
if (!$PSBoundParameters.ContainsKey('SkipMfgUnlocker')) {
    $downloadMfg = (Read-Host 'Download the optional MFG Unlocker DLL from dashdogy? [Y/n]').Trim() -match '^(y|yes)?$'
}

if (!$SkipBuild -or !$SkipDlssNr) {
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
}
if (!$SkipDlssNr) { $nrWork = Initialize-OpenNrSource }

if (!$SkipBuild) {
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
    if ((Get-FileHash -LiteralPath (Join-Path $src 'Cargo.lock') -Algorithm SHA256).Hash -cne $lockHash) {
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
}

# Extract to a sibling staging folder. Publish the installation only after the
# ZIP, executable copy, and game path have been verified.
$parent = Split-Path -Parent $install
$staging = Join-Path $parent ('.cnf-larp-install-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $staging -Force | Out-Null
$zip = Join-Path $staging $archiveName
try {
    Write-Host 'Verifying the preview package'
    if ($PackagePath) {
        Copy-Item -LiteralPath $PackagePath -Destination $zip
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $archiveHash) { throw 'The package SHA-256 did not match.' }
    } else {
        Save-VerifiedDownload $archiveUrl $zip $archiveHash
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $staging
    $package = Join-Path $staging 'full-package'
    $skipLocalVcRuntime = $SkipVcRuntime
    if ($SkipBuild -and !$SkipVcRuntime -and [string]::IsNullOrWhiteSpace($env:VCToolsRedistDir)) {
        Write-Warning 'No MSVC runtime location is configured. Install the official Microsoft x64 Visual C++ Redistributable before running LARP if it is missing.'
        $skipLocalVcRuntime = $true
    }
    $runtimeOptions = @{
        SkipDlss = $SkipDlss; SkipStreamline = $SkipStreamline; SkipAgilitySdk = $SkipAgilitySdk
        SkipVcRuntime = $skipLocalVcRuntime; SkipMfgUnlocker = !$downloadMfg
    }
    Install-RuntimeDependencies -Package $package -Staging $staging -VcRedist $env:VCToolsRedistDir @runtimeOptions
    if (!$SkipDlssNr) {
        Write-Host 'Building DLSS 5 Neural Rendering from the verified NVIDIA and openNR inputs'
        Install-DlssNeuralRendering -Package $package -VsInstallation $vs -Work $nrWork
    }
    if (!$SkipBuild) {
        $exeInPackage = Join-Path $package 'bin\larp.exe'
        Copy-Item -LiteralPath $built -Destination $exeInPackage
        $exeHash = (Get-FileHash -LiteralPath $built -Algorithm SHA256).Hash
        if ((Get-FileHash -LiteralPath $exeInPackage -Algorithm SHA256).Hash -ne $exeHash) { throw 'The copied executable SHA-256 did not match.' }
    }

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
if ($SkipBuild) {
    Write-Host "Copy the matching release's larp.exe into $(Join-Path $install 'bin') before running LARP."
    return
}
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
