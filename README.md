# 1.3.1-1-dev

This branch contains the build recipe for the Series X comparison. It starts at
[LarpCity v1.3.1](https://github.com/larpcity/larp/tree/01a5913403c77f5f86823079791e963f92998daf)
and follows [DILIH v1.4](https://github.com/RicerBoy/DropItLikeItsHot/tree/c5f92c0f9d79d53ee811366598148e6f41538a87)
on all runtime differences, including deletions. Agent instructions, repository
hooks and GitHub administration are excluded from the overlay.

## Build

Install Git for Windows (tested with 2.56.1), PowerShell 7.4 or newer, Node.js
24, Rustup with the 1.98.1 MSVC toolchain, Visual Studio C++ x64 build tools
and the Windows SDK. Use a short path with enough space for a release build.
On D the script requires 730 GiB free for the local benchmark reserve.

```powershell
git clone --single-branch --branch 1.3.1-1-dev https://github.com/fsamareanu/CNF-Larp-Custom.git perf131
Set-Location perf131
pwsh -NoProfile -File ./Build.ps1
```

Each run uses a new directory. Pass `-Output ./another-build` to repeat.
`-SourceOnly` stops after replay. `-Test` adds the locked release workspace tests.
The default run fetches both tags and downloads the two release ZIPs. To use
local copies supply `-LarpZip` and `-DilihZip`. Both archives must match the
SHA-256 values in [the lock file](configuration/stack.json). Network access
to the source repositories and Cargo dependencies is still needed.

The eight Git patches appear in `build/patches`. Each is generated with Git,
hashed and applied with `git apply --index`. The final staged tree must be
`17ed4c1d53f6e6154d10b5fa9620f57eafe24336`. Check it with
`git -C build/source write-tree`. HEAD remains at the base commit. A clean
Git diff against the donor outside the three exclusions is mandatory.
The check covers the source content. PE timestamps, debug paths and linker
versions can affect the executable hash. Keep the two upstream sources and
archives available privately for disaster recovery. This branch contains no
third-party payloads, local saves or proprietary shader sources.

## Runtime

The output is `build/runtime/bin/larp.exe`. The normal x64 build uses the
donor release profile. Only the locally compiled program goes into the runtime.
The packaging script verifies 134 DXIL programs and 69 sidecars from the
official 1.4 package. It reads three checksum-identified compressed blocks
from the verified release locally and writes five data files through the
supported pipeline cache layout. Keep those five files when refreshing the
cache, or rebuild the package. The release names a different private build
commit, so the public source and the vendor binary have separate identities.

Use `runtime/configure.cmd` to choose your own local folder, then
`runtime/series-x.cmd`. The stock 1.3.1 launcher and options are included.
The benchmark profile uses 4K DLSS Performance M, SDR, Reflex on, FG off,
high soft shadows and the donor's default smooth pacing and exposure.
Settings left at default are omitted. No pre-warmed caches, profile changes,
game files or saved progress are supplied. The build never starts the game.

For a disposable test fixture only, run
`./scripts/Enable-Input.ps1 -Runtime ./build/runtime` before launch to generate
the unattended input sequence. It can advance menus and should stay out of
a live installation. No machine-specific driver profile is selected.

Keep generated source, extracted files, local patches, tables and binaries
private. Follow each upstream license and asset policy. The output manifest
in `build/SHA256SUMS.txt` describes the package before configuring or running it.
