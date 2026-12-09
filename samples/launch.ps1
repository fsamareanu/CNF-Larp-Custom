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
$env:LARP_WEATHER_FIX = '1'           # DILIH #209: repair dynamic weather, seasonal progression and stuck weather on supported builds.

# Custom stuff
#Streamline support
$env:LARP_FG_BACKEND     = 'streamline'
# Experimental: release orphaned host buffer copies after eight idle frames.
$env:LARP_MEMORY_ORPHANS   = '1'
#Because I'm too lazy to press alt+enter
$env:LARP_DISPLAY_MODE     = 'borderless'
#And I reaaaaly like HDR
$env:LARP_HDR              = '1'
$env:LARP_HDR_PAPER_WHITE  = '200'     # SDR HUD/UI paper white in HDR10 (nits).
$env:LARP_HDR_MAX_NITS     = '1200'    # XG27AQDMG peak luminance reported to the title (nits).

# Here be dragons

#Unlock Multi Frame Generation for my 4090
$env:LARP_MFG_UNLOCKER = '1'
#And we use https://github.com/dashdogy/MFG-Unlocker for it
$env:LARP_MFG_UNLOCKER_DLL = Join-Path $PSScriptRoot 'mfg\MFGUnlocker.dll'
#We have a fast NVME drive, might just as well use it.
$env:LARP_DSTORAGE_STAGING_MB = '256'
# DirectStorage starts older batches first and wakes one worker per read by default.
# $env:LARP_DSTORAGE_ORDER = 'fair'      # Restore fair scheduling for an A/B test.
# $env:LARP_DSTORAGE_WAKE = 'all'        # Restore the old wake-all behavior.
# $env:LARP_HEAP_AHEAD = 'report'        # Count heap activity without preallocating. Use '1' to preallocate.
# $env:LARP_HEAP_AHEAD_UPLOAD_MB = '1024'  # Retained upload-heap bound when heap preallocation is enabled.
# $env:LARP_HEAP_AHEAD_UPLOAD_HEAPS = '4'  # Upload heaps to preallocate at startup when enabled.
# The #2811 stale shader-user-data fix is automatic on NVIDIA graphics pipelines.
#Pipeline stuff
$env:LARP_PIPELINE_WAIT_MS = '8'      # #1642/#1643: 8 ms per-frame wait budget, author-tested RTX 4080 profile.
$env:LARP_PIPELINE_WAIT_MULTI_DROP = '1' # #1643: allow repeated skips only for non-lasting mesh PSOs; watch for pop-in.
$env:LARP_COLOUR_FIRST = '1'
# Above-normal XMA audio decoder thread priority to reduce scheduling-related underruns.
$env:LARP_XMA_PRIORITY = '1'


# DILIH 1.2.3 troubleshooting and A/B controls
# $env:LARP_RECORD_SIDE = '1'             # Default. Use 0 to let the title manage recording priorities.
# $env:LARP_RECORD_SIDE_PARTS = 'priority' # Default. Priority only, with no CPU reserve.
# $env:LARP_PRIORITY_BOOST = 'keep'       # Default. Use 0 to pass the title's Windows boost request through.
# $env:LARP_DENORMALS = 'flush'            # Default. Use keep to retain the host's denormal mode.
# $env:LARP_COPY_SLABS = 'verify'          # Verify sample copies. Use report to count, or 0 to bypass.
# $env:LARP_ONE_MAKER = 'report'           # Count duplicate makers. Use 0 to disable coordination.
# $env:LARP_BUFFER_AHEAD = '1'            # Opt-in A/B. Off by default; report measures without preparing.
# $env:LARP_BUFFER_AHEAD_FRAME_MB = '32'  # Default maximum MiB prepared per frame when enabled.
# $env:LARP_BUFFER_AHEAD_FRAME_N = '32'   # Default maximum requests prepared per frame.
# $env:LARP_BUFFER_AHEAD_IDLE_MB = '128'  # Default maximum MiB prepared and still idle.
# $env:LARP_BUFFER_AHEAD_LEAD_MS = '5'    # Default lead used by buffer-ahead reporting.
# $env:LARP_WC_KEEP = '0'                 # Bypass WC page reuse for comparison.
# $env:LARP_WC_KEEP_MB = '64'             # Default retained WC budget and maximum accepted ceiling.
# $env:LARP_MEMORY_SAVER = 'auto'         # Default. Earlier idle-copy release on hosts with up to 32 GiB RAM.
# $env:LARP_SHADER_SAVE_ONLY = 'f0c91b4d2578f5bf,eb9a057a81d18c42' # Filter an existing LARP_SHADER_SAVE capture.

# Optional performance / troubleshooting switches.
# Recommended performance overrides are active; other optional settings remain commented.
# Default-enabled optimizations are left implicit unless deliberately overridden.

# CPU scheduling and storage.
$env:LARP_BG_CORES = 'free'            # Disable background E-core isolation (PR #1983).
# $env:LARP_TITLE_PRIORITIES = '1'       # Raise low-priority title threads; lower pipeline workers.
# $env:LARP_PROCESS_PRIORITY = 'above_normal' # Raise the entire process priority.
# $env:LARP_WAIT_SPIN_US = '50'          # Opt-in short polling before title waits; capped at 200 us.
# $env:LARP_DSTORAGE_WORKERS = '12'      # Override memory-aware decompression worker count (1-64).

