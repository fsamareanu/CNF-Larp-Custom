# DLSS Neural Rendering setup — RTX 4090

This guide covers the optional DLSS 5 Neural Rendering runtime from [LARP PR #3157](https://github.com/larpcity/larp/pull/3157). On RTX 4090, LARP uses the unofficial openNR compatibility runtime. The [automatic installer](Installing.md#automatic-installation) builds and installs the verified compatibility DLL by default. Pass `-SkipDlssNr` to omit it. The steps below are for a manual installation.

## 1. Prerequisites and downloads

- Windows x64.
- NVIDIA driver supporting the selected runtime. PR #3157 reported testing on driver 621.40 (RTX 5090, compatibility backend); NVIDIA's RTX Remix 1.6 notes specify a 616.92 driver baseline for Remix, not a proven minimum for openNR on RTX 4090. Use a recent compatible driver.
- [Visual Studio 2022](https://visualstudio.microsoft.com/vs/older-downloads/) with Desktop development with C++ (MSVC x64 and Windows SDK).
- [CMake](https://cmake.org/download/) 3.23 or newer.
- [CUDA Toolkit archive](https://developer.nvidia.com/cuda-toolkit-archive/): select CUDA 13.4.3 for Windows x86_64. The default openNR profile requires CUDA 13.4 tools: ptxas, fatbinary and cuobjdump all version 13.4.92, PTX 9.4. The pinned profile is authoritative. CUDA 13.3 cannot build the new profile; CUDA tools are for offline assembly only.
- [openNR source](https://github.com/clshortfuse/openNR), default profile compat-fp16-310.9.16. Check its README and profile before building. It does not distribute generated compatibility DLLs.
- [NVIDIA RTX Remix 1.6.1 release](https://github.com/NVIDIAGameWorks/RTX-Remix/releases/tag/remix-1.6.1). Download the Windows x64 **release** runtime ZIP from Assets (rtx-remix-for-x64-games-release-remix-1.6.1.zip; NVIDIA also refers to x86 games packaging). Extract only nvngx_dlssnr.dll, version 310.9.16.0. Do not install the whole Remix runtime in CNF-Larp or download the similarly named Super Resolution DLL.

Expected original NVIDIA DLL: 266,424,944 bytes; SHA-256 `2BC19BC09A7B89DD44F73E2AC0108FCC586E2154BDD0830F242F4F040E28789F`. Verify the NVIDIA digital signature and hash before building. If the file is different, stop; do not bypass the profile check.

## 2. Build locally

Use an x64 Developer PowerShell for VS 2022. Example work location, with Git available:

```powershell
Set-Location D:\work\larp-updater-source-custom
New-Item -ItemType Directory -Force .\dlss-nr | Out-Null
git clone https://github.com/clshortfuse/openNR.git .\dlss-nr\openNR
Set-Location .\dlss-nr\openNR
git checkout --detach 57ca170cb836f549f0e64544f282d535666b0f7d
New-Item -ItemType Directory -Force .\bin | Out-Null
# Copy the extracted, original NVIDIA DLL to:
# .\bin\nvngx_dlssnr.310.9.16.dll
Get-FileHash .\bin\nvngx_dlssnr.310.9.16.dll -Algorithm SHA256
.\openNR.cmd verify-base
if ($LASTEXITCODE -ne 0) { throw 'openNR input verification failed' }
.\build.cmd
if ($LASTEXITCODE -ne 0) { throw 'openNR build failed' }
```

If CUDA tools are in a nondefault directory, use `--cuda-bin <directory>` and, if separate, `--cuobjdump-bin <directory>` as documented by openNR. Use a new output directory on subsequent builds. Do not commit NVIDIA inputs or generated binaries.

Output: `build\compat-fp16-310.9.16\nvngx_dlssnr.dll`. Expected SHA-256 (RTX 40/30/20 compatible golden):

`CDFA6C1EC784867182164C7836F324F087B5C9F374D0C9FE46F54999FEABF3ED`

## 3. Install alongside existing DLSS DLLs

With the game closed, from the openNR repository:

```powershell
$dll = '.\build\compat-fp16-310.9.16\nvngx_dlssnr.dll'
$expected = 'CDFA6C1EC784867182164C7836F324F087B5C9F374D0C9FE46F54999FEABF3ED'
if ((Get-FileHash $dll -Algorithm SHA256).Hash -ne $expected) {
    throw 'Unexpected NR output hash; do not install'
}
$dst = 'D:\Games\YOURGAME\Larp\bin\dlss\nvngx_dlssnr.dll'
if (Test-Path -LiteralPath $dst) {
    throw 'NR DLL already exists; inspect and back it up before replacing'
}
Copy-Item -LiteralPath $dll -Destination $dst
Get-FileHash -LiteralPath $dst -Algorithm SHA256
```

The new filename is distinct from nvngx_dlss.dll (SR), nvngx_dlssd.dll (RR) and nvngx_dlssg.dll (FG). Do not overwrite any of those. #3157 explicitly searches LARP_DLSS_PATH for nvngx_dlssnr.dll and loads NR separately. No filename collision is expected; combined RR/FG/NR behavior still needs testing.

## 4. Enable and verify

The sample launcher uses:

```powershell
$env:LARP_DLSS_PATH = Join-Path $bin 'dlss'
$env:LARP_DLSS_NR = '1'
$env:LARP_DLSS_NR_PATH = $env:LARP_DLSS_PATH
```

NR accepts a DLL path or directory. F10 -> DLSS 5 exposes tuning; F11 toggles NR when loaded, Ctrl+F11 compares original and NR. The initial defaults are backend auto, preset B, natural style, local tone 0, mix blend 0.60. Keep allow_unverified off in dlss5.ini. Existing saved settings can override initial environment defaults; check F10/dlss5.ini if the runtime remains off. Check play.log for discovery, verified compatibility backend and initialization; check F9 for NR timing. If unavailable or unstable, disable through F10/dlss5.ini and set LARP_DLSS_NR=0 for subsequent launches. Keep existing DLSS files intact.

The pinned implementation runs post-tonemap on display-encoded SDR scene frames before frame generation. HDR, RR, Streamline and MFG compatibility on this particular combined RTX 4090 stack is not yet established. Compare NR off/on with the same route and settings; don't treat the compatibility build as official NVIDIA support.

References: [pinned LARP NR documentation](https://github.com/larpcity/larp/blob/d51b1ecefe9225f0a6032a61ef4c7ad970173c0b/docs/dlss5.md), [openNR requirements and commands](https://github.com/clshortfuse/openNR), [NVIDIA Remix release notes](https://docs.omniverse.nvidia.com/kit/docs/rtx_remix/1.6.1-0/docs/changelog/remix-releasenotes.html). The Windows x64 build at openNR revision `57ca170cb836f549f0e64544f282d535666b0f7d` passed its native CTest and matched the reference DLL hash. The generated runtime still needs an in-game test.
