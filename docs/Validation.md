# Validation and incremental replay

Use PowerShell 7.4 or newer from the project root. Use a dedicated writable volume with enough space. Keep isolated test caches outside the source checkout. The examples use an adjacent private directory. Choose a fresh output name for every replay.

## During development

```powershell
./Build.ps1 -Series RecorderDilihPreview -SourceOnly -Output build/preview
./Build.ps1 -Series RecorderDilihPerformance -SourceOnly -ResumeFrom build/preview -Output build/iteration
$dev = @{ Output = 'build/iteration'; IsolationRoot = '../private-validation' }
./scripts/Test-Stack.ps1 @dev -Stage Check -Package larp-gpu
./scripts/Test-Stack.ps1 @dev -Stage Focused -Package larp-shader -Filter wave32_and_wave64
```

The base and recorder series always replay. Each line of `ports.txt` records the predecessor tree, patch digest, result tree and patch name. The first difference ends reuse. The script imports the last matching Git tree from a trusted local output, verifies it, then applies the remaining patches in order. If the old Git objects are gone, omit `-ResumeFrom`. Never use a resumed output for acceptance.

Group related edits before checking. Immediately exercise affected safety tests. Use a single patch writer. Independent CPU tests can run concurrently within the test runner. Lower `-Threads` for shared-state investigations. Keep hardware cases, gameplay and measurements isolated. Stage intended source edits in the private replay before validating them, then preserve them as standalone patches and verify their replay.

## Acceptance

```powershell
./Build.ps1 -Series RecorderDilihPerformance -Output build/clean
$run = @{ Output = 'build/clean'; IsolationRoot = '../private-validation' }
./scripts/Test-Stack.ps1 @run -Stage Release
./scripts/Test-Stack.ps1 @run -Stage Hardware
./scripts/Test-ReplacementStage.ps1 -Output build/clean
./scripts/Test-Recorder.ps1 -Output build/clean
./scripts/Test-Workflow.ps1 -Output build/workflow-check
```

Use a clean replay and locked build. Release runs the entire workspace with submission ahead disabled and enabled in separate processes. Cargo reuses matching artifacts from the same target directory. The short `Build.ps1 -Test` smoke path alone does not cover this matrix. The inspector build verifies toolchain, compiler option, tool sources, embedded inputs and executable hash before reuse within an output. Recorder tests still run.

Hardware requires the Windows Graphics Tools, SDK DXC on PATH, a compatible GPU and both staged ray-tile variants. The [hardware inventory](../configuration/hardware-tests.json) names the isolated D3D12 and DXC cases and required switches. Revisit the inventory when upstream ignored tests change. Run only applicable adapter-specific cases and document exclusions. Stop on a device or hardware fault. Never count skipped cases as passes.

### Evidence and retries

Each invocation prints a unique directory under `<output>/validation`. Keep the local JSON records with the logs. Compare source tree, lock digest, compiler and Cargo versions, profile, submission mode, test selection, runner hashes and device configuration before comparing evidence. A prior pass never automatically satisfies a new acceptance gate.

For named failures, pass the failed JSON record to `-RetryFrom` in the Focused or Hardware stage. For example, set `$failed` to the reported mode JSON path and run `./scripts/Test-Stack.ps1 @dev -Stage Focused -RetryFrom $failed`. Hardware retries use the same named cases and all their variants. Inspect compilation or process failures directly. After repairs rerun the complete affected gates. Retain matched gameplay and visual checks before promotion.

### Warm seeds

Only use a closed private fixture. Supply a seed directory containing `cache/` and `identity.json`, and an independently verified target identity. Both JSON objects require exactly seven string fields. Record adapter, driver, backend and pix mode as `adapter`, `driver`, `backend` and `pix`. Use full 64-digit hex digests for `translation`, `pipeline` and `replacements`. Use the same canonical identity inputs and sorted replacement inventory on both sides. If any identity is unknown, warm a new seed. The helper compares supplied evidence and does not discover driver or runtime settings.

Run `./scripts/Copy-WarmSeed.ps1 -Seed $seed -Identity $targetIdentity -Output $freshRun` once per run. This verifies independent copies and refuses links inside the seed. Treat a missing output identity as an incomplete copy. Confirm the manifest actually loaded from each isolated copy before scoring. Never point the helper at a live installation, profile or shared driver cache.
