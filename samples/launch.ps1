# Sample launcher: copy to the installed bin folder; never deployed automatically.
# Starts the game with the program in this folder, in its window, and waits for it to end. Started by
# series-x.cmd (the game sees an Xbox Series X) and series-s.cmd (which passes -SeriesS); both hand on
# -Intro, which keeps the game's intro video.
#
# The game's folder is read from game-dir.txt (configure.cmd writes it), the frame-rate cap and the
# stream budget from options.ini, both in the package's folder, at each launch. The shader cache, the
# game's saves and settings, and the log stay there too: cache\, data\, logs\play.log (written anew at
# each launch).
param([switch]$Intro, [switch]$SeriesS)
$ErrorActionPreference = 'Stop'
$bin = $PSScriptRoot
$here = Split-Path -Parent $bin

$gameFile = Join-Path $here 'game-dir.txt'
if (-not (Test-Path $gameFile)) { throw 'no game-dir.txt: run configure.cmd first' }
$gameDir = (Get-Content $gameFile -TotalCount 1).Trim()
$title = Join-Path $gameDir 'game_scarlett_master.exe'
if (-not (Test-Path $title)) { throw "no game at ${title}: run configure.cmd again" }

# options.ini: `key = value` lines, `;` starts a comment. A key left out keeps the value below.
$ini = Join-Path $here 'options.ini'
$opt = @{ frame_rate = '60'; stream_budget = 'default' }
if (Test-Path $ini) {
    foreach ($line in Get-Content $ini) {
        $t = ($line -replace '[;#].*$', '').Trim()
        if (-not $t) { continue }
        $k, $v = $t -split '=', 2 | ForEach-Object { $_.Trim().ToLowerInvariant() }
        if ($null -eq $v -or -not $opt.ContainsKey($k)) { throw "${ini}: not an option: $line" }
        $opt[$k] = $v
    }
}
if ($opt['frame_rate'] -notin '30', '40', '60') {
    throw "${ini}: frame_rate is 30, 40 or 60, not $($opt['frame_rate'])"
}
if ($opt['stream_budget'] -notmatch '^(default|[1-9][0-9]{0,6})$') {
    throw "${ini}: stream_budget is default or a number of MB (as 2000), not $($opt['stream_budget'])"
}

# Only these switches: none taken over from the shell this is started in.
Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
$env:LARP_CACHE_DIR = Join-Path $here 'cache'
$env:LARP_DATA_DIR = Join-Path $here 'data'
$env:LARP_FRAME_RATE = $opt['frame_rate']
$env:LARP_DLSS_PATH = Join-Path $bin 'dlss'
$env:LARP_FSR_PATH = Join-Path $bin 'fsr'
$env:LARP_DS_TRIGGERS = '1'
$env:LARP_PROMPTS = 'auto'
$env:LARP_TRAINER = '1'

# Custom stuff
#Streamline support
$env:LARP_FG_BACKEND     = 'streamline'
#Because I'm too lazy to press alt+enter
$env:LARP_DISPLAY_MODE     = 'borderless'
# HDR is opt-in. Uncomment to enable it on a compatible display.
# $env:LARP_HDR             = '1'
# $env:LARP_HDR_PAPER_WHITE = '200'    # SDR HUD/UI paper white in HDR10 (nits).
# $env:LARP_HDR_MAX_NITS    = '1200'   # Set this to your display's calibrated peak luminance.

# Here be dragons

# Enable only after installing the optional dashdogy MFG Unlocker DLL.
$enableMfgUnlocker = $false
if ($enableMfgUnlocker) {
    $mfgDll = Join-Path $PSScriptRoot 'mfg\MFGUnlocker.dll'
    if (!(Test-Path -LiteralPath $mfgDll -PathType Leaf)) { throw "MFG Unlocker DLL not found: $mfgDll" }
    $env:LARP_MFG_UNLOCKER = '1'
    $env:LARP_MFG_UNLOCKER_DLL = $mfgDll
} else {
    # v1.3.1 auto-detects an installed unlocker unless explicitly disabled.
    $env:LARP_MFG_UNLOCKER = '0'
}
#We have a fast NVME drive, might just as well use it.
$env:LARP_DSTORAGE_STAGING_MB = '256'
# The #2811 stale shader-user-data fix is automatic on NVIDIA graphics pipelines.
#Pipeline stuff
$env:LARP_PIPELINE_WAIT_MS = '16'


