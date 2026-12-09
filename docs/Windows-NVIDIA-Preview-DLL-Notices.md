# Windows NVIDIA preview DLL notices

The preview bundles unmodified Windows x64 runtime files. The [SHA-256 inventory](https://github.com/fsamareanu/CNF-Larp-Custom/releases/download/v1.3.0-1-windows-nvidia-preview/DLL-SHA256SUMS.txt) lists every bundled DLL by package path. The ZIP includes the supplier license files under `licenses/`.

| Component | Files and provenance |
| --- | --- |
| NVIDIA DLSS | `bin/dlss/{nvngx_dlss,nvngx_dlssd,nvngx_dlssg}.dll`, version 310.9.16.0. Byte-identical to the Windows x64 release files in the [NVIDIA Streamline SDK v2.14.16](https://github.com/NVIDIA-RTX/Streamline/releases/tag/v2.14.16). The NVIDIA RTX SDK license is included in the ZIP. |
| NVIDIA Streamline | `bin/streamline/{sl.common,sl.dlss_g,sl.interposer,sl.pcl,sl.reflex,nvngx_dlssg}.dll`. The `sl.*` files are version 2.14.16.0. All six match the [NVIDIA Streamline SDK v2.14.16](https://github.com/NVIDIA-RTX/Streamline/releases/tag/v2.14.16) Windows x64 release files. Streamline, Reflex, and third-party license notices are included in the ZIP. |
| Microsoft DirectX 12 Agility SDK | `bin/D3D12/D3D12Core.dll` from [Microsoft.Direct3D.D3D12 1.620.2](https://www.nuget.org/packages/Microsoft.Direct3D.D3D12/1.620.2). The Microsoft Agility SDK license files are included in the ZIP. |
| Microsoft Visual C++ v14 Runtime | `bin/{msvcp140,vcruntime140,vcruntime140_1}.dll`, version 14.50.35719.0. All three match the [LarpCity v1.3.0 Windows FULL package](https://github.com/larpcity/larp/releases/tag/v1.3.0). These files are subject to [Microsoft's Visual C++ redistribution terms](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files). Microsoft offers the [official v14 x64 redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/). |

The optional [dashdogy MFG Unlocker v1.7.3](https://github.com/dashdogy/MFG-Unlocker/releases/tag/v1.7.3) is downloaded directly from its author when selected. Its [MIT license](https://github.com/dashdogy/MFG-Unlocker/blob/v1.7.3/LICENSE) and [third-party notices](https://github.com/dashdogy/MFG-Unlocker/blob/v1.7.3/NOTICE.md) cover different components. See the notices for the Intel-derived program data and embedded dependencies.

The [matching LARP source snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/source/20261209-070501-404-b5102f7f0cac) includes the GPL-3.0 license for LARP. The launcher builds `larp.exe` from that source. Supplier DLLs keep their own license terms.
