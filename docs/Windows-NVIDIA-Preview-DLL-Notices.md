# Windows NVIDIA preview runtime files

The installation ZIP supplies launchers, settings samples, and replacement shaders. The installer retrieves the NVIDIA, Microsoft Agility SDK, and optional MFG files from their publishers. Visual C++ files come from the Microsoft Build Tools selected for compilation. The ZIP retains the suppliers' notices under `licenses/`.

The installer builds the DLSS 5 Neural Rendering compatibility DLL locally from the verified NVIDIA input and pinned openNR source. Pass `-SkipDlssNr` to skip it. For manual setup, follow the [DLSS 5 Neural Rendering guide](DLSS-Neural-Rendering.md).

## Download and copy manually

Use the x64 binaries listed below. Paths under **Copy to** are relative to the extracted `full-package` folder. Create the destination folders as needed. Download only from each publisher and verify the archive before extracting any DLL. To check a file in PowerShell, run `Get-FileHash -Algorithm SHA256 -LiteralPath '<path>'`.

| Component | Publisher archive | Archive SHA-256 | Extract from | Copy to |
| --- | --- | --- | --- | --- |
| NVIDIA DLSS 310.9.16.0 | [NVIDIA Streamline SDK 2.14.16 Windows x64 ZIP](https://github.com/NVIDIA-RTX/Streamline/releases/download/v2.14.16/streamline-sdk-v2.14.16.zip) | `32041E51DB0CAB709A271B72A352281B690C2ABBD669A827809401A5DD23956B` | `bin/x64/nvngx_dlss.dll`, `nvngx_dlssd.dll`, `nvngx_dlssg.dll` | `bin/dlss/` |
| NVIDIA Streamline 2.14.16 | Same NVIDIA archive | Same checksum | `bin/x64/` entries `sl.common.dll`, `sl.dlss_g.dll`, `sl.interposer.dll`, `sl.pcl.dll`, `sl.reflex.dll`, and `nvngx_dlssg.dll` | `bin/streamline/`. Copy the FG model here as well when installing DLSS plus Streamline. |
| DirectX 12 Agility SDK 1.620.2 | [Microsoft NuGet package](https://www.nuget.org/packages/Microsoft.Direct3D.D3D12/1.620.2) | `70489669C2BBEAF318B62D72B0AC3E753D521387BFC848C9763791C4E920BFCC` | Open the `.nupkg` as a ZIP and extract `build/native/bin/x64/D3D12Core.dll`. | `bin/D3D12/D3D12Core.dll` |
| Optional MFG Unlocker v1.7.3 | [dashdogy's release ZIP](https://github.com/dashdogy/MFG-Unlocker/releases/download/v1.7.3/MFGUnlocker-v1.7.3.zip) | `004A22747FD00AA0EA906B5D9A6F2F7EF35578631B7F3849DA73CBA811CD1222` | `MFGUnlocker.dll` | `bin/mfg/MFGUnlocker.dll` |

For **Visual C++**, install the [official Microsoft x64 Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/) or copy `msvcp140.dll`, `vcruntime140.dll`, and `vcruntime140_1.dll` from the selected Build Tools' `VC/Redist/MSVC/<version>/x64/Microsoft.VC143.CRT/` folder into `bin/`. Verify each copied DLL with `Get-AuthenticodeSignature -LiteralPath '<path>'`. The signature must be `Valid` and the signer must identify Microsoft Corporation. The version and resulting hashes depend on the selected Build Tools. [Microsoft redistribution terms](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files)

### Extracted DLL checksums

| File | SHA-256 |
| --- | --- |
| `nvngx_dlss.dll` | `D00B5B0AB29C3CA101B70C3A5ECB3A01B7EF33766A3383A28A18623083E6123E` |
| `nvngx_dlssd.dll` | `B49435AE346F227FEAFE7BBE937D88277EA0EE7323975EC06488F377FDB46CEE` |
| `nvngx_dlssg.dll`, both locations | `8D59D49B36410DD6B62FEF2503A5871D347415BD85D943FA0848563A95DD50C7` |
| `sl.common.dll` | `38EEA3B4209AFC455636EA372B5933D65FCC13BECEC6C84D101DCFC4D8648F75` |
| `sl.dlss_g.dll` | `3ED9538DF724993BEA8A050195A6A78B9C8C8A566D5B05ADE477AAB3C390E90F` |
| `sl.interposer.dll` | `B1D7395AEBD7B9722841D64DCF7433680020B6A8E421F851C16D5BA0C2182EDF` |
| `sl.pcl.dll` | `5698C38E722318681F215C9FE68E45B9BEDD51378ACC699D8EEE26E961E57770` |
| `sl.reflex.dll` | `443577E869352436FF7EC8F4D9C90418D3E95368436CE219261E0F4F07A38122` |
| `D3D12Core.dll` | `70A6D47D335B4A15180544C01A35B84474522A369DC582D85FE057313A3AEAA0` |
| `MFGUnlocker.dll` | `AE31D1D40AD47C017E7A61C94B40EE828475EBC544BF4A84711C70B7FA46DB7C` |

The [MFG Unlocker license](https://github.com/dashdogy/MFG-Unlocker/blob/v1.7.3/LICENSE) and [third-party notices](https://github.com/dashdogy/MFG-Unlocker/blob/v1.7.3/NOTICE.md) cover different components. The [matching LARP source snapshot](https://github.com/fsamareanu/CNF-Larp-Custom/tree/snapshots/source/20261209-140256-270-37203b0ad13b) includes LARP's GPL-3.0 license.