#Frame pacing improvements
$env:LARP_SPLIT_LATE_SUBMISSIONS = '1' # #3326. Send safe groups of a large submission as CPU preparation completes.
$env:LARP_COALESCE_SENDS = '1'         # #2581. Batch graphics helper lists and reduce separate queue submissions.
$env:LARP_FRAME_GENERATOR = 'skodar'  # #4856. Use Skodar's Streamline frame generation path.
$env:LARP_FRAME_GENERATION = '2x'      # Start Skodar at 2x on supported NVIDIA hardware with Streamline installed.
$env:LARP_CULL_FIRST = '1'         # Wait for critical culling pipelines to avoid stale indirect draw counts.
$env:LARP_INFLATE = 'libdeflate'  # Use the whole-buffer zlib decoder for DirectStorage, with zlib-rs fallback.
$env:LARP_TEX_AHEAD = '1'         # Prepare uploaded mip textures before the graphics submission.
# #5104 runs automatically and reclaims finished command allocators away from the submission hot path.

# Optional performance / troubleshooting switches.
# Recommended performance overrides are active; other optional settings remain commented.
# Default-enabled optimizations are left implicit unless deliberately overridden.

# CPU scheduling and storage.
# $env:LARP_WAIT_SPIN_US = '50'          # Opt-in short polling before title waits; capped at 200 us.
# $env:LARP_DSTORAGE_WORKERS = '12'      # Override memory-aware decompression worker count (1-64).
# $env:LARP_DSTORAGE_ORDER = 'fair'     # Compare the earlier fair scheduler with the default oldest-batch ordering.
# $env:LARP_DSTORAGE_WAKE = 'all'       # Compare waking all waiting workers with the default targeted wakeups.

# Pipeline cache / RAM.
# $env:LARP_PRELOAD_THREADS = '12'       # Override shader compiler worker count (1-32; more workers use more RAM).
# $env:LARP_PIPELINE_HOLD_PRIORITY = 'normal' # Raise compiler priority during initial menu hold.
$env:LARP_KEEP_DRAWN_PIPELINES = '0'   # Set to 1 to retain previously drawn graphics pipelines at a memory cost.
# $env:LARP_PSO_LOOKAHEAD = '1'        # Prepare ranked graphics pipelines on later runs. Requires drawn retention off.
# $env:LARP_KEEP_GRAPHICS_PIPELINES = '1' # Retain all warmed graphics PSOs; 64 GB+ RAM and ample commit only.
# $env:LARP_QUAD_VARIANT_WAIT = '1'      # Wait for quad-mask variant instead of drawing with base pipeline.
# $env:LARP_QUAD_PREWARM = '1'           # Prewarm extra quad variants at startup and world load, using more RAM and commit.

# Texture streaming / VRAM.
# $env:LARP_KEPT_MIPS_MB = '512'         # Override unused texture mip cache ceiling in MiB; 0 disables cache.
# $env:LARP_TEXTURE_DETAIL = '1'         # Stream textures one mip level coarser (0 full, 2 two levels down).

# DLSS / Streamline / HDR.
# $env:LARP_DLSS_PRESET = 'auto'        # Pins DLSS SR preset at startup. Unset uses M unless changed in F10.
# $env:LARP_SLFG_NO_CAMERA = '1'       # Troubleshoot Streamline FG with the title camera disabled.
# $env:LARP_DLSS_RR_PRESET = 'default'   # Ray Reconstruction model: default, d, e or f.
# $env:LARP_REFLEX_SLEEP = '0'          # Skip pre-tick Reflex sleep; may increase input latency.

