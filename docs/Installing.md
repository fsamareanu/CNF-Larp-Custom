# Install CNF-Larp-Custom on Windows

**You must compile `larp.exe` from source.** [`full-package.zip`](https://github.com/fsamareanu/CNF-Larp-Custom/blob/8274d0f46621587ac7d359a85be0a25d771264f1/samples/extra/full-package.zip) contains the launcher scripts, Windows NVIDIA runtime DLLs, and replacement shaders. Use your own compatible game installation with `game_scarlett_master.exe`. The archive and the [pinned integrated source snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/source/20261209-070501-404-b5102f7f0cac) belong together.

## Automatic installation

From the repository checkout, run the [interactive installer](../scripts/install/Install-CnfLarp.ps1) in 64-bit Windows PowerShell.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\install\Install-CnfLarp.ps1
```

The installer asks where to put the package (default `%LOCALAPPDATA%\CNF-Larp`), where to keep the pinned source checkout (default `%LOCALAPPDATA%\CNF-Larp-source-<snapshot>`), and which existing folder contains `game_scarlett_master.exe`. It installs missing prerequisites, verifies the package, builds `larp.exe`, and configures the game path. When prompted, accept the NVIDIA shader-heap step to apply it with administrator privileges, or skip it with `-SkipNvidiaProfile`. The installer leaves you at the command prompt after setup.

You can also download the installer by itself from [GitHub](https://github.com/fsamareanu/CNF-Larp-Custom/blob/1.3.0-1/scripts/install/Install-CnfLarp.ps1), review it, and run it from the download folder. If Windows blocks the reviewed download, run `Unblock-File -LiteralPath .\Install-CnfLarp.ps1` first.

## Manual installation

## 1. Download and unpack the package

Open PowerShell. Set `$destination` to a new, writable folder anywhere you want to keep the package. The ZIP contains a top-level `full-package` folder. That inner folder is the installation path to use throughout this guide.

```powershell
$ErrorActionPreference = 'Stop'
$destination = Join-Path $env:LOCALAPPDATA 'CNF-Larp' # Change to any writable destination.
$zip = Join-Path $env:TEMP 'cnf-larp-full-package.zip'
$url = 'https://raw.githubusercontent.com/fsamareanu/CNF-Larp-Custom/8274d0f46621587ac7d359a85be0a25d771264f1/samples/extra/full-package.zip'

if (Test-Path -LiteralPath $destination) { throw 'Choose a new destination folder.' }
Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne
    'AF3235E9153632DDCB1D528E46B50A75156E5F533E55D540C80F3952E88D4DE3') {
    throw 'The package SHA-256 did not match.'
}
Expand-Archive -LiteralPath $zip -DestinationPath $destination
$install = Join-Path $destination 'full-package'
```

The extracted folder contains `configure.cmd`, `series-x.cmd`, `series-s.cmd`, `options.ini`, and `bin\`. Leave the layout intact.

## 2. Install the build prerequisites

On Windows x64, use [Windows Package Manager](https://learn.microsoft.com/en-us/windows/package-manager/winget/) to download and install Git, Rustup, and Visual Studio 2022 Build Tools with C++ and the Windows 11 SDK. Run this block once on a fresh machine. If Visual Studio is already installed, confirm its installer has **Desktop development with C++** and **Windows 11 SDK (10.0.26100.0)** selected. The SDK includes the DirectX Shader Compiler (`dxc.exe`). [Visual Studio installer options](https://learn.microsoft.com/en-us/visualstudio/install/use-command-line-parameters-to-install-visual-studio) · [Microsoft DXC](https://github.com/microsoft/DirectXShaderCompiler)

```powershell
winget install --exact --id Git.Git --source winget --accept-package-agreements --accept-source-agreements
winget install --exact --id Rustlang.Rustup --source winget --accept-package-agreements --accept-source-agreements
$vsOptions = '--wait --passive --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --add Microsoft.VisualStudio.Component.Windows11SDK.26100'
winget install --exact --id Microsoft.VisualStudio.2022.BuildTools --source winget --override $vsOptions --accept-package-agreements --accept-source-agreements
```

Allow the installer to elevate if prompted. After installation, open a new PowerShell window to pick up the updated PATH. If you already unpacked the ZIP, set `$install` to the same path in the new window and continue. You can also install these prerequisites before downloading the ZIP.

## 3. Build the matching executable from source

Run this in PowerShell. It loads the x64 C++ toolchain, selects the Rust version recorded in the [build snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/build/20261209-070501-404-b5102f7f0cac), verifies the source commit and tree, and compiles the Windows release executable. Cargo downloads the dependencies from the checked-in lockfile on the first build. [Visual Studio Developer PowerShell](https://learn.microsoft.com/en-us/visualstudio/ide/reference/command-prompt-powershell)

```powershell
$ErrorActionPreference = 'Stop'
$install = Join-Path $env:LOCALAPPDATA 'CNF-Larp\full-package' # Use the inner folder from section 1.
if (!(Test-Path -LiteralPath (Join-Path $install 'bin\launch.ps1') -PathType Leaf)) {
    throw 'Point $install at the extracted package folder.'
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or !$vs) { throw 'Install the Visual Studio C++ build tools first.' }
& (Join-Path $vs 'Common7\Tools\Launch-VsDevShell.ps1') -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
Get-Command cl.exe, link.exe, git.exe, rustup.exe -ErrorAction Stop | Out-Null

