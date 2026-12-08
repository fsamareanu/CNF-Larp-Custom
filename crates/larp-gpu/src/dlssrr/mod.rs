//! Enhanced Ray Reconstruction guides adapted from Rickestrickster fd57ece24.
mod camera;
pub(crate) mod capture;
pub mod config;
pub(crate) mod denoise;
mod guides;

pub(crate) use camera::CameraFrame;
pub(crate) use guides::{Unpacked, clear_view_history, snapshot_hit_distance, unpack};

pub(crate) fn log_guides(preset: u32) {
    let settings = config::frame_settings();
    let hash = settings.guides.hit() as u32
        | ((settings.guides.specular_motion() as u32) << 1)
        | ((settings.guides.filter() as u32) << 2)
        | ((settings.guides.environment_brdf() as u32) << 3)
        | (preset << 4)
        | (settings.history << 8)
        | ((settings.shadow as u32) << 16)
        | ((settings.post_blur as u32) << 17);
    use std::sync::atomic::{AtomicU32, Ordering::Relaxed};
    static LAST: AtomicU32 = AtomicU32::new(u32::MAX);
    if LAST.swap(hash, Relaxed) != hash {
        tracing::info!(
            preset,
            hit_distance = settings.guides.hit(),
            specular_motion = settings.guides.specular_motion(),
            toksvig = settings.guides.filter(),
            environment_brdf = settings.guides.environment_brdf(),
            history = settings.history,
            shadows = settings.shadow,
            post_blur = settings.post_blur,
            "DLSS-RR: evaluated with the current guide and denoiser settings"
        );
    }
}
