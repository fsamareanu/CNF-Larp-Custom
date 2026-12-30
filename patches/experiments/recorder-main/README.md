# Independent RecorderMain experiments

Neither patch is in the default stack. Start each experiment from a fresh
RecorderMain tree following [the recorder guide](../../../docs/Recorder.md).
The upstream revision is [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Verify the staged source with `git write-tree` before applying exactly one patch.

| Variant | Git tree after staging | Focus |
| --- | --- | --- |
| RecorderMain | ea358b217efc2bccdfdb56046d177e74e6f5b72f | Control |
| compat-material | ee7a21eabe9af6360d768a20a27365c54f4cd209 | 64 address shards, exact-address waits |
| compat-pso | 3ab452a7ddfac2ab790239c3887b2476b355ca4d | Up to four later states per previously drawn pixel program and 256 candidates in total |

From the staged source tree, set `$patch` to the absolute path of the chosen
variant's `integration.patch`. Skip patch application for the control.

```powershell
git apply --check --index $patch
git apply --index $patch
git write-tree
cargo build --locked --release -p larp --bin larp
```

Run the relevant regression filter in the same source directory.

```powershell
cargo test --locked -p larp --bin larp -- heap_events::tests
cargo test --locked -p larp-gpu --lib -- sibling_residency card_ceiling drawn_pipeline_residency commit_guard
```

The material patch keeps the original fence, publication lifetime and exact
predicate. Lock IDs 1 through 64 distinguish shards. The bind-while-setting
counter now reflects activity in the bind's shard. The PSO patch shares no
render state. Its prediction depends on catalog order and leaves preload,
card and commit safeguards in place. It changes the warm manifest identity.
Warm it separately and retain only the matching generated manifest when
restoring the common seed. Never relabel a manifest or copy learned draw
history from a measured run.

## Initial warm screen

One run per variant, scored from 3 to 140 seconds after DLSS initialization.
Use isolated copies of the same saves, shader and pipeline seed, draw history,
driver cache and scripted input. Keep recorder groups enabled, 4K DLSS
Performance preset M, SDR, 60 FPS limit, FG and DirectX debug off.

| Metric | Control | Material | PSO |
| --- | ---: | ---: | ---: |
| World entry ms | 522.25 | 583.46 | 539.87 |
| Frames above 35 / 40 / 50 ms | 18 / 13 / 4 | 16 / 6 / 3 | 13 / 6 / 3 |
| Mean FPS | 56.16 | 56.63 | 57.13 |
| P95 / P99 ms | 22.56 / 28.55 | 22.00 / 27.23 | 21.89 / 27.30 |
| Worst ms | 111.38 | 69.86 | 65.73 |
| Contended lock events | 54,203 | 703 | 58,984 |
| Aggregate lock acquisition ms | 100.19 | 0.68 | 82.63 |
| Resident graphics PSOs | 2,581 | 2,581 | 2,748 |
| In-play blob loads / fresh compiles | 11 / 7 | 6 / 3 | 5 / 3 |

Worker times overlap. The number of compilation requests varied, including
in the material-only run. Confirm with reversed order before promotion.
Exclude the PSO manifest-building pass and the incomplete launcher attempt.
