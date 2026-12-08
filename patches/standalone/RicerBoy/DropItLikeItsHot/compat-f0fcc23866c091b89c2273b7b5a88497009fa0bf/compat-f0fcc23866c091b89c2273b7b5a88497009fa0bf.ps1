function Apply-LarpPrecompilePort {
    param([string]$RepoRoot)
    $app = 'apps/larp/src/main.rs'
    Edit-LarpSource $app "mod pieces;`nmod run;" "mod pieces;`nmod precompile;`nmod run;"
    $old = @'
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    $new = @'
    /// Compile the shaders and recorded pipelines into the game caches before play.
    Precompile {
        /// Files or folders containing shader containers; omit for recorded pipelines only.
        paths: Vec<PathBuf>,
        /// Only previously drawn graphics, their recorded quad variants, and compute pipelines.
        #[arg(long)]
        used_only: bool,
        /// Return immediately when the completion stamp matches.
        #[arg(long)]
        if_needed: bool,
        /// Number of workers (1-64).
        #[arg(long, value_parser = clap::value_parser!(u16).range(1..=64))]
        jobs: Option<u16>,
    },
    /// Show the paths the environment gives (`LARP_GAME_DIR`,
'@
    Edit-LarpSource $app $old $new
    Edit-LarpSource $app '        Command::Config => show_config(),' @'
        Command::Precompile { paths, used_only, if_needed, jobs } => {
            precompile::run(paths, used_only, if_needed, jobs.map(usize::from))
        }
        Command::Config => show_config(),
'@
    Edit-LarpSource 'apps/larp/src/run.rs' 'fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)' 'pub(crate) fn pipelines_dir(cfg: &larp_core::Config, settings: &Path)'
    Edit-LarpSource 'crates/larp-gpu/src/pipeline.rs' 'mod make;' "mod make;`npub mod precompile;"
    Edit-LarpSource 'crates/larp-hle/src/modules/d3d12x.rs' 'pub use larp_gpu::shader_replace;' "pub use larp_gpu::shader_replace;`npub use larp_gpu::pipeline::precompile;"
    Edit-LarpSource 'crates/larp-gpu/src/pipeline/make.rs' 'fn left_out(shaders: &[Arc<Shader>])' 'pub(super) fn left_out(shaders: &[Arc<Shader>])'
    Add-LarpSource 'crates/larp-gpu/src/shader_cache.rs' @'
/// Translation cache identity for the offline precompiler.
pub(crate) fn key_hex() -> String {
    build().iter().map(|b| format!("{b:02x}")).collect()
}
'@
    # Offline workers synchronously persist their blobs, serialized at the file writer.
    # Preserve the gameplay writer selected by the audit. Offline writes are
    # serialized separately for both historical and current source stacks.
    $blobs = 'crates/larp-gpu/src/pipeline/blobs.rs'
    $blobSource = Get-Content -LiteralPath $blobs -Raw
    $budgetedWriter = $blobSource.Contains('keep_with_sender(store, BudgetRef::Static(&WRITER_BUDGET), writer(), name, blob, replace);')
    if (-not $budgetedWriter -and -not $blobSource.Contains('if !send(Job::Entry {')) { throw 'Unexpected pipeline blob writer API.' }
    $old = 'fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {'
    $new = @'
fn keep(store: &Store, name: &str, blob: Arc<[u8]>, replace: bool) {
    if PRECOMPILE.load(Relaxed) {
        if let Some(dir) = &store.entries {
            let _guard = PRECOMPILE_WRITER.lock().unwrap_or_else(|e| e.into_inner());
            write(dir, name, &blob, replace);
            return;
        }
    }
'@
    Edit-LarpSource $blobs $old $new
    $precompileHelpers = @'
static PRECOMPILE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
static PRECOMPILE_WRITER: Mutex<()> = Mutex::new(());

pub(super) fn precompile_mode(on: bool) { PRECOMPILE.store(on, Relaxed); }

pub(super) fn precompile_folder() -> Option<PathBuf> { store()?.entries.clone() }

pub(super) fn precompile_failures() -> u64 {
    COUNTS.write_failed.load(Relaxed) + COUNTS.blob_failed.load(Relaxed)COUNT_DROPPED
}

pub(super) fn precompile_flush(limit: Duration) -> bool {
    let began = Instant::now();
    while COUNTS.queue.load(Relaxed) > 0 && began.elapsed() < limit {
        std::thread::sleep(Duration::from_millis(20));
    }
    COUNTS.queue.load(Relaxed) == 0
}
'@
    $droppedFailures = if ($budgetedWriter) { ' + COUNTS.dropped.load(Relaxed)' } else { '' }
    Add-LarpSource $blobs $precompileHelpers.Replace('COUNT_DROPPED', $droppedFailures)
    $moduleRoot = Join-Path $RepoRoot 'patches/standalone/RicerBoy/DropItLikeItsHot/compat-f0fcc23866c091b89c2273b7b5a88497009fa0bf'
    $modules = @{
        'apps/larp/src/precompile.rs' = 'compat-f0fcc23866c091b89c2273b7b5a88497009fa0bf-app.rs'
        'crates/larp-gpu/src/pipeline/precompile.rs' = 'compat-f0fcc23866c091b89c2273b7b5a88497009fa0bf-gpu.rs'
    }
    foreach ($path in $modules.Keys) {
        if (Test-Path -LiteralPath $path) { throw "Unexpected existing module: $path" }
        Copy-Item -LiteralPath (Join-Path $moduleRoot $modules[$path]) -Destination $path
        Invoke-Checked git @('add', '--', $path) | Out-Host
    }
}
