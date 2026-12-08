cbuffer Params : register(b0) {
    uint Width;
    uint Height;
    // bit 0: HasHit, bit 1: HasSpecMv, bit 2: HasCamera, bit 3: DepthInverted,
    // bit 4: HasDepth, bit 5: GuideFilter, bit 6: UseEnvBrdf
    uint Flags;
    float _pad0;
    float2 MvScale;
    float2 InvMvScale;
    float NearP;
    float FarP;
    float InvSx;     // 1.0 / to_clip[0][0]
    float InvSy;     // 1.0 / to_clip[1][1]
    float3 CamRight; // world-space camera +X axis (row 0 of to_world)
    float _pad1;
    float3 CamUp;    // world-space camera +Y axis (row 1 of to_world)
    float _pad2;
    float3 CamBack;  // world-space camera +Z axis (row 2 of to_world, pointing behind eye)
    float _pad3;
    float4 PrevM0;   // rows 0..3 of current-camera-relative -> previous unjittered clip
    float4 PrevM1;
    float4 PrevM2;
    float4 PrevM3;
};

Texture2D<float4> gRT0           : register(t0);
Texture2D<float4> gRT1           : register(t1);
Texture2D<float4> gRT2           : register(t2);
Texture2D<float4> gHitSnap       : register(t3);
Texture2D<float>  gDepth         : register(t4);
Texture2D<float2> gMotionVectors : register(t5);

RWTexture2D<float4> gDiffuseAlbedo       : register(u0);
RWTexture2D<float4> gSpecularAlbedo      : register(u1);
RWTexture2D<float4> gNormalRoughness     : register(u2);
RWTexture2D<float>  gSpecularHitDistance : register(u3);
RWTexture2D<float2> gSpecularMvec        : register(u4);

float srgb_to_linear(float c) {
    return (c <= 0.04045f) ? (c / 12.92f) : pow(max((c + 0.055f) / 1.055f, 0.0f), 2.4f);
}

// 24-bit 12:12 Signed Octahedral World-Space Normal (RT1.yzw).
float3 decode_oct24(float4 rt1) {
    uint b0 = (uint)(rt1.y * 255.0f + 0.5f);
    uint b1 = (uint)(rt1.z * 255.0f + 0.5f);
    uint b2 = (uint)(rt1.w * 255.0f + 0.5f);
    uint packed24 = b0 | (b1 << 8u) | (b2 << 16u);
    float qx = (float)(packed24 & 0xfffu) * (2.0f / 4095.0f) - 1.0f;
    float qy = (float)((packed24 >> 12u) & 0xfffu) * (2.0f / 4095.0f) - 1.0f;
    float qz = (1.0f - abs(qx)) - abs(qy);
    float qt = saturate(-qz);
    qx += (qx >= 0.0f) ? -qt : qt;
    qy += (qy >= 0.0f) ? -qt : qt;
    float3 n = float3(qx, qy, qz);
    float len2 = dot(n, n);
    return (len2 > 1e-8f) ? (n * rsqrt(len2)) : float3(0.0f, 0.0f, 1.0f);
}

// Lazarov / Karis / NVIDIA DLSS-RR pre-integrated EnvBRDF specular albedo,
// with the title's own F90 specular micro-occlusion (saturate(16.5 * sum(f0)))
// so low-F0 matte/crevice surfaces do not receive bright grazing Fresnel spikes.
float3 env_brdf_approx(float3 f0, float roughness, float ndotv) {
    float4 c0 = float4(-1.0f, -0.0275f, -0.572f, 0.022f);
    float4 c1 = float4( 1.0f,  0.0425f,  1.04f, -0.04f);
    float4 r = roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28f * ndotv)) * r.x + r.y;
    float2 ab = float2(-1.04f, 1.04f) * a004 + r.zw;
    float micro_occ = saturate(16.5f * (f0.x + f0.y + f0.z));
    return saturate(f0 * ab.x + ab.y * micro_occ);
}

