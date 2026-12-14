# Selected performance patches

Run `./Build.ps1 -Series Baseline -SourceOnly -Output build/baseline` from a clean output path. The [DILIH and recorder stage](Dilih.md) must match before applying any performance patch. [Apply-Recorder.ps1](../scripts/Apply-Recorder.ps1) verifies each tree.

1. Fresh object uploads with matching startup context, then the first upload sweep.
2. Persistent live tables from [#768](https://github.com/larpcity/larp/pull/768) and shared buffer retention from [#6124](https://github.com/larpcity/larp/pull/6124).
3. Mip allocation outside the lock from [#6276](https://github.com/larpcity/larp/pull/6276), then the bounded mip reserve.
4. Colour ramp snapshots and compute priming.
5. The [#1780](https://github.com/larpcity/larp/pull/1780) preparation subset only. Descriptor epoch changes remain excluded.

Expected tree `741b5dbeb1fb5a07173a35642f74c106d0038e2c`. Compare with `git -C build/baseline/source write-tree`. The [README](../README.md#optional-flight-recorder) covers individual controls and historical measurements. A matching tree proves source replay, not frame pacing.