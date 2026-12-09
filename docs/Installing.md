# Install the CNF-Larp-Custom Windows NVIDIA preview

**The automatic installer compiles `larp.exe` from the validated 1.3.0-3 source snapshot by default.** The preview ZIP contains the launcher scripts, settings samples, and replacement shaders. Install runtime DLLs separately using the automatic installer or the supplier downloads below. Use your own compatible game installation with `game_scarlett_master.exe`. The archive and the [pinned integrated source snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/source/20261209-140256-270-37203b0ad13b) belong together.

[PowerShell installer](https://github.com/fsamareanu/CNF-Larp-Custom/releases/download/v1.3.0-3/Install-CnfLarp.ps1) · [Download full-package.zip](https://github.com/fsamareanu/CNF-Larp-Custom/releases/download/v1.3.0-3/full-package.zip) · [Release SHA-256 checksums](https://github.com/fsamareanu/CNF-Larp-Custom/releases/download/v1.3.0-3/SHA256SUMS.txt) · [Manual DLL downloads and SHA-256 checksums](Windows-NVIDIA-Preview-DLL-Notices.md)

## Automatic installation

Download the release installer and compare its SHA-256 with `3424AB1E8E292A036F6C0F7C623124F543804F2C221D1EBDA46EFB00898300A7`. Review the script before running it in 64-bit Windows PowerShell. If Windows blocks the reviewed download, unblock that file first.

```powershell
Get-FileHash -LiteralPath .\Install-CnfLarp.ps1 -Algorithm SHA256
# After verifying the hash and reviewing the script:
Unblock-File -LiteralPath .\Install-CnfLarp.ps1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Install-CnfLarp.ps1
```

The installer installs missing prerequisites, verifies the package, builds `larp.exe` from the matching release source, installs it in `<InstallDir>\bin\larp.exe`, installs the selected runtime DLLs, and configures the game path. It leaves you at the command prompt after setup.

The installer also builds the openNR DLSS 5 Neural Rendering compatibility DLL by default. It downloads the pinned NVIDIA RTX Remix input and the CUDA assembly tools, builds a pinned openNR revision with Visual Studio and CMake, verifies the result, and installs it in `bin\dlss`. Select DLSS 5 Neural Rendering in F10 to enable it. See the [DLSS 5 Neural Rendering guide](DLSS-Neural-Rendering.md) for compatibility and manual setup.

### Installer parameters

| Parameter | Behavior | If omitted |
| --- | --- | --- |
| `-InstallDir <path>` | Installs into a new folder. The installer refuses to overwrite an existing folder. | Prompts with `%LOCALAPPDATA%\CNF-Larp` as the default. |
| `-SourceDir <path>` | Uses a new source directory or reuses a clean checkout of the exact pinned snapshot. | Prompts with `%LOCALAPPDATA%\CNF-Larp-source-<snapshot>` as the default. |
| `-GameDir <path>` | Uses the existing game folder containing `game_scarlett_master.exe`. | Prompts for the folder with no default. |
| `-PackagePath <zip>` | Uses a local preview ZIP and verifies its published SHA-256. | Downloads and verifies the DLL-free ZIP pinned to the installer. |
| `-SkipBuild` | Skips the LARP checkout and compilation, copying `larp.exe`, and the NVIDIA profile step. Ignores `-SourceDir`. The separate NR build may still require Visual Studio, Git, and CMake. | Builds and verifies the matching release executable, then installs it under `<InstallDir>\bin\`. |
| `-SkipDlss` | Skips Super Resolution, Ray Reconstruction, and Frame Generation models in both destination folders. | Retrieves the three standard NVIDIA DLSS models. |
| `-SkipDlssNr` | Skips the openNR downloads, build, and DLL installation. Independent of `-SkipDlss`. | Builds and installs the verified DLSS 5 Neural Rendering compatibility DLL in `bin\dlss`. |
| `-SkipStreamline` | Skips the Streamline plugins and their local FG model copy. | Retrieves NVIDIA Streamline plugins. Installs the local FG model copy when DLSS is selected as well. |
| `-SkipAgilitySdk` | Skips copying `D3D12Core.dll`. | Downloads and verifies Microsoft Agility SDK 1.620.2 and installs its x64 core. |
| `-SkipVcRuntime` | Skips the app-local Visual C++ DLLs. Use the official x64 Redistributable or supply them manually. | Copies the signed x64 runtime from the selected Visual Studio Build Tools. |
| `-SkipMfgUnlocker` | Skips both the DLL download and the prompt. | Prompts to download the verified DLL. Enter accepts the download, and `n` skips it. The launcher leaves the unlocker disabled either way. |
| `-SkipNvidiaProfile` | Skips both the NVIDIA profile prompt and the administrator operation. | Prompts to set a 2048 MiB shader heap and verify it. Enter requests administrator approval, and `n` skips the change. |

With `-SkipBuild`, copy a matching `larp.exe` into `<InstallDir>\bin\` before launching. If no Visual C++ redist folder is configured in the shell, install the [official Microsoft x64 Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/) if needed. The installer leaves the system runtime alone.

Each runtime switch skips that category and leaves it for manual installation. When skipping DLSS or Streamline, install the dependencies of the rendering backend you plan to use. The installer creates a new installation directory. Supply paths appropriate for your machine.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Install-CnfLarp.ps1 `
    -InstallDir 'D:\CNF-Larp' `
    -SourceDir 'D:\Build\CNF-Larp-source' `
    -GameDir 'D:\Games\YOURGAME\game' `
    -PackagePath 'D:\Downloads\full-package.zip' `
    -SkipMfgUnlocker -SkipNvidiaProfile
```

To view the same parameters from PowerShell, run `Get-Help .\Install-CnfLarp.ps1 -Detailed`.

## Manual installation

## 1. Download and unpack the package

Open PowerShell. Set `$destination` to a new, writable folder anywhere you want to keep the package. The ZIP contains a top-level `full-package` folder. That inner folder is the installation path to use throughout this guide.

```powershell
$ErrorActionPreference = 'Stop'
$destination = Join-Path $env:LOCALAPPDATA 'CNF-Larp' # Change to any writable destination.
$zip = Join-Path $env:TEMP 'full-package.zip'
$url = 'https://github.com/fsamareanu/CNF-Larp-Custom/releases/download/v1.3.0-3/full-package.zip'

if (Test-Path -LiteralPath $destination) { throw 'Choose a new destination folder.' }
curl.exe --fail --location --output $zip $url
if ($LASTEXITCODE -ne 0) { throw 'Preview ZIP download failed.' }
if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne
    'CC7A496F39C29904EA9CB5CAAF75896A7A6FBDC79B8EAD0B175D47A1B7F88192') {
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

Run this in PowerShell. It loads the x64 C++ toolchain, selects the Rust version recorded in the [build snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/build/20261209-140256-270-37203b0ad13b), verifies the source commit and tree, and compiles the Windows release executable. Cargo downloads the dependencies from the checked-in lockfile on the first build. [Visual Studio Developer PowerShell](https://learn.microsoft.com/en-us/visualstudio/ide/reference/command-prompt-powershell)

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

$snapshot = '20261209-140256-270-37203b0ad13b'
$sourceCommit = '37203b0ad13b90537c938c4388794fbf286a061a'
$sourceTree = '3463b3c9d61d68c00859ca954f3308bbd67070ed'
$src = Join-Path $env:LOCALAPPDATA "CNF-Larp-source-$snapshot" # Choose a new source folder if rerunning.
git clone --config core.autocrlf=false --single-branch --branch "snapshots/source/$snapshot" https://github.com/fsamareanu/CNF-Larp-Custom.git $src
if ($LASTEXITCODE -ne 0) { throw 'Source checkout failed.' }
if ((git -C $src rev-parse HEAD) -ne $sourceCommit -or
    (git -C $src rev-parse 'HEAD^{tree}') -ne $sourceTree) {
    throw 'The source checkout did not match the package snapshot.'
}
if ((Get-FileHash -LiteralPath (Join-Path $src 'Cargo.lock') -Algorithm SHA256).Hash -ne
    '198DA7688F8E33B8CFBA4FC8DA367D0803025B151CB5588F9F1744B7C86B99DC') {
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

Keep the archive's replacement shaders in `bin\shader-replace`. The executable hash above records your local build. It can vary with the native toolchain and executable post-processing. For the full reproduction and verification workflow, see [the snapshot instructions](Build-and-Deployment.md#reproducing-a-successful-build).

## 4. Install the runtime DLLs

Follow the [publisher downloads, file destinations, and checksums](Windows-NVIDIA-Preview-DLL-Notices.md#download-and-copy-manually). Install the dependencies for your selected backend before first launch. The optional MFG Unlocker can be installed any time before you enable it.

For manual DLSS 5 Neural Rendering on supported cards, follow the [DLSS 5 Neural Rendering guide](DLSS-Neural-Rendering.md) to build and verify the openNR runtime, copy it into `bin\dlss`, and enable it in F10.

## 5. Configure the game path

Run `configure.cmd` from the extracted package. When prompted, enter the folder containing `game_scarlett_master.exe`. The script writes `game-dir.txt` beside `configure.cmd`.

```powershell
& (Join-Path $install 'configure.cmd')
```

## 6. Set and verify the NVIDIA shader heap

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

## Optional HDR, MFG and pipeline retention

The preview starts with HDR, the external MFG Unlocker, and drawn-pipeline retention disabled. Enable them individually in `bin\launch.ps1`.

- **HDR.** Uncomment `$env:LARP_HDR = '1'` on a compatible display. If you override the paper-white or peak-nit values, use your display's calibration.
- **MFG Unlocker.** Change `$enableMfgUnlocker` to `$true` once the DLL is in `bin\mfg\`. For manual installation, use the [publisher download and verified checksums](Windows-NVIDIA-Preview-DLL-Notices.md#download-and-copy-manually). Select frame generation in F10.
- **Drawn-pipeline retention.** Set `LARP_KEEP_DRAWN_PIPELINES` to `1` to retain previously drawn pipelines. Keep `0` if memory is tight. Retention can shift pipeline creation into startup and increase resident memory.
