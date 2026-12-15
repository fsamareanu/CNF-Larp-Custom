//! Windows x64 recorder for a single process. No renderer or game dependencies.
//! Adapted from LarpCity v1.3.1, DropItLikeItsHot v1.4 and the private recorder.
//! A host supplies only its frame counter and the directory name for CPU profiles.

pub mod cpusample;
mod handoff;
pub mod packed;
pub mod lockspan;
mod runnable;
pub use handoff::*;

use std::sync::OnceLock;

struct Host {
    frame: fn() -> u64,
    user_dir: &'static str,
}

static HOST: OnceLock<Host> = OnceLock::new();

/// Register once at frame start. The first registration owns the process-wide
/// capture. Call before `begin`. The frame callback must never block or log.
pub fn prepare(frame: fn() -> u64, user_dir: &'static str) {
    static STARTED: OnceLock<()> = OnceLock::new();
    STARTED.get_or_init(|| {
        let _ = HOST.set(Host { frame, user_dir });
        handoff::prepare();
        cpusample::start();
    });
}

fn current_frame() -> u64 {
    HOST.get().map_or(0, |h| (h.frame)())
}

fn user_dir() -> &'static str {
    HOST.get().expect("sampler started before registration").user_dir
}