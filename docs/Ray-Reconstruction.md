# Enhanced DLSS Ray Reconstruction

The `larp-rr` branch uses NVIDIA NGX Ray Reconstruction feature 13, based on [Rickestrickster’s implementation](https://github.com/rickestrickster/larp/commit/fd57ece24c0cdc07cedf6851964406d573a682c2). The original fork revision also contains CI, weather, PBR, pipeline and gameplay changes. The updater applies the reviewed RR modules and hooks, leaving those unrelated changes outside the integration. The prior RicerBoy port and resolver are available for historical replay.

Select **DLSS-RR** from the existing F10 Upscaler control. Regular DLSS still uses Super Resolution. The numeric values remain off 0, DLSS 1, FSR 2, DittoSR 3 and DLSS-RR 4. Default selects the upstream default. RR requires a compatible NVIDIA driver and GPU and an independently supplied `nvngx_dlssd.dll` in the DLSS model directory.

## F10 and startup overrides

Both F10 layouts show DLSS options for the selected DLSS mode, including when Default resolves to DLSS. DLSS-RR shows the RR controls and labels the shared SR preset **DLSS SR fallback preset**. That preset is used if RR falls back to SR and if you later select plain DLSS. Changing the upscaler hides inactive controls while retaining their values. With DLSS5 NR available but off, only its enable toggle appears. Enabling it restores its controls and saved values independently of the selected upscaler.

The selected setting help displays the experimental warnings for the three denoiser controls. An explicit launcher override seeds the matching F10 control at startup. Otherwise the saved setting wins, followed by the built-in default. A later F10 edit takes effect during that run and is saved, and launcher overrides can apply again on the next start. The upscaler changes use the existing frame-reset mechanism. The fork’s separate RR enable variable is omitted.

| Control | Startup variable | Default |
| --- | --- | --- |
| Upscaler | `LARP_UPSCALER` | Upstream default |
| DLSS Super Resolution model | `LARP_DLSS_PRESET` | M. Accepts A–O or 0–15, with 0 selecting the NGX default |
| RR model | `LARP_DLSS_RR_PRESET` | F. Accepts D, E, F, or NGX default |
| RR specular hit distance | `LARP_DLSS_RR_HIT_DIST` | On |
| RR analytic specular motion | `LARP_DLSS_RR_SPEC_MV` | On. Requires hit distance |
| RR depth-aware guide filter | `LARP_DLSS_RR_GUIDE_FILTER` | On |
| RR environment BRDF | `LARP_DLSS_RR_ENV_BRDF` | On |
| Reflection history | `LARP_DLSS_RR_RT_BLEND` | 100%. F10 steps 0%, 25%, 50%, 75%, 100%; launcher fractions 0–1 select the nearest step |
| Reflection post-blur | `LARP_DLSS_RR_POST_BLUR` | Automatic. Keeps stock blur at 100% history; explicit on/off overrides it |
| Original shadow denoiser | `LARP_DLSS_RR_SHADOW_DENOISER` | On |

`LARP_DLSS_RR_TRANSPOSE=1` is an environment-only matrix diagnostic. For basic RR leave the denoisers at default and turn off the four optional guide improvements. Compare the same route, output size and DLSS mode when testing. Unsupported capability or temporarily missing guides use SR for stock-denoised frames. An already altered frame does not enter SR. It reports a failed dispatch, disarms the overrides and resumes stock denoising before subsequent fallback. F10 status reports the active path and logs capability, feature creation, guide settings and fallback. NGX model DLL version is subject to driver reporting.

## 1.3.0 source candidate

The [1.3.0 release beta](https://github.com/rickestrickster/larp/releases/tag/v1.3.0-rr) is pinned to [`ed7eb434`](https://github.com/rickestrickster/larp/commit/ed7eb434aea522679940d969a34c752badd904e8) in the [source checkpoint](Larp-1.3.0-Review.md#source-checkpoint). The settings below describe the candidate. The earlier sections describe the prior validated port.

- Select **DLSS-RR** in F10. Both layouts retain the SR fallback preset and hide DLSS and DLSS5 NR controls when they do not apply. With no explicit upscaler selection, `LARP_DLSS_RR=1` is accepted as a legacy opt-in.
- RR defaults to Preset F. The beta accepts A–O or numeric 1–15. The shared fallback and plain SR preset defaults to M. The published Beta defaults to capturing specular hit distance and deriving specular motion when its guide inputs are available.
- RT reflections default to **stock**. The optional F10 blend caps are 0.75 and 0.50, and the environment override accepts 0 to 1. The reflection cap is compiled into the shader variant. Restart after changing the cap. The separate `LARP_DLSS_RR_POST_BLUR` switch belonged to the prior port.
- The shadow denoiser defaults to **stock**. Set `LARP_DLSS_RR_SHADOW_DENOISER=0` to test bypass. The accepted textual values include `stock` and `bypass`. Validate fallback behavior with the optional non-stock modes before using them.

## Migration and rollback

Back up `settings.ini` before a live test. The same `dlss-rr` value works in both snapshots. Use the canonical deployment entry point only after approving a validated snapshot. The existing backup retains the prior executable and shader tree. Roll back the deployment with `scripts/deploy/Deploy-ValidatedBuild.ps1 -Rollback`, or replay the historical attempt using its own archived updater and inputs. Do not move the immutable `v1.0` tag or overwrite its snapshot branches.

The only review baseline for this port is the frozen integration set rooted at upstream `7e484178ec24da37b356003503a1a73b6405e6aa`. The separate architecture comparison used upstream `9b3d8db98e5dfaf9c646808f9e05158765c2f9dc`. Future upstream edits require a compatible replay, and the updater fails if the integration conflicts.
