# Series X warm-cache performance checkpoint

Source base `3d2720a7869d41f7afb271cdaf3671050430016d`. Every comparison below used the same Series X story route, RTX 4090, Core i9-13900K and NVIDIA driver 621.47. Profile was windowed SDR, 3840 × 2160 output, DLSS Performance at 1920 × 1088, a 60 FPS cap, and frame generation and DLSS 5 Neural Rendering off. Each scored run loaded its warm pipeline manifest in an isolated fixture.

## Changes measured

- The [experimental upload pool](../../../patches/standalone/CNF-Larp-Custom/experiments/direct-upload-pool/direct-upload-pool.patch) reuses 16 MiB native GPU upload slabs for eligible direct buffer uploads on supported hardware. It retains the resource and slab lease through the existing retirement path and falls back to a committed allocation when placement is ineligible or fails. The patch is archived outside the active stack. From the source base, run `git apply --check <patch>` before replaying it.
- The combined trial used the existing `LARP_REFLEX_SLEEP=0` override in the fixture. Reflex markers stayed enabled. Changing this pre-frame sleep may affect latency. Sleep-off alone reduced the count of slow frames but produced a worse isolated hitch. The combined numbers reflect both changes.
- The matching clean upstream control used base `cc87ef841f62ecbb421258c662a156ce0e08e13e` and the shared benchmark input and timing instrumentation. It reproduced the streaming clusters and measured 59.47 typical FPS, 14.93 FPS at 1% low, 4.92 FPS at 0.1% low, and 58 frames at or above 40 ms over the short comparison.

## Matched performance

| Measured window | Typical FPS | 1% low | 0.1% low | Frames ≥40 ms | Worst frame | Frames in 54–60 FPS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Fork warm baseline, +3 to +140 s | 59.57 | 25.43 | 14.39 | 23 | 102.39 ms | 34.07% |
| Pooled upload and sleep-off warm repeat, +3 to +140 s | 59.70 | 33.81 | 19.03 | 6 | 73.83 ms | 44.19% |
| Pooled upload and sleep-off, +5 to +300 s | 58.74 | 38.19 | 26.10 | 5 | 51.37 ms | 45.37% |

The two-minute chart shows the first 120 seconds of each short scoring window. The table covers the entire short window, so its worst frame may fall outside the chart. The five-minute chart covers the full scoring window. The shaded strip marks the required FPS band. All values use base frames.

![Two-minute baseline and candidate comparison](series-x-warm-two-minute.svg)

![Five-minute candidate with the original image settings and cap](series-x-warm-five-minute.svg)

The five-minute run missed both aggregate low targets and the 90% frame-band requirement. The later boat segment was predominantly GPU-bound. A separate opt-in trace pointed to repeated mip uploads on the submission worker for the remaining preparation spike near +13 seconds. The frozen-profile diagnostic repeat is underway. [Related upstream streaming investigation](https://github.com/larpcity/larp/pull/4495)

Raw logs, frame samples and screenshots stay in the private fixture evidence. The optimization has yet to pass the workspace, supplemental and five-minute acceptance checks.
