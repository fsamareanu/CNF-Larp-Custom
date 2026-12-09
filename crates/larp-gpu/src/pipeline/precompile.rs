//! Offline pipeline creation, adapted from DropItLikeItsHot f0fcc238.
//! Uses the current streaming catalog and bounded writer, not the fork's old APIs.
use std::sync::{Arc, Mutex};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::time::{Duration, Instant};
use super::{Shader, blobs, created, host::HostPipeline};

pub struct Done {
    pub compiled: usize,
    pub cached: usize,
    pub failed: usize,
    pub excluded: usize,
    pub seconds: f64,
    pub up_to_date: bool,
}

pub fn translate(containers: &[Vec<u8>], jobs: usize) -> usize {
    let next = AtomicUsize::new(0);
    let ok = AtomicUsize::new(0);
    std::thread::scope(|scope| {
        for _ in 0..jobs.min(containers.len()).max(1) {
            scope.spawn(|| {
                while let Some(c) = containers.get(next.fetch_add(1, Relaxed)) {
                    if crate::shader_cache::host_shader(c).is_ok() { ok.fetch_add(1, Relaxed); }
                }
            });
        }
    });
    ok.into_inner()
}

fn catalog_stamp(dir: &std::path::Path) -> String {
    ["created-pipelines.bin", "created-shaders.bin", "drawn-pipelines.txt", "quad-pipelines.txt"]
        .iter().map(|file| {
            match std::fs::metadata(dir.join(file)) {
                Ok(m) => format!("{file}:{}:{:?}\n", m.len(), m.modified()),
                Err(_) => format!("{file}:absent\n"),
            }
        }).collect()
}

pub fn pipelines(used_only: bool, if_needed: bool, jobs: usize, inputs: &str, first: impl FnOnce() -> Result<usize, String>) -> Result<Done, String> {
    let began = Instant::now();
    crate::host::host().ok_or("precompile: no host device")?;
    crate::descriptor::host::probe_view_limit();
    let key = crate::shader_cache::key_hex();
    let folder = blobs::precompile_folder().ok_or("precompile: persistent pipeline blobs disabled or unavailable")?;
    let dir = blobs::dir().ok_or("precompile: no pipeline cache")?;
    let stamp_path = dir.join("precompiled-custom.txt");
    let before = catalog_stamp(dir);
    let stamp = format!("custom-v1\ntranslation {key}\nblobs {}\nused_only {used_only}\ninputs {inputs}\n{before}", folder.display());
    eprintln!("precompile: translation key {key}\nprecompile: blobs into {}", folder.display());
    if if_needed && folder.is_dir() && std::fs::read_to_string(&stamp_path).is_ok_and(|s| s == stamp) {
        return Ok(Done { compiled: 0, cached: 0, failed: 0, excluded: 0, seconds: 0.0, up_to_date: true });
    }
    // Invalidate a previous completion marker before doing any work.
    if stamp_path.exists() { std::fs::remove_file(&stamp_path).map_err(|e| e.to_string())?; }
    let shader_failed = first()?;
    let used = created::drawn();
    let quads = created::quads();
    let mut todo = Vec::new();
    let list_bytes = created::list_bytes_in(dir).map_err(|e| format!("precompile: read pipeline recipes: {e}"))?;
    let mut states = created::GraphicsStates::default();
    let whole = created::visit_listed(&list_bytes, |listed| {
        let compute = listed.shaders().iter().all(|(stage, _)| *stage == "compute");
        let key = listed.key_cached(&mut states);
        let drawn = used.contains(&key);
        let quad = !compute && quads.contains(&key);
        if !used_only || compute || drawn || quad {
            let rank = match (drawn || quad, compute) { (true,true)=>0, (true,false)=>1, (false,true)=>2, (false,false)=>3 };
            let (graphics, _) = listed.graphics_cached(&mut states);
            todo.push((rank, quad, listed, graphics));
        }
    });
    drop(states);
    if whole != list_bytes.len() as u64 {
        return Err("precompile: incomplete or unrecognized pipeline catalog".into());
    }
    todo.sort_by_key(|entry| entry.0);
    if todo.is_empty() { eprintln!("precompile: no selected pipeline recipes; play must create the catalog first"); }
    let bytes = created::container_bytes_in(dir).map_err(|e| format!("precompile: read shader containers: {e}"))?;
    let (stored, whole) = created::ListedShaders::new(&bytes);
    if whole != bytes.len() as u64 {
        return Err("precompile: incomplete or unrecognized shader catalog".into());
    }
    let stored = Mutex::new(stored);
    let next = AtomicUsize::new(0);
    let completed = AtomicUsize::new(0);
    let failed = AtomicUsize::new(shader_failed);
    let excluded = AtomicUsize::new(0);
    // Backpressure applies only to this offline process; gameplay's queue remains nonblocking.
    blobs::precompile_mode(true);
    let failures_before = blobs::precompile_failures();
    let made_before = blobs::MADE.load(Relaxed);
    let cached_before = blobs::LOADED.load(Relaxed) + blobs::PASSED_OVER.load(Relaxed);
    std::thread::scope(|scope| {
        for _ in 0..jobs.max(1) {
            scope.spawn(|| {
                while let Some((_, quad, listed, graphics)) = todo.get(next.fetch_add(1, Relaxed)) {
                    let shaders: Option<Vec<Arc<Shader>>> = {
                        let mut index = stored.lock().unwrap_or_else(|e| e.into_inner());
                        listed.shaders().iter().map(|&(stage, hash)| index.resolve(stage, hash)).collect()
                    };
                    if let Some(shaders) = shaders {
                        if super::make::left_out(&shaders).is_some() {
                            excluded.fetch_add(1, Relaxed);
                        } else {
                            for variant in [false, true].into_iter().filter(|v| !*v || (*quad && graphics.is_some())) {
                                // Cache-only: never retain live PSOs or enqueue lookahead work.
                                let (made, passed) = blobs::unless_on_disk(true, || HostPipeline::new(&shaders, graphics.as_deref(), variant));
                                if !passed && made.is_none() { failed.fetch_add(1, Relaxed); }
                                drop(made);
                            }
                        }
                    } else { failed.fetch_add(1, Relaxed); }
                    let n = completed.fetch_add(1, Relaxed) + 1;
                    if n % 256 == 0 || n == todo.len() {
                        let secs = began.elapsed().as_secs_f64().max(0.001);
                        let rate = n as f64 / secs;
                        eprintln!("precompile pipelines: {n}/{} ({rate:.1}/s), ETA {:.0}s", todo.len(), (todo.len()-n) as f64 / rate);
                    }
                }
            });
        }
    });
    let drained = blobs::precompile_flush(Duration::from_secs(120));
    super::pack::flush();
    blobs::precompile_mode(false);
    let writer_failed = blobs::precompile_failures().saturating_sub(failures_before) as usize;
    let failed = failed.into_inner() + writer_failed + usize::from(!drained);
    let compiled = blobs::MADE.load(Relaxed).saturating_sub(made_before) as usize;
    let cached = (blobs::LOADED.load(Relaxed) + blobs::PASSED_OVER.load(Relaxed)).saturating_sub(cached_before) as usize;
    let excluded = excluded.into_inner();
    if failed == 0 && excluded == 0 && catalog_stamp(dir) == before && !todo.is_empty() {
        std::fs::write(stamp_path, stamp).map_err(|e| e.to_string())?;
    }
    Ok(Done { compiled, cached, failed, excluded, seconds: began.elapsed().as_secs_f64(), up_to_date: false })
}
