//! NGX Feature 13 parameters, sharing the ordinary DLSS loader and lifecycle.
use super::{DLSS_RR, Feature, Map, missing, rr_preset};
use crate::dlssrr::{CameraFrame, Unpacked};

pub(super) fn capability(map: &Map) -> (Option<String>, u32) {
    // `nvsdk_ngx_defs_dlssd.h`: ray reconstruction (`nvngx_dlssd.dll`).
    let rr_available = map.get_i32(c"SuperSamplingDenoising.Available");
    let rr_old_driver = map.get_i32(c"SuperSamplingDenoising.NeedsUpdatedDriver");
    let rr_init_result = map.get_i32(c"SuperSamplingDenoising.FeatureInitResult");
    let rr_why = if rr_old_driver.is_some_and(|v| v != 0) {
        Some("DLSS Ray Reconstruction needs a newer driver".to_owned())
    } else if rr_available != Some(1) {
        Some(format!(
            "DLSS Ray Reconstruction is not available (SuperSamplingDenoising.Available {rr_available:?}, \
             FeatureInitResult {rr_init_result:?}; nvngx_dlssd.dll in the model folder?)"
        ))
    } else {
        None
    };
    if let Some(why) = &rr_why {
        missing(DLSS_RR, why);
    }
    let rr_preset = match std::env::var("LARP_DLSS_RR_PRESET") {
        Ok(name) => rr_preset(&name).unwrap_or_else(|| {
            tracing::warn!(
                "LARP_DLSS_RR_PRESET={name}: not one of default, d, e, f; preset F is used"
            );
            6
        }),
        Err(_) => 6,
    };
    (rr_why, rr_preset)
}

pub(super) fn create_parameters(map: &Map, preset: u32) {
    // `NGX_D3D12_CREATE_DLSSD_EXT` (`nvsdk_ngx_helpers_dlssd_d3d.h`):
    // denoising on, roughness in the normals' alpha, the title's depth
    // as the card wrote it.
    map.set_i32(c"DLSS.Denoise.Mode", 1);
    map.set_u32(c"DLSS.Roughness.Mode", 1);
    map.set_u32(c"DLSS.Use.HW.Depth", 1);
    for hint in [
        c"RayReconstruction.Hint.Render.Preset.DLAA",
        c"RayReconstruction.Hint.Render.Preset.Quality",
        c"RayReconstruction.Hint.Render.Preset.Balanced",
        c"RayReconstruction.Hint.Render.Preset.Performance",
        c"RayReconstruction.Hint.Render.Preset.UltraPerformance",
        c"RayReconstruction.Hint.Render.Preset.UltraQuality",
    ] {
        map.set_u32(hint, preset);
    }
}

pub(super) fn guide_parameters(
    map: &Map,
    feature: &Feature,
    outputs: &Unpacked,
    camera: &CameraFrame,
) {
    map.set_resource(c"DLSS.Input.DiffuseAlbedo", outputs.diffuse);
    map.set_resource(c"DLSS.Input.SpecularAlbedo", outputs.specular);
    // Normals with roughness in their alpha (made packed).
    map.set_resource(c"GBuffer.Normals", outputs.normal_roughness);
    let mut kept = feature.camera.lock().unwrap_or_else(|e| e.into_inner());
    map.set_resource(
        c"DLSSD.SpecularHitDistance",
        outputs.hit_distance.unwrap_or(std::ptr::null_mut()),
    );
    map.set_resource(
        c"GBuffer.SpecularMvec",
        outputs.spec_mvec.unwrap_or(std::ptr::null_mut()),
    );
    *kept = crate::dlssrr::config::matrices([camera.world_to_view, camera.view_to_clip]);
    // The feature's own copy: it lives as long as the map.
    let [to_view, to_clip] = &*kept;
    map.set_pointer(c"WorldToViewMatrix", to_view.as_ptr().cast());
    map.set_pointer(c"ViewToClipMatrix", to_clip.as_ptr().cast());
}