[numthreads(8, 8, 1)]
void main(uint3 dtid : SV_DispatchThreadID) {
    if (dtid.x >= Width || dtid.y >= Height) {
        return;
    }
    int3 p = int3(dtid.xy, 0);
    float4 rt0 = gRT0.Load(p);
    float4 rt1 = gRT1.Load(p);
    float4 rt2 = gRT2.Load(p);

    // Diffuse albedo (sRGB -> linear). Title already bakes (1 - metallic) into RT0.
    float3 diffuse = (Flags & 128u) != 0u ? float3(
        srgb_to_linear(rt0.x),
        srgb_to_linear(rt0.y),
        srgb_to_linear(rt0.z)
    ) : rt0.rgb;

    // Specular F0 reflectance: inverse of o = sqrt(1 - sqrt(1 - F0)).
    float3 u = 1.0f - rt2.xyz * rt2.xyz;
    float3 f0 = saturate(1.0f - u * u);

    // Roughness = 1 - smoothness (RT1.x), and decoded oct24 world normal (RT1.yzw).
    float roughness = saturate(1.0f - rt1.x);
    float3 n = decode_oct24(rt1);

    float ndc_x = ((float(dtid.x) + 0.5f) / float(Width)) * 2.0f - 1.0f;
    float ndc_y = 1.0f - ((float(dtid.y) + 0.5f) / float(Height)) * 2.0f;
    float3 ray_unnorm = (ndc_x * InvSx) * CamRight + (ndc_y * InvSy) * CamUp - CamBack;
    float3 ray_dir = normalize(ray_unnorm);

    float d_hw = ((Flags & 16u) != 0u) ? gDepth.Load(p) : 0.0f;
    float rz = ((Flags & 8u) != 0u) ? d_hw : (1.0f - d_hw);
    bool valid_depth = ((Flags & 16u) != 0u) && ((Flags & 4u) != 0u) && (rz > 1e-6f) && isfinite(rz);
    float z_lin = valid_depth ? ((NearP * FarP) / (NearP + rz * (FarP - NearP))) : 0.0f;

    // Depth-aware 3x3 Toksvig normal & roughness stabilization for grazing-angle
    // surfaces (e.g. polished wood floors, wet asphalt edges) where 1080p normal/
    // roughness maps alias pixel-to-pixel under sub-pixel jitter and cause DLSS-RR
    // Preset F to preserve specular grain instead of denoising smoothly.
    // Smooth mirrors/car paint (n_len ~ 1) and depth/normal edges stay razor-sharp.
    float3 n_out = n;
    float r_out = roughness;
    if ((Flags & 32u) != 0u && valid_depth) {
        float z_eps = max(z_lin * 0.015f, 0.025f);
        float3 n_sum = n * 2.0f;
        float r_sum = roughness * 2.0f;
        float w_sum = 2.0f;
        int2 max_xy = int2(int(Width) - 1, int(Height) - 1);
        [unroll]
        for (int dy = -1; dy <= 1; ++dy) {
            [unroll]
            for (int dx = -1; dx <= 1; ++dx) {
                if (dx == 0 && dy == 0) {
                    continue;
                }
                int2 q = clamp(int2(dtid.xy) + int2(dx, dy), int2(0, 0), max_xy);
                float dq = gDepth.Load(int3(q, 0));
                float rzq = ((Flags & 8u) != 0u) ? dq : (1.0f - dq);
                if (rzq > 1e-6f && isfinite(rzq)) {
                    float zq = (NearP * FarP) / (NearP + rzq * (FarP - NearP));
                    float dz = abs(zq - z_lin);
                    if (dz < z_eps) {
                        float4 rt1q = gRT1.Load(int3(q, 0));
                        float3 nq = decode_oct24(rt1q);
                        float ndot = dot(n, nq);
                        if (ndot > 0.72f) {
                            float wz = 1.0f - (dz / z_eps);
                            float wn = saturate((ndot - 0.72f) / 0.28f);
                            float ws = (dx == 0 || dy == 0) ? 1.0f : 0.707f;
                            float w = wz * wn * ws;
                            n_sum += nq * w;
                            r_sum += saturate(1.0f - rt1q.x) * w;
                            w_sum += w;
                        }
                    }
                }
            }
        }
        float3 n_avg = n_sum / w_sum;
        float n_len = length(n_avg);
        float3 n_filt = (n_len > 1e-4f) ? (n_avg / n_len) : n;
        float r_filt = r_sum / w_sum;
        float toksvig = saturate((1.0f - n_len) / max(n_len, 0.25f));
        float r_toksvig = sqrt(saturate(r_filt * r_filt + toksvig * 0.65f));
        float ndotv_filt = saturate(dot(n_filt, -ray_dir));
        float grazing = saturate((0.75f - ndotv_filt) / 0.45f);
        float alias_w = saturate(toksvig * 12.0f);
        float filt_w = saturate(max(grazing * 0.85f, alias_w * 0.75f));
        n_out = normalize(lerp(n, n_filt, filt_w));
        r_out = lerp(roughness, r_toksvig, filt_w);
    }

    // View-dependent Fresnel EnvBRDF specular albedo for DLSS-RR using stabilized
    // normal/roughness and a soft grazing NdotV floor to prevent demodulation spikes.
    float3 spec = f0;
    if ((Flags & 64u) != 0u && (Flags & 4u) != 0u && max(f0.x, max(f0.y, f0.z)) > 1e-4f) {
        float ndotv = max(saturate(dot(n_out, -ray_dir)), 0.12f);
        spec = env_brdf_approx(f0, r_out, ndotv);
    }

    // Glossy & semi-glossy SpecularHitDistance with 5x5 center-weighted hole-fill
    // over the sparse half-res 0.25-spp RT reflection hitT buffer.
    float hit_d = 0.0f;
    if ((Flags & 1u) != 0u && r_out < 0.48f) {
        int2 half_max = int2(max(int(Width >> 1u) - 1, 0), max(int(Height >> 1u) - 1, 0));
        int2 hc = clamp(int2(dtid.xy >> 1u), int2(0, 0), half_max);
        float geom_sum = 0.0f;
        float geom_w = 0.0f;
        float sky_w = 0.0f;
        [unroll]
        for (int dy = -2; dy <= 2; ++dy) {
            [unroll]
            for (int dx = -2; dx <= 2; ++dx) {
                int2 q = clamp(hc + int2(dx, dy), int2(0, 0), half_max);
                float raw_hit = gHitSnap.Load(int3(q, 0)).x;
                if (isfinite(raw_hit)) {
                    float d = abs(raw_hit);
                    if (d > 0.001f) {
                        float w = 1.0f / (1.0f + 0.5f * float(dx * dx + dy * dy));
                        if (d >= 9000.0f) {
                            sky_w += w;
                        } else {
                            geom_sum += d * w;
                            geom_w += w;
                        }
                    }
                }
            }
        }
        if (geom_w > 0.0f && geom_w >= sky_w * 0.4f) {
            hit_d = clamp(geom_sum / geom_w, 0.0f, 10000.0f);
        } else if (sky_w > 0.0f) {
            hit_d = 10000.0f;
        }
    }

    // Analytic GBuffer.SpecularMvec: virtual-reflection-point reprojection using
    // camera-relative previous view-projection matrix, hardware depth, and hit_d.
    // Strongest on sharp glossy reflections (< 0.22), fading smoothly to surface MVs
    // by roughness 0.42 so semi-rough floors do not get noisy parallax MV jumps.
    float2 surf_mv_raw = gMotionVectors.Load(p);
    float2 spec_mv_raw = surf_mv_raw;
    if ((Flags & 2u) != 0u && valid_depth && hit_d > 0.001f && r_out < 0.42f) {
        float3 rel_pos = z_lin * ray_unnorm;
        float4 prev_surf_clip = rel_pos.x * PrevM0 + rel_pos.y * PrevM1 + rel_pos.z * PrevM2 + PrevM3;
        float4 prev_virt_clip;
        bool is_sky = (hit_d >= 9000.0f);
        if (is_sky) {
            prev_virt_clip = ray_dir.x * PrevM0 + ray_dir.y * PrevM1 + ray_dir.z * PrevM2;
        } else {
            float3 rel_virt = rel_pos + ray_dir * hit_d;
            prev_virt_clip = rel_virt.x * PrevM0 + rel_virt.y * PrevM1 + rel_virt.z * PrevM2 + PrevM3;
        }
        if (prev_surf_clip.w > 1e-4f && prev_virt_clip.w > 1e-4f) {
            float2 curr_px = float2(dtid.xy) + 0.5f;
            float2 prev_surf_ndc = prev_surf_clip.xy / prev_surf_clip.w;
            float2 prev_surf_px = float2(
                (prev_surf_ndc.x * 0.5f + 0.5f) * float(Width),
                (0.5f - prev_surf_ndc.y * 0.5f) * float(Height)
            );
            float2 prev_virt_ndc = prev_virt_clip.xy / prev_virt_clip.w;
            float2 prev_virt_px = float2(
                (prev_virt_ndc.x * 0.5f + 0.5f) * float(Width),
                (0.5f - prev_virt_ndc.y * 0.5f) * float(Height)
            );
            float2 surf_mv_px = surf_mv_raw * MvScale;
            float2 static_mv_px = prev_surf_px - curr_px;
            float2 virt_mv_px = prev_virt_px - curr_px;
            float2 obj_mv_px = surf_mv_px - static_mv_px;
            float dyn_w = is_sky ? 0.0f : saturate(z_lin / (z_lin + hit_d));
            float2 target_mv_px = virt_mv_px + obj_mv_px * dyn_w;
            float2 diff_px = target_mv_px - surf_mv_px;
            float max_delta = float(Width) * 0.5f;
            if (all(isfinite(target_mv_px)) && dot(diff_px, diff_px) <= max_delta * max_delta) {
                float spec_w = saturate((0.42f - r_out) / 0.20f);
                float2 out_mv_px = lerp(surf_mv_px, target_mv_px, spec_w);
                spec_mv_raw = out_mv_px * InvMvScale;
            }
        }
    }

    gDiffuseAlbedo[dtid.xy]       = float4(diffuse, 1.0f);
    gSpecularAlbedo[dtid.xy]      = float4(spec, 1.0f);
    gNormalRoughness[dtid.xy]     = float4(n_out, r_out);
    gSpecularHitDistance[dtid.xy] = hit_d;
    gSpecularMvec[dtid.xy]        = spec_mv_raw;
}
