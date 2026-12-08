//! Offline shader and pipeline compilation, adapted from DropItLikeItsHot f0fcc238.
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use anyhow::{Context, Result};
use larp_hle::modules::d3d12x::{precompile, shader_replace};
use crate::shader::{MAX_FILE, sources};

pub fn run(paths: Vec<PathBuf>, used_only: bool, if_needed: bool, jobs: Option<usize>) -> Result<()> {
    let cfg = larp_core::Config::load()?;
    // Resolve the same per-title cache override as run.rs, not the fork's old single cache argument.
    let title_dir = paths.iter().find_map(|p| {
        p.ancestors().find(|a| a.join("MicrosoftGame.config").is_file()).map(Path::to_path_buf)
    }).or_else(|| cfg.game_dir.clone()).unwrap_or_else(|| PathBuf::from("."));
    let manifest = std::fs::read_to_string(title_dir.join("MicrosoftGame.config")).unwrap_or_default();
    let title = larp_hle::runtime::Title::from_manifest(&manifest);
    let settings = cfg.data_dir.join(format!("{:08X}", title.id)).join("settings.ini");
    let pipeline_dir = crate::run::pipelines_dir(&cfg, &settings)?;
    larp_hle::modules::d3d12x::use_shader_cache(cfg.cache_subdir("shaders")?, pipeline_dir.clone());
    shader_replace::open().map_err(anyhow::Error::msg)?;
    let jobs = jobs.unwrap_or_else(|| std::thread::available_parallelism().map_or(4, |n| n.get())).clamp(1, 64);
    let mut files = Vec::new();
    for path in paths {
        for entry in walkdir::WalkDir::new(&path) {
            let entry = entry.with_context(|| format!("scanning {}", path.display()))?;
            if entry.file_type().is_file() {
                let meta = entry.metadata()?;
                if meta.len() <= MAX_FILE { files.push(entry.into_path()); }
            }
        }
    }
    files.sort();
    files.dedup();
    let mut stamp = blake3::Hasher::new();
    for file in &files {
        let meta = std::fs::metadata(file)?;
        stamp.update(file.as_os_str().as_encoded_bytes());
        stamp.update(&meta.len().to_le_bytes());
        stamp.update(format!("{:?}", meta.modified()?).as_bytes());
    }
    let mut switches: Vec<_> = std::env::vars_os().filter(|(key, _)| key.to_string_lossy().starts_with("LARP_")).collect();
    switches.sort();
    for (key, value) in switches {
        stamp.update(key.as_encoded_bytes());
        stamp.update(b"=");
        stamp.update(value.as_encoded_bytes());
        stamp.update(&[0]);
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Ok(meta) = std::fs::metadata(exe) {
            stamp.update(&meta.len().to_le_bytes());
            stamp.update(format!("{:?}", meta.modified()).as_bytes());
        }
    }
    let inputs = stamp.finalize().to_hex().to_string();
    let done = precompile::pipelines(used_only, if_needed, jobs, &inputs, || {
        let mut seen = HashSet::new();
        let mut total = 0usize;
        let mut failed = 0usize;
        for path in files {
            let data = std::fs::read(&path).map_err(|e| format!("{}: {e}", path.display()))?;
            let mut batch = Vec::with_capacity(128);
            for source in sources(&data) {
                if let Some(bytes) = source.bytes() {
                    if seen.insert(*blake3::hash(&bytes).as_bytes()) {
                        batch.push(bytes.into_owned());
                        if batch.len() == 128 {
                            failed += batch.len() - precompile::translate(&batch, jobs);
                            total += batch.len();
                            batch.clear();
                        }
                    }
                }
            }
            failed += batch.len() - precompile::translate(&batch, jobs);
            total += batch.len();
            eprintln!("precompile shaders: {} unique, {} failed so far ({})", total, failed, path.display());
        }
        Ok(failed)
    }).map_err(anyhow::Error::msg)?;
    if done.up_to_date {
        println!("precompile: up to date");
    } else {
        println!("precompile: {} compiled, {} cached, {} failed, {} excluded; {:.1}s", done.compiled, done.cached, done.failed, done.excluded, done.seconds);
        if done.failed > 0 { eprintln!("precompile: incomplete; no completion stamp written. Run again to retry."); }
    }
    Ok(())
}
