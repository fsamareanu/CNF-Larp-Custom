//! Per-process startup settings. The graphics menu can update these atomics.
use std::sync::atomic::{AtomicU32, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};

const HIT: u32 = 1;
const SPECULAR_MOTION: u32 = 2;
const FILTER: u32 = 4;
const ENV_BRDF: u32 = 8;
const DEFAULT: u32 = HIT | SPECULAR_MOTION | FILTER | ENV_BRDF;

#[derive(Clone, Copy)]
pub(crate) struct Guides(u32);
impl Guides {
    pub(crate) fn hit(self) -> bool {
        self.0 & HIT != 0
    }
    pub(crate) fn specular_motion(self) -> bool {
        self.hit() && self.0 & SPECULAR_MOTION != 0
    }
    pub(crate) fn filter(self) -> bool {
        self.0 & FILTER != 0
    }
    pub(crate) fn environment_brdf(self) -> bool {
        self.0 & ENV_BRDF != 0
    }
}

fn flags() -> &'static AtomicU32 {
    static FLAGS: OnceLock<AtomicU32> = OnceLock::new();
    FLAGS.get_or_init(|| {
        let value = [
            ("LARP_DLSS_RR_HIT_DIST", HIT),
            ("LARP_DLSS_RR_SPEC_MV", SPECULAR_MOTION),
            ("LARP_DLSS_RR_GUIDE_FILTER", FILTER),
            ("LARP_DLSS_RR_ENV_BRDF", ENV_BRDF),
        ]
        .into_iter()
        .fold(DEFAULT, |value, (name, bit)| {
            match std::env::var(name)
                .ok()
                .as_deref()
                .map(str::trim)
                .map(str::to_ascii_lowercase)
                .as_deref()
            {
                Some("0" | "false" | "off" | "no") => value & !bit,
                _ => value,
            }
        });
        AtomicU32::new(value)
    })
}

pub(crate) fn snapshot() -> Guides {
    Guides(flags().load(Relaxed))
}
pub(crate) fn hit_distance_wanted() -> bool {
    super::capture::watching() && frame_settings().guides.hit()
}

/// Change one guide setting without disturbing the rest of the per-dispatch snapshot.
pub fn set_guide(index: u32, enabled: bool) {
    let bit = match index {
        0 => HIT,
        1 => SPECULAR_MOTION,
        2 => FILTER,
        3 => ENV_BRDF,
        _ => return,
    };
    if enabled {
        flags().fetch_or(bit, Relaxed);
    } else {
        flags().fetch_and(!bit, Relaxed);
    }
}

static SR_PRESET: AtomicU32 = AtomicU32::new(u32::MAX);
static RR_PRESET: AtomicU32 = AtomicU32::new(u32::MAX);
pub fn set_preset(rr: bool, preset: u32) {
    let target = if rr { &RR_PRESET } else { &SR_PRESET };
    target.store(preset, Relaxed);
}

pub(crate) fn preset(rr: bool, startup: u32) -> u32 {
    let target = if rr { &RR_PRESET } else { &SR_PRESET };
    match target.load(Relaxed) {
        u32::MAX => startup,
        preset => preset,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn specular_motion_requires_hit_distance() {
        assert!(!Guides(SPECULAR_MOTION).specular_motion());
        assert!(Guides(HIT | SPECULAR_MOTION).specular_motion());
        assert!(!Guides(HIT).specular_motion());
    }
}

static REFLECTION_HISTORY: AtomicU32 = AtomicU32::new(100);
static SHADOW_DENOISER: AtomicU32 = AtomicU32::new(1);
static REFLECTION_POST_BLUR: AtomicU32 = AtomicU32::new(2);

pub fn set_denoiser(index: u32, value: Option<f64>) {
    match index {
        0 => REFLECTION_HISTORY.store(
            (value.unwrap_or(1.0).clamp(0.0, 1.0) * 100.0).round() as u32,
            Relaxed,
        ),
        1 => SHADOW_DENOISER.store(u32::from(value.is_none_or(|v| v >= 0.5)), Relaxed),
        2 => REFLECTION_POST_BLUR.store(value.map_or(2, |v| u32::from(v >= 0.5)), Relaxed),
        _ => {}
    }
}
pub(super) fn denoisers() -> (u32, bool, bool) {
    let history = REFLECTION_HISTORY.load(Relaxed);
    let shadow = SHADOW_DENOISER.load(Relaxed) != 0;
    let post_blur = match REFLECTION_POST_BLUR.load(Relaxed) {
        0 => false,
        1 => true,
        _ => history == 100,
    };
    (history, shadow, post_blur)
}

#[derive(Clone, Copy)]
pub(super) struct FrameSettings {
    pub guides: Guides,
    pub history: u32,
    pub shadow: bool,
    pub post_blur: bool,
}

pub(super) fn frame_settings() -> FrameSettings {
    static FRAME: Mutex<Option<(u64, FrameSettings)>> = Mutex::new(None);
    let frame = crate::frame::current();
    let mut slot = FRAME.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((key, settings)) = *slot {
        if frame == key {
            return settings;
        }
    }
    let (history, shadow, post_blur) = denoisers();
    let settings = FrameSettings {
        guides: snapshot(),
        history,
        shadow,
        post_blur,
    };
    *slot = Some((frame, settings));
    settings
}

pub(crate) fn matrices(matrices: [[[f32; 4]; 4]; 2]) -> [[[f32; 4]; 4]; 2] {
    static TRANSPOSE: OnceLock<bool> = OnceLock::new();
    if !*TRANSPOSE.get_or_init(|| larp_core::switch::on("LARP_DLSS_RR_TRANSPOSE")) {
        return matrices;
    }
    matrices.map(|m| std::array::from_fn(|i| std::array::from_fn(|j| m[j][i])))
}