$env:DXC = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin\10.0.26100.0\x64\dxc.exe'
if (!(Test-Path -LiteralPath $env:DXC -PathType Leaf)) { throw 'Install Windows SDK 10.0.26100.0 or point DXC at your x64 dxc.exe.' }
$toolchain = '1.98.1-x86_64-pc-windows-msvc'
rustup toolchain install $toolchain --profile minimal
if ($LASTEXITCODE -ne 0) { throw 'Rust toolchain installation failed.' }

$snapshot = '20261209-070501-404-b5102f7f0cac'
$sourceCommit = 'b5102f7f0cacf4db9e689946b5f32a279bc14c06'
$sourceTree = 'fcdefc43bf2c8c8965e45fd76667889e360f23c0'
$src = Join-Path $env:LOCALAPPDATA "CNF-Larp-source-$snapshot" # Choose a new source folder if rerunning.
git clone --config core.autocrlf=false --single-branch --branch "snapshots/source/$snapshot" https://github.com/fsamareanu/CNF-Larp-Custom.git $src
if ($LASTEXITCODE -ne 0) { throw 'Source checkout failed.' }
if ((git -C $src rev-parse HEAD) -ne $sourceCommit -or
    (git -C $src rev-parse 'HEAD^{tree}') -ne $sourceTree) {
    throw 'The source checkout did not match the package snapshot.'
}
if ((Get-FileHash -LiteralPath (Join-Path $src 'Cargo.lock') -Algorithm SHA256).Hash -ne
    'D98AAF90EE0460B96E1BAA9E9834319461323417768EAECE74AFB02BBBC5AECC') {
    throw 'Cargo.lock did not match the build snapshot.'
}

Push-Location $src
try {
    $cargoArgs = @(
        "+$toolchain", 'rustc', '--locked', '--release', '--no-default-features',
        '--config', 'profile.release.opt-level=3',
        '--config', 'profile.release.debug=0',
        '--config', 'profile.release.debug-assertions=false',
        '--config', 'profile.release.strip=true',
        '-p', 'larp', '--bin', 'larp', '--target', 'x86_64-pc-windows-msvc',
        '--target-dir', (Join-Path $src 'target'), '--', '-C', 'link-arg=/DEBUG:NONE'
    )
    & cargo @cargoArgs
    if ($LASTEXITCODE -ne 0) { throw 'LARP compilation failed.' }
} finally {
    Pop-Location
}

$built = Join-Path $src 'target\x86_64-pc-windows-msvc\release\larp.exe'
Copy-Item -LiteralPath $built -Destination (Join-Path $install 'bin\larp.exe')
Get-FileHash -LiteralPath (Join-Path $install 'bin\larp.exe') -Algorithm SHA256
```

Keep the archive's replacement shaders in `bin\shader-replace`. The executable hash above records your local build. It can vary with the native toolchain and executable post-processing. For the full reproduction and verification workflow, see [the snapshot instructions](README.md#reproducing-a-successful-build).

## 4. Configure the game path

Run `configure.cmd` from the extracted package. When prompted, enter the folder containing `game_scarlett_master.exe`. The script writes `game-dir.txt` beside `configure.cmd`.

```powershell
& (Join-Path $install 'configure.cmd')
```

## 5. Set and verify the NVIDIA shader heap

Open a **separate PowerShell window as Administrator**. Set `$install` to the exact same extracted folder. Run the executable there so the driver profile targets the copy you will launch. The second command reads back the setting and should report `2048 MiB`. [Upstream setup and quick start](https://github.com/larpcity/larp/blob/main/docs/setup-and-quickstart.md)

```powershell
$install = Join-Path $env:LOCALAPPDATA 'CNF-Larp\full-package' # Use the inner folder from section 1.
$larpExe = Join-Path $install 'bin\larp.exe'
& $larpExe nv-profile --mb 2048
if ($LASTEXITCODE -ne 0) { throw 'NVIDIA profile update failed.' }
& $larpExe nv-profile
```

Close the administrator window. Start the Series X or Series S profile from ordinary PowerShell, or double-click the corresponding launcher. Wait for the initial shader and pipeline preparation to finish before playing. [Upstream first-launch guidance](https://github.com/larpcity/larp/blob/main/docs/setup-and-quickstart.md)

```powershell
& (Join-Path $install 'series-x.cmd')
# Use series-s.cmd instead for the Series S profile.
```
