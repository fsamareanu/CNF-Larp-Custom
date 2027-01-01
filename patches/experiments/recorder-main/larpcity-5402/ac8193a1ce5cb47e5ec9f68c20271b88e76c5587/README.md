# Cross-list descriptor sharing experiment

Source https://git.larpcity.xyz/larpcity/larp/pulls/5402
Archive b5120d81a8cf3b778d8f448a101740b0fea0679c..ac8193a1ce5cb47e5ec9f68c20271b88e76c5587. Reviewed the head commit. Review API unavailable.
Apply compat-main/integration.patch alone via git apply --index on RecorderMain tree c5d291f8c3d271cd9a138fefc3e56ba25d4b5230.
Verified result b01258caf224b2e19d3f993e4356ed7bebc4e6f8. Preserve packed slot identity, shader writes and duplicate slot exclusions. LARP_SHARED_TABLES defaults off. No live changes.
71 focused checks passed, one ignored probe. Locked release built. Workspace suite skipped for screening.
A new manifest was seeded and excluded. Both arms loaded the same manifest, 4K DLSS Performance 60 cap FG off. Presentation recording, 3 to 140 seconds excluding 120.85 to 121.05. One pair only.

| Sharing | Entry ms | All >35/40/50 | Gameplay >35/40/50 | FPS | 1%/0.1%/0.01% | P95/99 ms | Worst ms | Band % |
|---|---|---|---|---|---|---|---|---|
| Off |494.3|7/3/1|6/2/0|58.25|35.93/26.31/21.68|20.53/24.21|46.124|49.87|
| On |495.7|6/4/1|4/2/0|57.99|33.34/27.07/21.92|20.67/27.04|45.626|47.82|

Keep experimental. Worst gameplay frame improved 0.498 ms, while P99 worsened 2.83 ms. One indirect execution drop warning with sharing enabled, also seen in unrelated runs. No logged errors. No reverse pair given the weaker 1% low and less than 2% primary improvement. Restored the baseline.
