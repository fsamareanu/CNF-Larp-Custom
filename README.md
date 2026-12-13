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

The eight ordinary Git patches are checked into `patches/`. The builder verifies
their SHA-256, checks applicability and runs `git apply --index` in order.
It never generates a diff to apply during the build. For excluded files (including
shader deletions, title-specific code, packaging, licenses and vendor content),
`external` lists exact path hashes and the action per stage. Git restores only
those paths from the locked donor or removes them when absent there. The
original unfiltered diff hashes are recorded for provenance. Each intermediate
tree is verified. The final staged tree must be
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
official 1.4 package. It adds the one missing default-heap water compute shader from v1.3.1, giving
135 compiled shaders plus 69 sidecars. Overlaps retain DILIH's version.
It reads three checksum-identified compressed blocks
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
the unattended input sequence. The helper appends its absolute path to
`user.env`. Run it after placing the fixture in its final location.
Keep all `LARP_*` overrides in `user.env` beside `options.ini`, one
`NAME=value` per line. Leave the shipped launcher unchanged.
The input sequence can advance menus and should stay out of
a live installation. No machine-specific driver profile is selected.

Keep generated source, extracted files, local patches, tables and binaries
private. Follow each upstream license and asset policy. The output manifest
in `build/SHA256SUMS.txt` describes the package before configuring or running it.

## Shader source inspection

From a Visual Studio x64 developer PowerShell with the Windows SDK tools
on PATH, run the following after building.

```powershell
pwsh -NoProfile -File scripts/Export-Variants.ps1 -Runtime ./build/runtime -Output ./variants
```

The local `variants/source` directory contains 49 textual DXIL assembly files.
These can be reassembled with the included C++ source and the Windows SDK.
They retain the compiled instructions and bindings. The original high-level
HLSL, comments and variable names cannot be recovered exactly. The checker
validates each new container and compares the disassembled text, allowing
only a different shader hash comment. It never replaces runtime shaders.
Keep the local dumps and verification outputs outside Git under the
[donor's asset rules](https://github.com/RicerBoy/DropItLikeItsHot/blob/v1.4/docs/asset-policy.md).
No binary payloads are committed.

## Attribution

The patch series is derived from the two revisions linked above, under
GPL-3.0-or-later. Credit to CNF, the LarpCity contributors, RicerBoy and
DropItLikeItsHot contributors, Marvisak and the VIctory contributors.
See [upstream credits](https://github.com/RicerBoy/DropItLikeItsHot/blob/v1.4/CREDITS.md)
and the license notices preserved by the build.
## Optional early-frame recorder

The standard build excludes these diagnostic patches. From the repository root in PowerShell 7.4 or later, choose a fresh output directory.

```powershell
$out = Join-Path $PWD 'build/recorder'
./Build.ps1 -Output $out -SourceOnly
./scripts/Apply-Recorder.ps1 -Source "$out/source"
./scripts/Compile.ps1 -Source "$out/source" -Output $out
node scripts/Analyze-Handoff.cjs test
```

Use an isolated fixture with matching shader replacements. Create a fresh capture directory and put the following in its launcher profile’s user.env beside options.ini. Replace the example path with an absolute path to a new file.

```text
LARP_HANDOFF_CAPTURE=D:\captures\run01\handoff.csv
LARP_WAIT_PROFILE=1
```

The recorder captures the first 15 seconds after DLSS initialization and exports once after about 16 seconds. Allow the export to finish. Existing files are never overwritten. Run `node scripts/Analyze-Handoff.cjs D:\captures\run01` to verify the capture and write handoff-frames.json. Keep outputs private.

The analyzer checks the 3–14.5 second interval and prints the longest frame ending at 8.25–8.50 seconds for the recurring early hitch. Inspect the JSON for other frames. Times are microseconds. Thread cycles indicate work, not elapsed time. Overlapping waits and calls are counted once. Unexplained time may include uninstrumented work or descheduling. Recording spans inferred from same-thread resets and closes and fence correlations are clues, not proof of causality. This is a diagnostic sample, separate from performance scoring.