# Pipeline cache / RAM.
# $env:LARP_PRELOAD_THREADS = '12'       # Override shader compiler worker count (1-32; more workers use more RAM).
# $env:LARP_PIPELINE_HOLD_PRIORITY = 'normal' # Raise compiler priority during initial menu hold.
$env:LARP_TRANSLATION_CACHE_MB = '0'   # #2016: Unlimited normal retention. Use 512 for a 512 MiB comparison.
$env:LARP_KEEP_DRAWN_PIPELINES = '0'   # Disable default retention of previously drawn graphics pipelines.
# $env:LARP_KEEP_GRAPHICS_PIPELINES = '1' # Retain all warmed graphics PSOs; 64 GB+ RAM and ample commit only.
# $env:LARP_QUAD_VARIANT_WAIT = '1'      # Wait for quad-mask variant instead of drawing with base pipeline.
# $env:LARP_HOST_NATIVE16 = '0'         # Diagnose native FP16 on a supported GPU while retaining the default shader mask.
# $env:LARP_QUAD_PREWARM = '1'           # Prewarm extra quad variants at startup and world load, using more RAM and commit.

# Texture streaming / VRAM.
# $env:LARP_KEPT_MIPS_MB = '512'         # Override unused texture mip cache ceiling in MiB; 0 disables cache.
# $env:LARP_TEXTURE_DETAIL = '1'         # Stream textures one mip level coarser (0 full, 2 two levels down).

# DLSS / Streamline / HDR.
# #433 workaround. Wait for eligible ahead-present submissions with frame generation off or using Streamline.
# Successful native NGX frame generation bypasses this wait.
$env:LARP_PRESENT_WAIT = '1'
$env:LARP_DLSS_BIAS_MASK = '1'         # #1558: feed title reactive mask to DLSS; disable if shimmer occurs.
$env:LARP_SLFG_CLIP_MATRICES = '1'     # #1558: Streamline FG uses title camera transforms; existing approved setting.
$env:LARP_DLSS_NR = '1'                # #3157: enable DLSS neural rendering; RTX 4090 requires a verified local openNR DLL.
$env:LARP_DLSS_NR_PATH = $env:LARP_DLSS_PATH # #3157: verified openNR nvngx_dlssnr.dll in bin\dlss; see docs/DLSS-Neural-Rendering.md.
# $env:LARP_B8F3F797_REPLACE = 'auto'     # #1964: enable replacement on discrete NVIDIA Wave32; upstream recommended default.
# $env:LARP_DLSS_RR_PRESET = 'f'       # Enhanced RR model (F by default). Select DLSS-RR in F10.
# $env:LARP_DLSS_RR_HIT_DIST = '0'     # Troubleshoot by disabling hit-distance capture and dependent specular motion.
# $env:LARP_DLSS_RR_SPEC_MV = '0'      # Disable analytic specular motion while keeping the hit-distance guide.
# $env:LARP_DLSS_RR_GUIDE_FILTER = '0' # Disable depth-aware Toksvig normal and roughness filtering.
# $env:LARP_DLSS_RR_ENV_BRDF = '0'     # Disable view-dependent environment BRDF correction.
# $env:LARP_DLSS_RR_RT_BLEND = '1'    # Stock temporal history. Lower values are experimental and require a restart.
# $env:LARP_DLSS_RR_SHADOW_DENOISER = '0' # Bypass the stock shadow filter when troubleshooting the 1.3.0 RR beta.
$env:LARP_REFLEX_SLEEP = '0'          # Skip pre-tick Reflex sleep; may increase input latency.

# #1012/#1013 painted HUD sections. Uncomment overrides as needed. F9 chooses panel size.
# $env:LARP_PANEL_SYSTEM = '1'         # Show system information.
# $env:LARP_PANEL_HARDWARE = '1'       # Show CPU/GPU hardware and utilization.
# $env:LARP_PANEL_PICTURE = '1'        # Show picture settings and NR status.
# $env:LARP_PANEL_POOLS = '1'          # Show video memory pool usage.
# $env:LARP_PANEL_PIPELINES = '1'      # Show pipeline counters.
# $env:LARP_PANEL_MINI_GRAPHS = '1'    # Show mini graphs.
# $env:LARP_PANEL_COST = '1'           # Show overlay timing/cost.
# $env:LARP_PANEL_SUBMIT = '1'         # Show submission timing.
# $env:LARP_PANEL_FPS_GRAPH = '1'      # Show FPS graph.
# $env:LARP_PANEL_FRAME_GRAPH = '1'    # Show frame-time graph.
# $env:LARP_PANEL_LARGE_FPS = '1'      # Show large FPS column.
# $env:LARP_PANEL_LARGE_TIME = '1'     # Show large frame-time column.
# $env:LARP_PANEL_LARGE_INFO = '1'     # Show large info column.
# $env:LARP_PANEL_LARGE_PICTURE = '1'  # Show large picture column.
# $env:LARP_PANEL_LARGE_GPU = '1'      # Show large GPU column.
# $env:LARP_PANEL_LARGE_CPU = '1'      # Show large CPU column.
# $env:LARP_PANEL_LARGE_RESPONSE = '1' # Show large response column.

# Diagnostics (leave commented for normal performance testing).
# $env:LARP_GPU_TIMING = '1'             # Serialize GPU submissions to isolate late-submission issues.
# $env:LARP_PIX = '1'                    # Load installed Microsoft PIX capture DLLs before device creation.
# $env:LARP_PIX_MARKERS = 'log'          # Log decoded markers. Use all to also forward or 0 to disable.
# $env:LARP_SHADER_REPLACE = '0'         # Use translated shaders to isolate a replacement-shader issue.
# $env:LARP_SHADER_OPT = '127'           # Diagnose native FP16 by clearing bit 1024 and keeping the other default bits.
# $env:LARP_D3D12_DRED = '1'             # Collect device-removal details and enable object naming.
# $env:LARP_DLSS_LOG = '1'               # Include NVIDIA NGX messages in play.log.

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
