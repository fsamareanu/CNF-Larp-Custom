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
# Optional: uncomment to enable MFGUnlocker (DLSS FG on RTX 30-series) or HDR10 output:
# $env:LARP_MFG_UNLOCKER = '1'
# $env:LARP_HDR = '1'

# Custom stuff
#Streamline support
$env:LARP_FG_BACKEND     = 'streamline'
# Experimental: release orphaned host buffer copies after eight idle frames.
$env:LARP_MEMORY_ORPHANS   = '1'
#Because I'm too lazy to press alt+enter
$env:LARP_DISPLAY_MODE     = 'borderless'
#And I reaaaaly like HDR
$env:LARP_HDR              = '1'

# Here be dragons

#Unlock Multi Frame Generation for my 4090
$env:LARP_MFG_UNLOCKER = '1'
#And we use https://github.com/dashdogy/MFG-Unlocker for it
$env:LARP_MFG_UNLOCKER_DLL = Join-Path $PSScriptRoot 'mfg\MFGUnlocker.dll'
#We have a fast NVME drive, might just as well use it.
$env:LARP_DSTORAGE_STAGING_MB = '256'
#Pipeline stuff
$env:LARP_PIPELINE_WAIT_MS = '16'
$env:LARP_PIPELINE_WAIT_MULTI_DROP = '0'
$env:LARP_COLOUR_FIRST = '1'
# Normal XMA audio decoder thread priority.
$env:LARP_XMA_PRIORITY = '0'

# Optional performance / troubleshooting switches.
# Uncomment only the settings you want to override; test one change at a time.
# Default-on switches below use 0 for an A/B test that disables the optimization.

# CPU / GPU submission (default on, including the two new PR #1959 switches).
# $env:LARP_FAST_HEAP_TABLES = '0'       # Disable fast heap-table lookup cache.
# $env:LARP_OPT_COPY_BATCH = '0'         # Disable upload batching and coalescing.
# $env:LARP_OPT_VIEW_MIRROR = '0'        # Disable descriptor mirror fast path.
# $env:LARP_OPT_LIST_REUSE = '0'         # Disable command-list recycling fast path.
# $env:LARP_OPT_RELEASE_HELD = '0'       # Disable nonblocking release and background COM reaper.
# $env:LARP_EARLY_COPY_FLUSH = '0'       # Disable early copy-queue DMA and immediate fence signals.
# $env:LARP_ASYNC_SUBMIT = '0'           # Disable asynchronous FIFO submission worker; use synchronous submission.

# CPU scheduling and storage.
# $env:LARP_BG_CORES = 'free'            # Disable background E-core isolation (PR #1983).
# $env:LARP_TITLE_PRIORITIES = '1'       # Raise low-priority title threads; lower pipeline workers.
# $env:LARP_PROCESS_PRIORITY = 'above_normal' # Raise the entire process priority.
# $env:LARP_WAIT_SPIN_US = '50'          # Opt-in short polling before title waits; capped at 200 us.
# $env:LARP_DENORMALS = 'keep'            # Disable default flush-to-zero for title threads.
# $env:LARP_DSTORAGE_WORKERS = '12'      # Override memory-aware decompression worker count (1-64).

# Pipeline cache / RAM.
# $env:LARP_PRELOAD_THREADS = '12'       # Override shader compiler worker count (1-32; more workers use more RAM).
# $env:LARP_PIPELINE_HOLD_PRIORITY = 'normal' # Raise compiler priority during initial menu hold.
# $env:LARP_PSO_LOOKAHEAD = '1'          # Replay likely first-use graphics pipelines; may increase RAM use.
# $env:LARP_KEEP_DRAWN_PIPELINES = '0'   # Disable default retention of previously drawn graphics pipelines.
# $env:LARP_KEEP_GRAPHICS_PIPELINES = '1' # Retain all warmed graphics PSOs; 64 GB+ RAM and ample commit only.
# $env:LARP_PIPELINE_BLOBS = '0'         # Disable compiled disk blobs; forces recompilation.
# $env:LARP_SHADER_PACK = '0'            # Disable memory-mapped shader translation pack (PR #1108).
# $env:LARP_QUAD_VARIANT_WAIT = '1'      # Wait for quad-mask variant instead of drawing with base pipeline.

# Texture streaming / VRAM.
# $env:LARP_RESIDENCY_PRIORITY = '0'     # Disable tiered WDDM residency priorities (PR #1450).
# $env:LARP_KEPT_MIPS_MB = '512'         # Override unused texture mip cache ceiling in MiB; 0 disables cache.
# $env:LARP_FILLED_LEVELS = '0'          # Disable protection against sampling mip levels without uploaded bytes.
# $env:LARP_CULL_FIRST = '0'             # Disable forced waits for culling pipelines; may cause visual defects.
# $env:LARP_TEXTURE_DETAIL = '1'         # Stream textures one mip level coarser (0 full, 2 two levels down).

# DLSS / Streamline / HDR.
# $env:LARP_DLSS_BIAS_MASK = '1'         # Feed title reactive mask to DLSS; may introduce shimmer.
# $env:LARP_SLFG_CLIP_MATRICES = '1'     # Pass title camera matrices to Streamline FG instead of defaults.
# $env:LARP_DLSS_RR_PRESET = 'default'   # Ray Reconstruction model: default, d, e or f.
# $env:LARP_REFLEX_SLEEP = '0'          # Skip pre-tick Reflex sleep; may increase input latency.
# $env:LARP_SL_BUFFERS = '4'             # Streamline swap-chain buffers (2-8).
# $env:LARP_HDR_PAPER_WHITE = '150'      # HDR HUD/UI brightness in nits (80-500).
# $env:LARP_HDR_MAX_NITS = '1000'        # Override display peak luminance; otherwise use EDID.

# Diagnostics (leave commented for normal performance testing).
# $env:LARP_D3D12_DRED = '1'             # Collect device-removal diagnostics; markers adds per-draw overhead.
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