# Experimental performance comparisons (opt-in).
# $env:LARP_FEED_DIRECT = '1'           # Direct fed-heap writes on supported Windows GPU upload heaps.
# $env:LARP_FP16_FULL = '1'             # Native FP16 lowering on supported hardware. Changes shader and pipeline cache identity.

# Compute barriers, fence waits, and direct object uploads
$env:LARP_COMPUTE_CHAIN = '1'       # Narrow eligible global barrier waits inside compute-only chains.
$env:LARP_COMPUTE_CHAIN_TEX = '1'   # Extend narrowing to eligible texture barriers. Also enables the global chain.
$env:LARP_BARRIER_COALESCE = '1'    # Combine adjacent compatible title barriers before dependent work.
$env:LARP_SYNC_AFTER_COMPUTE = '1'  # Narrow shading waits before compute and restore graphics waits before graphics work.
$env:LARP_OBJECT_DIRECT = '1'      # Write idle buffer objects in place on supported GPU upload heaps. Falls back to staging.
$env:LARP_OPT_FENCE_WAIT = '1'     # Park the supported title fence wait after a short spin. Set 0 to compare the original wait.

# Diagnostics (leave commented for normal performance testing).
# $env:LARP_SUBMIT_AHEAD = '1'         # A/B test: prepare queued GPU submissions on a worker. Requires late submission.
# $env:LARP_SUBMIT_AHEAD_LOGGING_ENABLE = '1' # Count requests and command lists on the submit-ahead worker once a minute.
# $env:LARP_GPU_TIMING = '1'             # Serialize GPU submissions to isolate late-submission issues.
# $env:LARP_SETTLE_AT_PRESENT = '1'      # Wait at each present to troubleshoot texture flicker. Can reduce throughput.
# $env:LARP_PIX = '1'                    # Load installed Microsoft PIX capture DLLs before device creation.
# $env:LARP_PIX_MARKERS = 'log'          # Log decoded markers. Use all to also forward or 0 to disable.
# $env:LARP_SHADER_REPLACE = '0'         # Use translated shaders to isolate a replacement-shader issue.
# $env:LARP_D3D12_DRED = '1'             # Collect device-removal details and enable object naming.
# $env:LARP_DLSS_LOG = '1'               # Include NVIDIA NGX messages in play.log.

# Optional: enable DLSS 5 Neural Rendering at launch once the verified NR DLL is installed.
# $env:LARP_DLSS_NR = '1'

# Optional: force DLSS Ray Reconstruction instead of selecting it in F10.
# $env:LARP_UPSCALER = 'dlss-rr'

$logs = Join-Path $here 'logs'
New-Item -ItemType Directory -Force $env:LARP_CACHE_DIR, $env:LARP_DATA_DIR, $logs | Out-Null
$log = Join-Path $logs 'play.log'
Set-Location $here
$args_ = @('run', "`"$title`"", '--execute')
if ($SeriesS) { $args_ += @('--console', 'series-s') }
if ($opt['stream_budget'] -ne 'default') { $args_ += @('--stream-budget', $opt['stream_budget']) }
$args_ += '--'
if (-not $Intro) { $args_ += '-skipToIIS' }
Write-Host "game: $title, as an Xbox Series $(if ($SeriesS) { 'S' } else { 'X' })"
Write-Host "options.ini: $($opt['frame_rate']) frames a second, stream budget $($opt['stream_budget'])"
Write-Host "log:  $log"
$p = Start-Process -FilePath (Join-Path $bin 'larp.exe') -ArgumentList $args_ -NoNewWindow -PassThru `
    -RedirectStandardOutput $log -RedirectStandardError "$log.err"
$null = $p.Handle
$p.WaitForExit()
Get-Content "$log.err" | Add-Content $log
Remove-Item -LiteralPath "$log.err"
Write-Host "exit $($p.ExitCode)"
exit $p.ExitCode
