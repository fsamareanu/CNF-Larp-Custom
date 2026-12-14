# Selected performance patches

Run `./Build.ps1 -Series Baseline -SourceOnly -Output build/baseline` from a clean output path. The [DILIH and recorder stage](Dilih.md) must match before applying any performance patch. [Apply-Recorder.ps1](../scripts/Apply-Recorder.ps1) verifies each tree.

1. Fresh object uploads with matching startup context, then the first upload sweep.
2. Persistent live tables from [#768](https://github.com/larpcity/larp/pull/768) and shared buffer retention from [#6124](https://github.com/larpcity/larp/pull/6124).
3. Mip allocation outside the lock from [#6276](https://github.com/larpcity/larp/pull/6276), then the bounded mip reserve.
4. Colour ramp snapshots and compute priming.
5. The [#1780](https://github.com/larpcity/larp/pull/1780) preparation subset only. Descriptor epoch changes remain excluded.

Expected tree `f51a79d9539a2f003d18ab2eedf9e9397ed6aaa3`. Compare with `git -C build/baseline/source write-tree`. The [README](../README.md#optional-flight-recorder) covers individual controls and historical measurements. A matching tree proves source replay, not frame pacing.
## Promoting an experiment

Move the original and its matching `compat-*` directory together under [patches/prod](../patches/prod). For a PR use `<source>-<PR>/<full-PR-head-SHA>/`. For a change without a PR use `<full-commit-SHA>/` from the source commit or the local commit that first added the patch. Keep each original byte-identical. The source label identifies the repository at capture time. For [#6276](https://github.com/larpcity/larp/pull/6276) the PR head was `f486899a736a308f4f26eaf7739c4facb4f6bb2b` and the exported patch names `d5b5b22575222cdbe7d023258f50bb2151a3e250`.

Register the patch stem, source, revision, optional PR, relative adapter and SHA-256 values in [production.json](../configuration/production.json). Update the ordered calls and expected trees in [Apply-Recorder.ps1](../scripts/Apply-Recorder.ps1). The adapter is a complete replacement for the original at replay time. The historical upload path uses the original fresh-object patch. Run the baseline command above and check the legacy replay before pushing. Promotion changes storage only, so every existing tree must still match.

## Reserve provenance

[50c0eea](../patches/prod/50c0eea65a895bf3dac35966a0c772f56150c24e/mip-reserve-slots.patch) introduced the worker and slots as diagnostic experiment 15, following [Legend’s ownership approach](https://github.com/fixafail/Legend/commit/ef1bfef59dc86a151f11b2dd05fe45f346fc1965). The later fce7c59 patch changes the default only. The [slots adaptation](../patches/prod/50c0eea65a895bf3dac35966a0c772f56150c24e/compat-standalone/slots.patch) keeps the worker, lifetime tests and ready events together. It applies to 3b7c9d2b on the historical DILIH tree, reproducing the [archived combined patch](../patches/legacy/recorder-combined/integration.patch) exactly. Neither standalone main series applies this adaptation. Keep the same allocator on both sides of a recorder overhead comparison.
