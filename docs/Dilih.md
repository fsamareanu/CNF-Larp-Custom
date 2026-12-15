# DILIH host integration

The standard build takes [LarpCity v1.3.1](https://github.com/larpcity/larp/tree/01a5913403c77f5f86823079791e963f92998daf) through [eight verified patches](../patches/DILIH) from [DILIH v1.4](https://github.com/RicerBoy/DropItLikeItsHot/tree/c5f92c0f9d79d53ee811366598148e6f41538a87) stages. Credits and licensing are in the [README](../README.md#attribution). The locked [series](../configuration/stack.json) includes external source paths by hash. The default does not build the recorder.

For the private path use `./Build.ps1 -Series RecorderDilih -SourceOnly -Output build/with-dilih`. The [recorder and optional sampler](Recorder.md#recorder-first-replay) land first. The sampler already owns its tests. The workspace and GPU stages take the 14 shared host files listed in [the recorder lock](../configuration/recorder.json) from the verified donor revision. This replaces vanilla call sites as the host implementation changes. The recorder crate stays intact. The GPU stage excludes the duplicate sampler. Each intermediate tree must match the lock.

The [host integration](../patches/recorder/compat-standalone/integration.patch) then applies only the host portions, skipping the already installed crate and sampler moves. It binds to the donor's runtime directory and adds detailed submit-worker, wait and wake, descriptor, storage, mip, ray-tracing and recycling events. Before the [historical reserve compatibility step](Performance.md#reserve-provenance), the resulting tree must equal `3b7c9d2b87eb0ae68dc7033428cb5e0c537fdbc5`. The same offline report supports either build. Compare only observed metrics.

On these pinned sources the diagnostics feature fails with duplicate dropped functions and NoteText errors. The asset-policy test rejects the existing CODEOWNERS and guardrail test files. Both failures reproduce without the recorder. Keep checks enabled and investigate separately.

## 1.4.1 work in progress

[Precise waits](../patches/DILIH/compat-main/01-precise-waits.patch) ports [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/tree/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src) frame waits and the final pacer wait (SomeRandomGame, GPL-3.0-or-later). It is staged separately from the historical series. Do not treat it as the complete donor port.

On cc19ff33 with the recorder and sampler, the patch takes tree 37468a6b22cb0ef4530ae727187150908b1439b3 to f88b8f6d95718ddc413c026c14b99927e31fd2e9. The donor source remains available at the linked revision. The patch changes no shaders or translation keys and adds no unsafe code. The existing midframe observation path stays interruptible. The optional final wait releases the presentation lock before sleeping and rechecks the queue afterwards.

Leave defaults implicit. For private testing only, LARP_PRECISE_WAIT=1 in user.env beside options.ini opts into the donor deadline wait. LARP_SHORT_SPIN defaults on and yields over the last 250 microseconds. Setting it to 0 enables the older spin tail. Both settings are runtime-only and have no effect on the agreed frame-rate limit. No performance gain has been measured. Keep this port only while the host lacks equivalent pacing controls.

### Playback of the main preview

Use a fresh output directory with `./Build.ps1 -Series RecorderDilihPreview -SourceOnly -Output ./build/pacing-preview`. The [preview manifest](../configuration/dilih-main.json) records the donor revision, input tree, patch hashes and intermediate trees. The old Dilih and RecorderDilih targets remain on the earlier source.

[Frame pacing and monitor selection](../patches/DILIH/compat-main/02-pacing.patch) ports the same donor modules including framecap and monitor. It retains the main presentation and frame generation hooks, releases timing locks before sleeping, and uses the host translated settings UI. The monitor callback reads Windows display details synchronously at startup. The frame cap reads refresh data through Win32. These calls need a Windows display check. This change does not alter shader translation or GPU state.

The donor defaults to pacing off. For a matched 60 FPS fixture use `frame_pacing=cap` with `frame_rate=60` in the private settings file. Smooth delays short frames and does not enforce the title cap. The separate displayed frame cap includes generated frames and defaults to off. Leave the monitor at primary unless selecting an explicit Windows display. Review the effective settings before timing. No launcher edits are needed.

### Driver background work

[Background priority](../patches/DILIH/compat-main/03-background-priority.patch) adapts [DILIH bgidle](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/bgidle.rs) and the device policy from DILIH, dsvk/bandaid and Darner. Keep the existing Arc fix and Wine policy. On native Windows request background compilation off at device creation. If unavailable or refused, a worker makes 15 passes over ten minutes to lower named D3D background threads to idle priority. No polling on frame submission. Win32 thread handles are checked against the current process before changing priority. No registry changes, cache invalidation or changes to the pipeline list.

In user.env, LARP_D3D12_BACKGROUND=1 leaves runtime background work alone. LARP_D3D_BG_IDLE=0 disables the fallback, 1 explicitly selects named threads, and driver also selects unnamed compiler threads in nvgpucomp64.dll, which could slow foreground compilation. Leave both unset for donor defaults. Reassess when upstream covers fallback priority. Tests cover selection, names and thread filtering. Runtime effects on driver work and gameplay still need measurement.

### Submission worker preview

[Submission worker](../patches/DILIH/compat-main/04-submit-ahead.patch) adapts the [DILIH FIFO](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/submitahead.rs) and its queue and fence call sites. The worker owns detached recordings and retains pending fence references. Final queue release drains before destroying the queue. The unsafe Send contract depends on that drain and on detached host lists being transferable. Present, suspend, PIX forwarding and blocking fence waits also drain before observing the queue. Keep the scoped PresentX behavior. The worker plans independent closed groups under the submission lock for simple submissions. Repeated, multipart and cut lists use the conservative path. The separate ahead view pass is absent at this stage.

LARP_SUBMIT_AHEAD defaults on with late submission. Set it to 0 in the fixture user.env to compare synchronous preparation. GPU timing and explicit LARP_SEND_AS_PREPARED=1 disable the worker. LARP_SUBMIT_AHEAD_MERGE=1 permits adjacent compatible calls to merge. LARP_SUBMIT_SPLIT defaults to 0. Leave both defaults for comparisons. The worker adds one thread and a bounded FIFO. It can read title memory later than the submitting thread. Verify resource lifetimes and GPU output before accepting it. No translation or cache format changes. Review these controls when the host has an equivalent worker.

Targeted queue, worker, fence and group planning tests passed in both modes. The D3D12 suspend test was ignored. These checks do not establish gameplay performance or full donor parity.

### Mapped upload buffers

[Upload pool](../patches/DILIH/compat-main/05-upload-pool.patch) ports [DILIH 1.4.1 uploadpool](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/uploadpool.rs), credited to ciips/ATLAS changes 95d8677 and 13d4c4c (GPL-3.0-or-later). The goal is fewer mapped allocation calls during command recording and streaming. LARP_UPLOAD_POOL defaults on. Set 0 in user.env before launch for the unpooled path. Read once on first use. Review when the host offers equivalent reuse.

Power-of-two classes from 64 KiB through 32 MiB retain up to 16 buffers per class and 256 MiB total. Above 128 MiB the once-per-second cleanup trims buffers idle for 600 frames. An oversized class allocation failure retries the original smaller request. Only the final shared owner returns a buffer to the pool. Command list reset, texture object uploads, mip copies and both piece retirement paths must retain ownership through their final read. The unsafe Send and Sync contracts cover free-threaded D3D12 resources and disjoint mapped ranges. This is separate from the CPU mip reserve. No shader or pipeline cache format changes.

Retain the host’s [deduplicated retirement and batched slot lookup](https://github.com/larpcity/larp/pull/5399) and [indexed mip lookup and barrier waves](https://github.com/larpcity/larp/pull/4404). No duplicate switch for either. Synthetic tests cover limits, concurrent returns and idle trimming. A separate D3D12 test holds two references and checks that the arena is reusable only after both release. It does not measure a gameplay frame.

### Archive concurrency

[Archive read limit](../patches/DILIH/compat-main/06-archive-read-limit.patch) ports [DILIH reads.rs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage/reads.rs) from larp-amd 4.6.1 via larp-frontier v2026.12.08-exp2 (GPL-3.0-or-later). Leave LARP_DSTORAGE_FILE_READS unset for unrestricted reads. Set it to 1 through 64 in user.env before launch only when testing seek contention. A low limit can slow an SSD.

Only file reads hold a permit. Memory reads, decoder worker counts, independent file handles and fallback reads retain the host implementation. The permit drops on failure as well as success. No shader or pipeline cache changes. Revisit this switch if upstream adds its own storage concurrency control.

### Recording order

[Recording order](../patches/DILIH/compat-main/07-recording-order.patch) carries [DILIH’s phase scheduler](https://github.com/RicerBoy/DropItLikeItsHot/tree/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/subrender) unchanged, including its tests. See [DILIH credits](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/CREDITS.md) for LarpCeption c884a22 and 5794626, the GimzzyLarp 4.5.2 task window and reserve, and DILIH’s light-scene guard. Keep the host’s existing cell cache and hook verification. The supported title layout and successful recording-thread expansion are prerequisites. The scheduler uses unsafe call hooks on verified sites, operates under the existing ring lock and leaves the original order on invalid task numbers. No shader or pipeline cache changes.

The default starts up to four heavy independent phases first. The meter publishes average draws per frame once a second. Below 6,000 draws or before the first reading, the batch keeps its order. Dynamic selection checks readiness at dequeue. In user.env, LARP_SUBRENDER_LPT accepts 0 or off, 1 or on for four, a count up to 16, or all. LARP_SUBRENDER_LPT_MIN_DRAWS=0 removes the light-scene guard. LARP_LPT_DYNAMIC_POP=0 disables the dequeue rule. Leave LARP_LIGHTING_BOOST and LARP_SUBRENDER_GANTT unset unless testing priority changes or tracing to a dedicated file. Review these controls when main gains equivalent recording order.

Unit tests exercise scheduling bounds, dynamic readiness, profiling output and the existing host cache. Check the startup log and phase counts before attributing any gameplay change to this patch.

### CPU worker budgets

[Worker sizing](../patches/DILIH/compat-main/08-worker-budget.patch) uses [DILIH’s topology and sizing rules](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cpus.rs), including the menu policy credited to [uwutaube #261](https://github.com/RicerBoy/DropItLikeItsHot/pull/261). Restrict the count to the process mask. Keep LarpCity’s explicit worker settings, memory limits, integrated GPU and vendor guards, and preload affinity plan. The host menu limit of 24 already matches the effective maximum after the memory cap. This patch adds no thread pinning and does not port the optional bulk core override.

Recording uses five workers below 12 logical processors, six below 16 and eight otherwise. Wide refreshes use two to six workers based on fast cores remaining after submission and title work. Storage defaults to half the logical count within two to eight before memory and UMA limits. The unsafe Windows queries are confined to startup or first pool use. No per-frame topology scan or shader cache changes.

Leave LARP_THREADS_AUTO unset for this policy. Set it to 0 in user.env for donor legacy counts including the same number of pipeline makers in play and at the menu. Pool-specific overrides take precedence. Recheck on upstream worker policy changes. Tests cover partial masks, topology records, CPU budgets, host memory tiers and recording order.

### Second chances for recently evicted textures

[Kept textures](../patches/DILIH/compat-main/09-kept-again.patch) adapts [DILIH’s retention policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/keptagain.rs) to the host’s age-ordered mip store. The [8 GB report](https://github.com/RicerBoy/DropItLikeItsHot/issues/313) motivates checking eviction churn. The benefit on a larger card is unknown. Leave LARP_KEPT_AGAIN unset for normal eviction. Set it to 1 in user.env before starting to experiment. Review after measuring re-requests and eviction costs.

When the same texture is requested within 60 seconds of eviction, it can earn a second chance. Protection expires after five minutes without use. The admission threshold is three quarters of the current kept count, with at most 65,536 tracked names per table. Each frame allows at most one rotation before forced eviction. Moving a texture preserves the byte count and retirement queue. Tests cover a protected cache under pressure, ageing, repeated requests and pruning.

The optional policy adds map lookups and occasional pruning under the store lock. Its 30-second report tracks drops, re-requests and second chances. It changes neither disk caches nor the CPU mip buffer reserve. No new unsafe code.

### Menu pipeline ordering

[Menu ordering](../patches/DILIH/compat-main/10-hold-order.patch) ports [DILIH 1.4.1 holdorder](https://github.com/RicerBoy/DropItLikeItsHot/blob/e8a552a0bb426709b830f7801351d5278c81f4d3/crates/larp-gpu/src/pipeline/make/holdorder.rs). LarpCity already prioritizes requested work, then compute. Leave LARP_HOLD_LARGEST_FIRST unset for normal ordering. Set it to 1 in user.env only for comparing cold menu holds. During the hold the largest programs in each queued lane go first, preserving the priority of explicitly requested work. After release the regular queue and shared-shader avoidance resume.

The opt-in scans a lane under lock and bypasses graphics grouping during the hold. [Upstream recorded a slower whole-set compile with size ordering](https://github.com/larpcity/larp/commit/e168b47b). Check cold-start completion time before adopting it. Tests cover stale entries, queue priority, worker ownership and return to normal order. The ordering module is registered in the pipeline source fingerprint. This may invalidate a prior manifest. No shader or unsafe changes. This is independent of offline precompile.

### Private startup data

On Windows, a compiled `RecorderDilihPreview` or `RecorderDilihPerformance` build stages [user.env](../configuration/user.env) in the package root. The performance executable also defaults to both settings internally. The preview still needs the two lines in `user.env` beside `options.ini`. Keep one assignment per key and leave the shipped launcher unchanged.

- `LARP_CHUNKS=0` disables location-based pipeline selection and release. The spatial pipeline maps are inactive in this mode.
- `LARP_WARM=all` selects the full known list for startup. The engine can accept menu input while preparing the list and holds world entry for queued work. It can still release unused graphics pipelines after caching them. Keep the default memory guard. Forcing full graphics residency bypasses that guard.
- Set `LARP_CHUNKS=1` and `LARP_WARM=used` to restore the donor policy explicitly. Changes to the runtime environment can invalidate the warm manifest. Keep the cache at the same path across launches.

To include the optional private tables, download [DILIH v1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/releases/tag/v1.4.1) and supply the original ZIP. PowerShell 7.4 and Node.js are required for staging. Choose one of these commands.

```powershell
# Fresh build
./Build.ps1 -Series RecorderDilihPerformance -Output ./build/full -DilihTablesZip ./dilih-stable-1.4.1.zip
# Or add the tables to an existing closed private installation
./scripts/Stage-DilihTables.ps1 -Archive ./dilih-stable-1.4.1.zip -Output ./my-package
```

The importer checks the pinned ZIP digest, reads only the donor executable as data and verifies three embedded blocks with the existing extractor. It installs `atlas-effects.txt`, `atlas-cells.txt`, `atlas-textures.txt`, `tex-general-pools.txt` and `cutscene-pipelines.txt` under `cache/pipelines`. Matching files are reusable. Conflicts abort before copying. These are hints for the matching title build, not shader code or PSO descriptions. Never commit or redistribute extracted data. Back up the destination before importing. To revert, remove only files added by that import.

For a package with populated `created-pipelines.bin` and `created-shaders.bin`, optionally copy [Precompile-BeforePlay.ps1](../scripts/Precompile-BeforePlay.ps1) to the package root as `user.ps1`. Preserve existing launcher logic. Use the standard Series X command file, which runs a dedicated PowerShell process. Do not dot-source the hook into an interactive shell because it terminates the launcher process on failure. For a fresh cache, collect the catalogs first.

With `LARP_WARM` unset, blank or set to `all`, this hook prepares every catalogued pipeline and its referenced shaders. It passes the title manifest to select the correct settings. Keep a raw shader survey separate. A standalone translation failure aborts the survey before pipeline preparation begins. A survey result does not establish which pipelines are affected. Explicit `used`, `0` or `off` skips the offline process and changes runtime warmup too. To keep full runtime warmup alone, remove only the hook. The launcher waits for successful command-line completion. The game can still show progress while loading cached pipelines. Progress appears in the console and diagnostics go to `logs/precompile.log`. Correct failures and retry, or remove the hook to restore normal startup. Repeat launches check the compiler's stamp and blob inventory. The performance build counts whole-draw fallbacks for replacement pixel programs separately. An unavailable base pipeline still blocks launch. Newly encountered states, driver rejection and later reloads can still stall a draw. Test the launcher contract with `./scripts/Test-PrecompileGate.ps1 -Output ./build/gate-test` in a fresh folder.

### Offline precompile

The [offline command](../patches/DILIH/compat-main/11-offline-precompile.patch) ports [DILIH's CLI](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/precompile.rs) and [pipeline workers](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/precompile.rs) to LarpCity's catalog, manifest and native blob writer. It is part of the preview executable. No extra binary, recipe pack or automatic launch step is required.

With the game closed, run this from the build's bin directory in the same environment as the game. A direct executable invocation bypasses launcher scripts. Match the cache directories, shader replacements, adapter and translation settings. Compare the printed translation key and cache path with the intended run before relying on a warm cache.

```powershell
.\larp.exe precompile --if-needed --progress
```

With no paths, the command uses pipeline descriptions and shader containers collected locally by previous runs. Passing files or folders also translates shaders found there. It cannot predict unseen pipeline states. A new route, a driver change or different settings can still cause compilation during play.

- Use `--used-only` to limit the work to graphics pipelines already drawn and compute pipelines.
- Use `--jobs N` to choose a worker count. The automatic count accounts for processor availability and installed memory. Leave `LARP_PRECOMPILE_MEMORY_CAP` at its default unless diagnosing worker sizing.
- Use `--if-needed` for repeat runs. An unchanged stamp still requires the requested blobs to be present. A partial catalog, unreadable input or failed pipeline is an error. Correct the input and rerun to reuse completed entries.

The runtime-only host diagnostics and processor counts are classified separately. The ordering and offline pipeline sources participate in the pipeline fingerprint, so an older manifest may need rebuilding. No shader translator change is required.

### Split-wave shared-memory barriers

[Patch 12](../patches/DILIH/compat-main/12-lds-one-half.patch) adapts [DILIH #356](https://github.com/RicerBoy/DropItLikeItsHot/pull/356) from [release/1.4.1-source](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower.rs). The release enables the optimization by default. The earlier proposal required opting in. Set `LARP_LDS_ONE_HALF=0` in the fixture's `user.env` beside `options.ini` to compare against conservative barrier placement.

LarpCity can already omit certain barriers before reads. The patch additionally skips a barrier before a write when the compiler proves all accesses since the last meeting in that block use the same wave half. It retains LarpCity's per-program rules for single-wave groups, uses its existing lane analysis and does not change native wave64 execution. It adds per-shader analysis during translation and no unsafe code. The new switch participates in shader cache identity. Allow a fresh warmup before comparing builds.

Synthetic translation on the wave32 path kept the first barrier and omitted the second for two writes by thread zero. Opposite-half writes and a group without proof kept both. Native wave64 required no split barriers. The same tests passed with the switch off, keeping both barriers on the split path. This checks emitted synchronization, not hardware timing or visual parity.

### Consecutive global reads

[Patch 13](../patches/DILIH/compat-main/13-global-loads.patch) adapts the global-load portion of [DILIH #354](https://github.com/RicerBoy/DropItLikeItsHot/pull/354) from [the release translator](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower.rs). [LarpCity eba0bf25](https://github.com/larpcity/larp/commit/eba0bf25) already batches scalar buffer and table-constant loads. Retain its integer loads, offset guards and masks. Only group a global root-buffer read when the full range, including root bias, avoids per-word wrapping and clamping. Keep code constants, memory-directory accesses and sub-dword loads on their current paths.

The release default is enabled. Set `LARP_SMEM_VEC=0` in the private fixture's `user.env` beside `options.ini` to disable the added global path. This changes translation identity. No new unsafe code or per-frame runtime check. Synthetic tests count emitted reads for widths two, three and four, a wrapping offset, and both switch states. Existing scalar-buffer and memory-directory tests still pass. Timing and rendered output remain to be measured on the full route.

### Private exchange slots

[Patch 14](../patches/DILIH/compat-main/14-exchange-slots.patch) ports the remaining shared-memory changes from [DILIH #355](https://github.com/RicerBoy/DropItLikeItsHot/pull/355) using [the release control-flow check](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/bitcode.rs). Unlike the initial proposal, the release checks the group synchronization bit. A memory fence alone cannot stop the other wave. Only remove a trailing barrier on a private slot if every way back to its store crosses a permanent group wait.

The default enables private slots for split-wave exchanges and branch decisions. Added slots cannot grow group memory beyond 8 KiB. For larger shaders, keep LarpCity's existing shared-slot and paired paths. Set `LARP_EXCHANGE_OPT=0` in the private fixture's `user.env` beside `options.ini` to disable the additional pass. This changes the shader cache key. Control-flow traversal adds translation work and extra group memory can reduce occupancy. No new unsafe code.

The test counts barriers retained after lowering. A synthetic two-wave program kept five of nine barriers and returned the expected words for all 128 threads on an RTX 4090 with both paths. Tests cover a bypass edge, a fence-only loop, a permanent group wait and the allocation cap. Native wave64 hardware was unavailable. This is a synchronization check, not a gameplay FPS measurement.

### Paged view storage

[Patch 15](../patches/DILIH/compat-main/15-view-pages.patch) adapts DILIH's [paged view table](https://github.com/RicerBoy/DropItLikeItsHot/blob/2409bb1a235f0c61b5494c08a32bba0695d637e0/crates/larp-gpu/src/descriptor/entries.rs) and single index lookup. The previous vector could move every entry while the view lock was held. A growth now allocates one page of 4,096 entries at a time. Free slots are reused lowest first. Returning an empty page keeps its generation so a stale record cannot resolve to a newly allocated view.

Place overrides in `user.env` beside `options.ini`. `LARP_VIEWS_TABLE_TRIM=0` disables returning empty pages. The default keeps pages covering the first 16,384 entries (`LARP_VIEWS_TABLE_KEEP`) plus four empty pages (`LARP_VIEWS_TABLE_SPARE`) to absorb churn. The extra page lookup and bitmaps trade some CPU work for fewer large allocations. No unsafe code added. The new source is registered in the pipeline manifest fingerprint. Warm the new build before measuring.

This patch changes storage only. It keeps [LarpCity #3438](https://github.com/larpcity/larp/pull/3438)'s ownerless cap and second chances and [#6491](https://github.com/larpcity/larp/pull/6491)'s retirement outside table locks. DILIH's separate policy for views still in use is not part of this patch. Tests exercise page return and reuse, stale generations, retained pages, and retirement with both trim settings.

### Existing upload work

The preview keeps LarpCity's [batched mip copies](https://github.com/larpcity/larp/commit/4321006b) and [per-frame trim check](https://github.com/larpcity/larp/commit/af15a7e6), including [the recheck under the store lock](https://github.com/larpcity/larp/commit/15b2254a). These operations already run without DILIH's optional `LARP_MIPS_SEND_FAST` and `LARP_MIP_TRIM_FRAME` switches.

### Concurrent host copies

[Patch 16](../patches/DILIH/compat-main/16-one-maker.patch) separates [DILIH's maker coordination](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/copyslab.rs#L1329-L1447) and [lookup changes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/shadow.rs#L5038-L5054) from the allocator in [DILIH #239](https://github.com/RicerBoy/DropItLikeItsHot/pull/239). LarpCity's fed heap already coordinates its own creation. Other misses can race after dropping the table lock.

- Keep `LARP_ONE_MAKER` implicit for the DILIH default. For the same range, object and class, a competing thread waits outside the buffer table lock and retries lookup after the maker exits, including on failure. A nested request by that maker bypasses the wait. After 200 ms a waiter can create its own copy. Check the timeout count when investigating long frames.
- Set `LARP_ONE_MAKER=report` in the profile's `user.env` to count collisions without waiting, or `LARP_ONE_MAKER=0` to bypass coordination and reporting. The periodic log shows cumulative counters. A nonzero wrong-range count indicates an error.
- The claim stays on its creating thread. The existing unfilled-copy fallback and heap ownership stay unchanged. No cache identity change or new unsafe code.

### Reusable host-copy buffers

[Patch 17](../patches/DILIH/compat-main/17-copy-slabs.patch) ports the [DILIH allocator](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/copyslab.rs) and [thread roles](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/hoststall.rs) from [#239](https://github.com/RicerBoy/DropItLikeItsHot/pull/239) and [the 1.3 revision](https://github.com/RicerBoy/DropItLikeItsHot/commit/c39a535492b6d5c7d6ac86b2c553004f4caa5e20). The worker supplies individual D3D12 buffers of 64–960 KiB, in 64 KiB increments. It can reduce first-use driver calls at the cost of retained memory and worker activity. These are host copies of buffers, separate from texture mip storage. Shader and pipeline cache identity is unchanged.

- Leave `LARP_COPY_SLABS` implicit for normal reuse. In the active profile's `user.env`, `0` bypasses the pool, `report` counts requests without pooling, and `verify` also samples mapped buffers for zero contents and compares updates with stable title bytes. Patch 16 has its own independent switch.
- `LARP_COPY_SLABS_MB` defaults to 256 MiB for mapped buffers. `LARP_COPY_SLABS_MEM=card` requests GPU upload heaps instead of system memory. If unsupported, the pool stays off. `LARP_COPY_SLABS_CARD_MB` defaults to 1024 MiB for the separate unmapped card pool, also subject to the card budget. Both limits clamp to 16–4096 MiB. They bound the pools, not all device allocations.
- The alias pool keeps priority. Stock misses can still use LarpCity's single-use placements, packed copies or normal allocations. A fallback count alone does not imply a committed allocation. Check the per-class report and orderly shutdown summary for stock pressure, unexpectedly retained resources and failed verification.
- A returned buffer waits for external references to clear and then passes through submission retirement. Early returns are parked again. Mapped pieces are cleared before reuse. Recycled card pieces receive a full first upload, including padding. If staging fails, discard the unpublished piece and request zeroed storage outside the locks. A failed replacement leaves the table untouched.
- D3D12 creation, mapping, thread priority and raw memory fills use unsafe Rust. A piece can move between threads with its resource. Ownership stays exclusive during zeroing. The optional comparison reads through the host's fallible memory reader.
- For the two device tests, use a fresh isolated D3D12 test process with `LARP_COPY_SLABS=verify` and run `cargo test --locked -p larp-gpu --lib -- --ignored --test-threads=1 held_references_delay_recycling slab_first_fill_covers`. These exercise reference retention, recycling, clearing and upload contents. They do not measure gameplay frame times or simulate a GPU timeout.

### Optional live controls

[Patch 18](../patches/DILIH/compat-main/18-live-controls.patch) ports the [DILIH 1.4 reader](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-core/src/live.rs) from [#363](https://github.com/RicerBoy/DropItLikeItsHot/pull/363). It wires the upload pool from patch 05 and lists only implemented live controls at startup. Leave `LARP_LIVE_FILE` unset for normal play and matched benchmarks. No polling thread starts by default.

For a private diagnostic run only, set `LARP_LIVE_FILE=<path to a separate text file>` in the fixture's `user.env`. Each line in that file is a registered name and literal value, for example `LARP_UPLOAD_POOL=0`. The reader checks once a second and applies changes at present, with a fallback if presents stop. Removing a line or the file restores the startup value. Changes appear in the log. An unknown name is skipped. The clock helpers alone do not change the title's time. No shader or pipeline cache change.

### Prepare host copies before a draw

[Patch 19](../patches/DILIH/compat-main/19-buffer-ahead.patch) ports [DILIH's buffer worker](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/bufahead.rs), including the [1.4 updates](https://github.com/RicerBoy/DropItLikeItsHot/pull/363) based in part on ciips/ATLAS C55, 95d8677 (GPL-3.0-or-later). A deferred buffer view write queues its range for an ordinary host lookup on a below-normal-priority worker. The draw still uses the normal lookup. Notes hold weak references, so they cannot extend a buffer's lifetime. Repeated writes of the same range within two seconds are coalesced. A stale or speculative request can cost CPU and memory without benefiting a draw.

Use the fixture's `user.env` only when diagnosing. These switches affect runtime scheduling alone. Installing this patch changes `descriptor/host.rs`, an input to the warm manifest, so allow a manifest refresh before a matched run. This does not by itself require recompiling every shader.

- `LARP_BUFFER_AHEAD` defaults on. Use `report` to measure write-to-fetch lead without starting the copy worker, or `0` to bypass this feature. `LARP_BUFFER_AHEAD_LEAD_MS` defaults to 5 and controls the coverage metric for draw-time fetches taking at least 1 ms.
- `LARP_BUFFER_AHEAD_FRAME_MB` and `LARP_BUFFER_AHEAD_FRAME_N` each default to 32. The worker skips work exceeding either per-frame allowance. `LARP_BUFFER_AHEAD_IDLE_MB` defaults to 128. Requests pause above this undrawn-byte threshold. Accounting ages out after 300 frames. None of these limits bounds total process memory.
- `LARP_COPYAHEAD_RW` defaults on and can also be controlled through patch 18. Already noted ranges take a shared lock for the first check. A full table prunes dead notes before clearing. Set `0` to use the write lock only.
- Inspect the five-second and exit summaries for queue drops, skipped requests, unused copies, slow fetches and how often the draw found a different copy. The isolated D3D12 test `a_draw_finds_the_same_copy_as_the_buffer_worker` checks identity and undrawn-byte accounting through the real lookup. It does not benchmark a rendered frame.

### Mip texture preparation

[Patch 20](../patches/DILIH/compat-main/20-texture-preparation.patch) adapts [DILIH's storage path](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/mips.rs) from dsvk/bandaid and [its bounded worker](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/texearly.rs) from [muffincobra's #3092](https://github.com/larpcity/larp/pull/3092), GPL-3.0-or-later. [LarpCity #6457](https://github.com/larpcity/larp/pull/6457) already provides a shared placement slot and retries failed speculative allocations at submission. Both workers use that slot. Queue entries hold weak references and the bounded worker accounts for bytes separately until drain or drop.

Use the fixture's `user.env` for overrides. Both settings also support patch 18's optional live control.

- `LARP_TEX_AHEAD` defaults on. The storage worker attempts placement after detiling a changed upload. The existing LarpCity queue can still prepare outstanding copies and views. Set both switches to 0 to defer this work to demand.
- `LARP_TEX_EARLY` defaults off. Set to 1 to give changed and loaded uploads to one dedicated worker instead. It admits up to 256 pending requests and limits allocated textures awaiting drain to 256 and 64 MiB. Set to `guarded` or 2 to also require room for another texture heap block. A full queue, missing worker or failed allocation leaves the regular path available.

The switches change allocation timing without changing shader code. Allow a warm manifest refresh when moving builds. The worker tests cover single placement across mode changes, retry, accounting, queue saturation and panic recovery. Gameplay impact still requires a matched run.

### Diagnostics test compatibility

[The test-only fix](../patches/prod/larpcity-6591/daa8e617bdc84e17a608d626458172fa0eb133d1/compat-main/diagnostic-stage-test.patch) supplies the optional strides argument added by [LarpCity #6591](https://github.com/larpcity/larp/pull/6591) to the isolated descriptor retirement test from [#5145](https://github.com/larpcity/larp/pull/5145). The fixture creates a raw buffer without structured strides. This fixes E0061 when compiling the diagnostic tests on the pinned upstream revision. No production behavior or cache key changes. Drop it when upstream updates that call.

### Alignment of typed views

[Patch 21](../patches/DILIH/compat-main/21-fed-lead.patch) adapts [DILIH's fed heap lead](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/fedlead.rs) after NoneNameDev/SomeRandomGame (GPL-3.0-or-later). [LarpCity already searches both sides of a placement](https://github.com/larpcity/larp/commit/a582c510). The standard search now has DILIH's 15 lines before the copy instead of two, adding 832 KiB per fed heap. The actual placement offset stays with that heap. Set `LARP_FED_LEAD=0` in the fixture's `user.env` to remove all lead lines on startup.

Tests cover the first two lines at 12 and 24 bytes per element and a 20-byte grid that needs three lead lines. The grid test checks placement arithmetic only. This changes neither shader translation nor the pipeline recipe format.

### Mapped buffer policy

[Patch 22](../patches/DILIH/compat-main/22-mapped-buffer-policy.patch) isolates [DILIH's selection and tests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/nvapi.rs) and [status messages](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/buffers.rs) in `nvapi/mapping.rs`. Only the once-per-process selection changes. The same D3D12 feature query moves with it. The native allocation, mapping and heap lifetime logic stays in LarpCity. No shader or pipeline format changes.

In the private fixture's `user.env`, leave these unset for normal operation. Restart between changes.

- `LARP_CARD_MAP=off` simulates absent upload heaps and disables explicit CVV. `cvv` skips the GPU upload path but allows explicit NVAPI CVV through `LARP_CVV=1` or the menu.
- `LARP_CVV_FALLBACK=1` also permits NVAPI when upload heaps are absent or simulated absent, even with `off`. It requires a discrete NVIDIA GPU, a successful driver query and BAR1 larger than 256 MiB. Otherwise the caller keeps its ordinary path.

On the RTX 4090 the isolated mapped-buffer test selected GPU upload by default and returned no mapping with `off`. The forced fallback query returned no answer and safely declined the mapping. A successful CVV allocation remains unverified on hardware. The policy tests exercise both successful and rejected BAR1 responses.

### Direct buffer object writes

[Patch 23](../patches/DILIH/compat-main/23-direct-object-closes.patch) adapts [Nipeno's DILIH PR #289](https://github.com/RicerBoy/DropItLikeItsHot/pull/289) at [the 1.4.1 source revision](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/shadow/objdirect.rs). It uses the host's mapped UAV allocator and takes a submission boundary after either copy path. A write lock can close directly into mapped memory only when the last queued copy has landed and the first reader of the previous direct write is no longer in flight. Initial uploads stay queued. Unmapped copies keep the existing zero-fill, stock and placement rules.

Leave LARP_OBJECT_DIRECT unset for the donor default (on), or put LARP_OBJECT_DIRECT=0 in user.env before launch to force staged closes. LARP_CARD_MAP=off also prevents mapping. Direct writes move traffic to the closing thread. Compare CPU closes, copy waits and late frames before judging the tradeoff. Summary accounting follows the host's info logging filter. The diagnostics feature also compares selected copies with title memory. No new shader code or cache format. Run direct_close_obeys_copy_and_first_reader_marks in fresh isolated D3D12 processes with upload heaps at defaults, with direct closes off and with mapping disabled.

### Direct graphics heap writes

[Patch 24](../patches/DILIH/compat-main/24-direct-fed-heap.patch) adapts the graphics heap part of [Nipeno's DILIH PR #289](https://github.com/RicerBoy/DropItLikeItsHot/pull/289) using the [release branch marks and submission rules](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapfeed/direct.rs). Keep LARP_HEAP_DIRECT unset for the donor default (on). To force queued copies, set LARP_HEAP_DIRECT=0 in user.env before startup. A host without GPU upload heaps, a failed placement or map, and LARP_CARD_MAP=off or cvv keep the ordinary heap. Buffer object mapping remains independent.

The first fill is queued. Each 64 KiB stripe records its last queued copy and the first submission that can see a direct write. The submission waits for earlier writes after dropping the feed lock. Concurrent writes touching an active stripe take the staged path. Early copies wait for those CPU stores. A partial staging flush retains pending marks even for stripes it also sent. Coalescing keeps contiguous spans but skips gaps on mapped heaps to avoid overwriting direct writes. The CPU trades bus traffic and bookkeeping for fewer queued copies. No changes to translation or shader cache formats.

Run the heapfeed tests and fed_mapping_switches_between_direct_and_queued_writes on an isolated D3D12 host with upload heaps at defaults, with direct writes disabled and with mapping disabled. The latter test checks CPU writes and the staging decision without executing GPU commands. Use the matched gameplay run for end-to-end timing and visual checks.

### Checking direct writes

[Patch 25](../patches/DILIH/compat-main/25-heap-in-flight-checks.patch) brings the diagnostics portion of [Nipeno’s #289](https://github.com/RicerBoy/DropItLikeItsHot/pull/289) from [air.rs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapfeed/air.rs) and [the mapped buffer check](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapfeed.rs). Only diagnostics builds count announcements overlapping unfinished copies. A stripe overlap is a proxy for a possible read. It cannot establish that a draw read those bytes.

For a targeted diagnostic only, set LARP_HEAP_CHECK=1 in the fixture's user.env with LARP_HEAP_DIRECT at its default and enable debug log output. Once the transient pool is known, each flip checks up to 32 mapped stripes against the CPU model, skipping pending copies and reporting GPU-owned differences separately. This reads write-combined memory under the feed lock and can slow the run. Remove the override before scoring. No shader or cache changes. The isolated GPU test card_check_skips_pending_copies_and_counts_only_overlapping_bytes exercises the check with a cross-stripe write.

### Input after a warmup

[Patch 26](../patches/DILIH/compat-main/26-warm-input.patch) adds [DILIH’s warm+ timing](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/script.rs) from [Nipeno’s #289](https://github.com/RicerBoy/DropItLikeItsHot/pull/289) to [the LarpCity input clock](https://github.com/larpcity/larp/pull/2702). The input script is optional. Set LARP_INPUT_SCRIPT in the fixture's user.env to the path of a text file. A line such as `warm+0.5s press A` waits half a second from the first script poll that observes input released. Existing `i0.5s press A` counts from the release timestamp itself, which can be earlier. Both stay pending during the hold. Keep the same clock in both arms of a benchmark.

No second warmup flag, controller backend changes, shader or cache changes. Run the GameInput tests, including warm_steps_count_from_the_first_poll_after_release, to check independent clocks and malformed times.

### Repeated buffer refreshes

[Patch 27](../patches/DILIH/compat-main/27-draw-refresh-cache.patch) adds the refresh cache from [sozialamt's DILIH #272](https://github.com/RicerBoy/DropItLikeItsHot/pull/272) as [ported in 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/draw.rs). LarpCity already limits [root word changes](https://github.com/larpcity/larp/pull/1065) and [redundant fixed state](https://github.com/larpcity/larp/pull/1557). Keep those paths unchanged.

Leave LARP_DRAW_DEDUP unset by default. Set LARP_DRAW_DEDUP=1 in user.env before starting to skip repeated refresh requests before they take the deferred list lock. Only the added refresh cache responds to this setting. It allocates 64 slots on first use, compares the full request including the exact-copy tag, and invalidates on list reset or refresh-key change. Hash collisions evict entries. Copies that only need a hold bypass the cache so their use is still recorded. No shader or pipeline cache changes. Test the refresh cache, constant spans, list resets and root views in both modes. Measure preparation time and long frames before recommending the switch.

### Copy queue priority

[Patch 28](../patches/DILIH/compat-main/28-copy-queue-priority.patch) ports [DILIH's copy queue selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/copykick.rs) from finn's [funk-larp change](https://github.com/funkyraptorzz/funk-larp/commit/13fdf3c) and [opt-in revision](https://github.com/funkyraptorzz/funk-larp/commit/ae1b13f). Leave LARP_COPY_QUEUE_HIGH_PRIO unset for normal priority. Set LARP_COPY_QUEUE_HIGH_PRIO=1 in user.env before starting to ask for high priority on the copy queue. A refused request warns once at device creation and retries at normal priority. A failed normal request still reports the original creation step. The draw refresh and priority switches now share the donor's opt-in parser.

This changes queue scheduling and can increase contention with rendering. It leaves queue type, graphics priority, shaders and cache formats unchanged. Check both requested and actual priority with copy_queue_reports_the_actual_priority in separate isolated D3D12 processes. Compare copy waits and long frames before choosing an override.

### Direct copies on graphics

[Patch 29](../patches/DILIH/compat-main/29-direct-copy-limit.patch) ports [finn’s upload routing via DILIH](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/copykick.rs) ([original](https://github.com/funkyraptorzz/funk-larp/commit/13fdf3c), [opt-in](https://github.com/funkyraptorzz/funk-larp/commit/ae1b13f)). Leave LARP_DIRECT_COPY_KB unset or zero to keep the upstream routing. For comparisons set a KiB limit or all in user.env. Only batched late graphics submissions without outstanding compute qualify. Pending mapped pieces can stay behind the mappings even over the limit. Count the remaining copies including zero-fill tails against the limit. The independent UMA option remains available outside this path.

This targets small upload round trips. Use the existing graphics list and retirement, fall back to COPY if list setup fails, and keep the existing compute ordering. Under the submission lock, signal earlier copies before graphics waits and publish a graphics fence point before subsequent copy writes. This extra GPU queue ordering can reduce overlap. The CPU never waits for completion here. No shader or cache identity changes.

The isolated direct_upload_between_copy_writes test with LARP_DIRECT_COPY_KB=1 checks the inclusive limit, queue selection, fence publication and readback of overlapping writes across COPY, DIRECT and COPY. It passed on an RTX 4090 with zero D3D12 debug messages. Gameplay timing and multi-queue stress remain for validation.

### Start queued uploads before list preparation

[Patch 30](../patches/DILIH/compat-main/30-early-copy-kick.patch) ports [DILIH’s early kick](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/copykick.rs) from [finn](https://github.com/funkyraptorzz/funk-larp/commit/13fdf3c) with the [opt-in default](https://github.com/funkyraptorzz/funk-larp/commit/ae1b13f). Leave LARP_EARLY_COPY_KICK unset unless comparing copy stalls. Set it to 1 in user.env with batched copies enabled to overlap queued uploads with CPU list preparation. This complements the upstream 512 KiB write trigger and the signal after normal uploads. It can add a second batch and signal. When a direct limit is active, estimating eligible bytes can take the owned-send and piece locks separately.

The early and normal drains share tail clearing, sparse ordering and retirement. Pending mappings defer geometry. Readbacks remain on graphics in their original order. The direct limit keeps small batches for normal routing. No cache or shader changes.

In an isolated test with an 8 KiB limit, the first 8 KiB stayed queued. At 16 KiB the early path signalled once and the normal drain sent nothing twice. The RTX 4090 debug layer reported zero messages. The test forces staged heap writes in its own process. This establishes routing, not a gameplay gain.

### Optional card copy limits

[Patch 31](../patches/DILIH/compat-main/31-card-copy-budgets.patch) carries uwutaube’s [DILIH #272](https://github.com/RicerBoy/DropItLikeItsHot/pull/272) limits from [shadow.rs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/shadow.rs). LARP_BIG_CARD_COPIES=1 in user.env raises aggregate title buffer copies from 1 to 4 GiB and mapped windows from 4 to 8 GiB. Leave unset by default. These are independent ceilings, not reservations. Existing per-buffer, placement, UMA and host memory checks still apply. This adds a cached switch read on placement, with no changes to resource lifetimes or shader caches.

Compare host transfers and residency waits before keeping the option on a large card. More local copies can also increase memory pressure. The [author’s follow-up](https://github.com/RicerBoy/DropItLikeItsHot/pull/272#issuecomment-7558107907) cautions against enabling the entire group. Check card_copy_limits_follow_the_opt_in in fresh processes for both settings. The optional staged-window path must use the same window_most limit when ported.

### Preserve slower frame intervals

[Patch 32](../patches/DILIH/compat-main/32-frame-rate-floor.patch) adapts [finn’s interval floor](https://github.com/funkyraptorzz/funk-larp/commit/c705f199f5a2c9a91d0012f09371f88ad05ebe1b) from [DILIH](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/frame.rs). Main already applies the settings cap with set_cap. Keep its clock lock and single settings hook. With LARP_RATE_FLOOR=1 in user.env, a 40 FPS cap slows a requested 60 FPS interval while a 60 FPS cap preserves a requested 30 FPS cutscene. A zero cap restores the last requested interval. Only literal 1 opts in. Leave unset to retain main’s stale-interval correction and nanosecond rounding.

The cached flag is checked on clock configuration, without another settings hook or any shader or cache changes. Compare frame:: tests at defaults and run rate_floor_applies_across_live_cap_changes separately with the opt-in. Keep this off for matched baseline runs.

#### Clock test isolation

[Patch 32b](../patches/DILIH/compat-main/32b-clock-test-isolation.patch) runs both policy checks through upstream’s test subprocess helper. With the opt-in inherited, the existing 40 FPS test observed 33.333 ms instead of the default 25 ms after a slower request. The default case explicitly disables the floor in its child and retains every assertion. The new child enables the floor and checks preserving longer intervals and changing the cap. Both tests run in the ordinary suite regardless of the parent environment. No runtime changes.

### Parallel COPY list recording

[Patch 33](../patches/DILIH/compat-main/33-parallel-copy-recording.patch) ports uwutaube’s [DILIH #272](https://github.com/RicerBoy/DropItLikeItsHot/pull/272) [copy recorder](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/copyrec.rs). LARP_COPY_PARALLEL=1 in user.env enables it with batched COPY uploads. Leave unset by default. The first disjoint run needs at least 256 copies after main’s culling and coalescing. The submitter and up to three persistent workers each record a list, with overlapping runs behind enhanced barriers on a final list. Graphics-side copies bypass this option.

The port uses main’s existing planner, fence counters and pending-copy classification. Unlike the donor’s shared result pointers and spin wait, each worker receives a private reply channel. A drop guard joins all dispatched readers even on unwind before their borrowed input can expire. Failed startup uses serial recording. Worker list leases remain tied to the finished submission. The opt-in adds batch scratch space, channels and scheduling overhead. No shader or cache identity changes. Recheck the barrier eligibility gate when integrating vendor-specific queue guards.

The isolated parallel_copy_orders_overlapping_tail test checks four lists for 512 separate writes, three when a full overwrite permits coalescing and five when a partial overwrite requires ordering. It checks all 2048 readback bytes. The RTX 4090 debug layer reported zero messages. Compare large copy recording spans and long frames in gameplay before opting in.

### AMD copy queue guard

[Patch 34](../patches/DILIH/compat-main/34-amd-copy-barrier-guard.patch) adapts [larpalpatin’s LarpCeption guard](https://github.com/larpalpatin/LarpCeption/commit/448981468b1aa7363013523f210d14043cf5af7d) via [DILIH](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/buffers.rs). For reported AMD SDMA hangs only, set LARP_AMD_COPY_BARRIER_GUARD=1 in user.env. Default off. On AMD this bypasses both parallel COPY recording and the serial global barrier, submitting each run separately. Coalescing within runs and graphics-queue uploads stay unchanged. This may increase queue calls.

Uses main’s recorded PCI vendor and a cached flag. No new API queries, shader changes or cache changes. Check copy_barrier_guard_only_for_amd_when_requested and the isolated parallel overlap test on non-AMD hardware with the flag requested. The vendor logic test cannot establish whether a physical AMD device hang is fixed.

### Offline pipeline timings

[Patch 35](../patches/DILIH/compat-main/35-offline-pipeline-times.patch) carries the translate harness from [uwutaube’s DILIH #261](https://github.com/RicerBoy/DropItLikeItsHot/pull/261) and [DILIH #272](https://github.com/RicerBoy/DropItLikeItsHot/pull/272) using [the release implementation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/translate.rs). For offline larp translate --pipelines only, set LARP_PSO_CSV to a fresh file outside the source tree in the command environment. The destination is replaced. Leave unset to skip per-program collection. Each row reports stage, label, emitted DXIL bytes, translation and creation milliseconds, and success. Replacement-only checks time their own attempt. No shader bytes are written.

Creation totals sum worker time by stage. Process user and kernel seconds include driver threads. Neither measure is elapsed gameplay time. No runtime or cache change. Check pipeline_times_merge_across_workers and the process time query. The application smoke test still needs a controlled offline input during validation.

### Compare translated shader identities

[Patch 36](../patches/DILIH/compat-main/36-offline-dxil-digest.patch) ports the [DILIH #363](https://github.com/RicerBoy/DropItLikeItsHot/pull/363) [offline digest](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/translate.rs). For larp translate --list, set LARP_LIST_DXIL_DIGEST=1 in the command environment to print each program’s FNV-1a 64 digest and byte count. Leave unset to avoid hashing. Use this to identify differences between translations without dumping code. This is a comparison aid and cannot authenticate a shader. No runtime, shader output or cache changes. Test with dxil_digest_uses_fnv1a_64.

### Pipeline use history

[Patch 37](../patches/DILIH/compat-main/37-used-pipeline-history.patch) adds the [DILIH used list](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/created.rs) needed by [#261](https://github.com/RicerBoy/DropItLikeItsHot/pull/261). Main’s drawn-pipelines.txt tracks graphics residency and cannot identify compute dispatches. Keep that list and the separate quad history. Record a base draw or dispatch once on first request under the same history lock. The existing cache writer saves used-pipelines.txt beside the other histories. Each index has independent append and torn-key recovery. This adds a set insertion per new base key, no per-frame scan and no shader or pipeline invalidation. Use an isolated cache to test.

The used_keys_retry_without_rewriting_drawn_history regression exercises a failed write, retry, deduplication, a torn tail and preservation of drawn history. The reader is consumed by the next scheduling patch.

### Optional background compute compilation

[Patch 38](../patches/DILIH/compat-main/38-deferred-compute.patch) ports [DILIH's queue](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1882-L1952) from [uwutaube's proposal and maintainer review](https://github.com/RicerBoy/DropItLikeItsHot/pull/261). Leave LARP_DEFER_UNUSED_COMPUTE unset by default. Set it to 1 in user.env to try compiling compute pipelines absent from earlier runs after foreground jobs, outside the startup count. An empty history or LARP_WARM set to all, off or 0 keeps every compute in the foreground. The background lane uses at most one quarter of the workers, rounded down with a minimum of one. A dispatch promotes pending work. A first encounter can still miss a dispatch, so check the request and drop logs and review rendering before adopting this option. No cache invalidation.

Keep main's shader grouping, worker ownership and both foreground orderings. The queue mutex protects promotion and lane accounting. Compiler loss and normal completion release the same slot. The queue tests cover order, duplicate requests, stale entries and worker limits.

### Graphics warmup selection

[Patch 39](../patches/DILIH/compat-main/39-used-warm.patch) shares the [DILIH warmup policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1344-L1370) between title creation, the catalog reader and deferred compute. LARP_WARM defaults to used. Start with compute plus previously used graphics pipelines. Missing graphics history can move compilation to first draw. Set LARP_WARM=all in user.env to queue every listed base pipeline. Values 0 and off bypass the catalog scan but still allow title creations. No setting changes the shader translation or native blob format.

The reader still returns all catalog entries for disk indexing. Only the scheduling decision changes. The on_demand count identifies entries left out by policy. Retain main's memory-pressure guard for selected graphics objects. A previous use selects a pipeline independently of retention based on drawn history. Tests cover empty versus disabled filtering and mode parsing.

### Quad mask startup selection

[Patch 40](../patches/DILIH/compat-main/40-quad-warm.patch) ports [DILIH's selection and test cases](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1372-L1405). LARP_QUAD_WARM defaults to keys. Among selected pipelines it warms variants previously requested or whose base was used. The targets option also warms requested variants and those sharing the color and depth format set. It can cost substantial startup time and disk space. Only that option holds extra candidate references until the streaming scan ends, so earlier siblings match later keys. Unrequested variants normally need only their native blobs. LARP_QUAD_PREWARM=1 still forces main's eligible variants under its memory guard. No key format changes.

### Prebuild screen passes and bakes

[Patch 41](../patches/DILIH/compat-main/41-menu-premake.patch) ports [nerr-kodachrome's patch 6 via DILIH](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1121-L1162). LARP_MENU_PREMAKE=1 in user.env selects screen passes and bake pipelines even without earlier use. Off by default. Both the catalog scan and title creation use the rule. It excludes compute and quad variants. The premade log field counts pipelines newly marked for retention at the time of the catalog report. This can exchange a first-draw wait for additional startup time and memory. The change affects selection only and keeps the existing draw wait policy and memory guard. No cache format change.

The targeted tests through this patch cover the warm modes, empty use history, quad selection by key and target set, the screen pass classifier and the bake rule. They do not measure actual menu or gameplay time.

### Post-menu creation priority

[Patch 42](../patches/DILIH/compat-main/42-first-draw.patch) ports [DILIH's GIMZZY v3.0.0 scheduling change](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1181-L1216). LARP_FIRST_DRAW=verify or 1 in user.env requests eligible pipelines immediately when the title creates them after startup warmup. Unset by default. This uses the existing requested lane, including promotion of deferred compute. Main's hold flag ends with the startup worker burst, even if input arrived earlier. No new worker pool or cache key. This can help first use but can also compete with draws that already need a pipeline. The usual commit guard applies to retention.

### Bounded menu hold

[Patch 43](../patches/DILIH/compat-main/43-hold-cap.patch) adapts [Nerr 4.0 r5 via DILIH](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1459-L1499). LARP_MENU_HOLD_CAP=1 in user.env lets the menu hold end when the catalog is queued, only 1–16 foreground jobs remain and 90 seconds have passed without a completion. Off by default. This releases input and ends the startup worker burst. It neither cancels compilation nor bypasses the render-phase barrier. The remaining work can still delay entry. Offline LARP_PRELOAD ignores the cap because main exits from the normal drain path. The progress thread checks the timer at its existing cadence. No cache changes.

Tests use simulated time to check both thresholds, catalog completion and timer restart after progress.

### Pipeline progress display

[Patch 44](../patches/DILIH/compat-main/44-hide-pipeline-banner.patch) brings [Vodka #223](https://github.com/skuza-oss/vodka/pull/223) through [DILIH](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1544-L1554). Leave LARP_HIDE_PIPELINE_BANNER unset to see warmup progress. Setting it to 1 in user.env hides only the panel. Logging, input gating, pipeline compilation and cache contents are unchanged. Use the normal input unlock and logs to detect readiness.

### Optional compiler limit after world entry

[Patch 45](../patches/DILIH/compat-main/45-play-compilers.patch) ports [DILIH's third compiler tier](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L2096-L2119). Put LARP_PLAY_COMPILERS=1 through 32 in user.env to limit concurrent worker compiles after the menu hold ends and a presented frame reaches 500 draws. Absent, invalid and zero values disable the cap. The threshold uses the existing draw counter without enabling capture. The limit cannot raise the steady worker count. It does not stop in-flight compiles, affect synchronous title work or change shader and pipeline keys.

[The #3740 reviews](https://github.com/larpcity/larp/pull/3740) and [successor #6390](https://github.com/larpcity/larp/pull/6390) identify the idle-worker race and partial-start risk. Keep main's platform defaults and explicit startup counts. Assign steady roles by successful starts. Track claims under the existing queue mutex when enabled, including workers that crossed the world boundary. Recheck before every pop. A returning, retiring or lost worker releases its slot. No second thread pool. The option may reduce driver contention but can delay a needed compile. Measure both effects on the same build before enabling it by default.

The queue tests simulate a burst over the transition, replacement worker IDs, a background job, and worker loss. They do not induce an actual driver crash.

### Optional table packing

[Patch 46](../patches/DILIH/compat-main/46-atlas-pack.patch) isolates [DILIH's packaging code](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/build.rs#L35-L134) from main's compiler fingerprint and allocator build. The existing locked zlib-rs dependency also packs the two UTF-8 tables for each blob. Without private inputs the build writes empty placeholders. This stage only prepares inputs for later runtime readers.

LARP_ATLAS_DIR is a build-time path, never a launcher setting. Leave it unset for source-only reproduction. A private build specifying a directory requires atlas-effects.txt and atlas-cells.txt. The texture table, general pools and cutscene pipeline list are optional. Removing the variable and rebuilding clears all three embedded outputs. Keep every table, its contents and the resulting private binaries out of Git and public releases. No translation or blob key changes. Test with synthetic input only.

### Warm manifest source coverage

[Patch 47](../patches/DILIH/compat-main/47-register-pipeline-sources.patch) registers the draw refresh cache, the four new scheduling modules and the Atlas codec in [main's source fingerprint](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/tests/pipeline_sources.rs). The manifest can require a new verification pass when those sources change. This does not erase shader translations or native blobs. Add later pipeline modules to the registry in their own patches.

### Cutscene pipeline lists

[Patch 48](../patches/DILIH/compat-main/48-cutscene-pipelines.patch) ports [DILIH's key reader](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/cutscene.rs) and [offline ranking](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/precompile.rs#L269-L276). LARP_CUTSCENE_PIPELINES is on unless set to 0 in user.env. It does nothing without a list. A private cutscene-pipelines.txt in the pipeline cache wins over embedded data. One 32-digit hexadecimal pipeline key per line, optional reason and # comments. Never commit these inputs. The launcher checks the original build before allowing embedded data. An offline precompile has no running executable, so it intersects candidates with the available pipeline catalog.

At runtime listed graphics pipelines can be prepared ahead of first use even without a drawn history. Their residency still respects main's commit guard. The shutdown summary reports first requests where compilation had or had not completed. Offline used-only precompile also ranks these keys and retains main's blob-presence checks. Earlier drawn history remains useful alongside used-pipelines.txt. No shader or blob format change. The extra work can increase startup time and resident memory.

### Nearby pipeline selection

[Patch 49](../patches/DILIH/compat-main/49-atlas-selection.patch) brings the [DILIH Atlas reader](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/chunks/atlas.rs) and [spatial rules](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/chunks.rs) with their arithmetic and table tests. The worker installation is separate. Until it succeeds, selection stays dormant. With the worker active, LARP_CHUNKS=0 disables chunk selection. LARP_CHUNKS_ATLAS defaults to supplementing the learned library. Set it to 0 to skip Atlas or only to skip the learned library. A complete local atlas-effects.txt and atlas-cells.txt pair beside the pipeline blobs takes precedence over embedded tables. No tables ship in this patch.

The selector prioritizes previously used keys and deduplicates them across rings. Vehicle ranges exceed walking ranges to allow more preparation time. This changes the warm source fingerprint without changing native blob formats. No new unsafe operations. Isolated tests covered position decoding, ranges, rescanning, ordering, retention and table precedence. Live scheduling requires validation with the worker.

### Learned pipeline plans

[Patch 50](../patches/DILIH/compat-main/50-learned-pipeline-plan.patch) ports [DILIH's learned library and planning rules](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/chunks.rs) and [re-ask policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/chunks/reask.rs). The planner checks learned keys before Atlas candidates, reuses the existing warm history and caps a plan at 4,000 keys. Eviction protects general and planned keys. Position spread uses unsigned absolute differences so malformed local coordinates cannot overflow the signed subtraction.

The worker and pipeline lifetime hooks follow separately. Without installation the save hook returns immediately. Once active, chunk-pipelines.txt stores cell pairs and chunk-general.txt stores common keys beside the pipeline blobs. LARP_PIPELINES_REASK=1 opts into pruning and waiting for a released pipeline when requested again. The trade-off is a possible wait instead of skipping a draw. Leave unset for the original policy. No new unsafe code or native blob format change. Added the re-ask source to the fingerprint. Isolated tests cover parsing, extreme coordinates, pruning, eviction and prior selection rules. Integration and live timing remain pending.

### Reader lifetime across eviction

[Patch 51](../patches/DILIH/compat-main/51-pipeline-reader-lifetime.patch) adapts [DILIH's replaceable pipeline slot](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make/chunked.rs#L18-L58). A suspended CPU reader can outlive a fixed frame delay. Each reader now retains an Arc across binding and the queue can retire its own reference independently. Existing GPU resource retirement is still required. No new raw pointer or unsafe implementation is involved.

Publishing, reading and detaching acquire a per-pipeline lock. Status probes avoid cloning, while a successful lookup increments the reference count. The lock does not span recording or compilation. Measure that cost in the matched runs. No runtime switch or binary format change. The source fingerprint includes the slot. Tests cover an outstanding reader through eviction and republication, and refusal versus a pending compile. The targeted GPU group passed 77 unit tests and three source checks, with six offline cache tests ignored. Worker integration and GPU validation remain pending.

### Pipeline retirement

[Patch 52](../patches/DILIH/compat-main/52-pipeline-retirement.patch) ports [DILIH's pipeline usage records and idle release](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make/chunked.rs#L378-L639). It preserves the 300-frame hold and host retirement path. The queue state alone cannot distinguish a completed pipeline from a pending or refused compile. Only a successful atomic removal of a resident pipeline under the slot lock can reset its queue state and decrement residency. Readers retain their own references. This avoids the donor's raw pointer and unsafe Send implementation. Name extraction is shared with the usage lists without enabling diagnostic logging.

The worker will supply the policy and counters. This stage introduces no configuration or on-disk data. The pipeline fingerprint covers the added module. Targeted checks cover a competing reader, an unfinished compile, refusal, and oldest-first selection. Full hardware validation is deferred.

### Pipeline worker priority

[Patch 53](../patches/DILIH/compat-main/53-pipeline-worker-priority.patch) adapts [DILIH's foreground and ring scheduling](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1993-L2045) to main's existing worker slots. A draw request outranks both rings. A near job can start below two active speculative jobs, a far job only at zero. Active title requests stop new speculative and deferred compute starts. Listed work and existing compiler caps remain in force. The scheduler tracks worker reservations under the queue lock and releases them at the next pop, exit or compiler loss. Promoted work enters the foreground count once. The warm path keeps the first owned pipeline reference across binding.

No new option, unsafe code or cache format. Source fingerprint changes. The worker side is ready for the producer. The targeted tests cover both priorities, stale entries, worker loss, deferred compute, foreground accounting and upstream compiler limits. The runtime cost of the queue bookkeeping still needs measurement.

### Pipeline lists after updates

[Patch 54](../patches/DILIH/compat-main/54-list-identity.patch) ports [DILIH's list policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/listkey.rs) and [precompile selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/precompile.rs#L255-L281). Keep the default or set LARP_CACHE_LISTS_ON_UPDATE=keep for the existing full approach. With trim, after an identity change the first precompile --if-needed prioritizes used and compute pipelines. The following invocation can complete the rest. Explicit whole precompile stays whole. No list or shader is deleted.

The record uses the same manifest identity as main's offline writer. With trim, a mode-all stamp is trusted only for that identity and blob folder. Catalog completeness, blob checks and offline write failures still gate success. The extra record is written only with trim and a complete list. No added unsafe code. Seven isolated policy tests covered parsing, changed keys and folders, record precedence and reporting. The pipeline source fingerprint includes the policy.

### Speculative pipeline requests

[Patch 55](../patches/DILIH/compat-main/55-ahead-requests.patch) adapts [DILIH's ring producer](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make/chunked.rs#L284-L376) and [warm selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L1094-L1113). Ordinary selected graphics pipelines shift to location-based preparation only after worker installation. Quad selection, cutscene keys, menu premakes and compute work retain their own policies.

A listed key still needs prior use or a complete precompile. With main's manifest enabled, check the scoped entry and blob presence before taking the queue lock. A pipeline warmed in the same session can bypass the lookup. With the manifest disabled, keep DILIH's stamp and history checks. This filters stale candidates without guaranteeing a driver cache hit. Cancellation uses the owned slot from patch 51. No additional runtime switches or unsafe code. Tests cover missing entries, promotions, worker loss, and both list policies. Pipeline fingerprint changes.

### Bounded pipeline handoff

[Patch 56](../patches/DILIH/compat-main/56-bounded-handover.patch) connects [DILIH's plan and eviction budget](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/chunks.rs#L1443-L1539) to the queue. LARP_CHUNKS_MAX defaults to 8,000 outstanding keys. Each pass admits at most 1,000. Camera requests cannot evict the player’s plan. No additional unsafe code or changed blob format.

The single planner checks the cache before acquiring the lock shared with first draws. Submission rechecks draw ownership under the queue lock before charging the budget. A unit test exercises the state after a first request or re-ask arrives during the lookup. Sorting the eviction candidates still holds the budget lock. Validate the cost in gameplay before making a performance claim.

### Pipeline usage and pressure

[Patch 57](../patches/DILIH/compat-main/57-pipeline-pressure.patch) carries [DILIH usage tracking](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make/chunked.rs#L89-L197), pressure and cap policies and their unit tests. The planner must start before counting or release can run. LARP_CHUNKS_ACTIVE=1 enables research lists. LARP_CHUNKS_RELEASE=0 disables distance-based release. LARP_PIPELINES_CAP defaults off. LARP_PIPELINES_RELEASE defaults to pressure, accepts always or off and checks five minutes of inactivity. With LARP_MEM_WATCH=0 automatic pressure relief is disabled.

The planner uses upstream host counters and the existing physical RAM query. This samples on the planner's schedule until the memory watch is integrated. Draws keep main's wait budget and workers keep their CPU assignment. Eviction can increase later waits. Check repeated requests under load and the manifest source tests in validation. No new cache format.

### Camera and player position

[Patch 58](../patches/DILIH/compat-main/58-camera-places.patch) brings the [camera tracker and its tests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/place/camera.rs) and the donor's player position hook for the same executable identity. LARP_CAMERA_PLACES defaults on once the planner requests it. Set it to 0 to disable the camera path. The existing upscaler dispatch supplies the camera even with frame generation off. With generation on, both consumers share one read. Cinematic first requests are counted. Texture budget consumers and cinematic list persistence are separate integrations. No pipeline format change.

### Runtime planner

[Patch 59](../patches/DILIH/compat-main/59-chunks-worker.patch) connects [DILIH's position worker](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/chunks.rs#L975-L1329) before the title starts. LARP_CHUNKS defaults on for a known executable. Unknown hooks or unavailable compiler workers leave normal demand loading in place. The planner checks position every 250 ms on a below-normal thread. It saves the last position and learned keys beside the pipeline blobs. LARP_CHUNKS_PROBE=1 writes raw diagnostic words to chunk-probe.csv. Keep this private and off in normal use.

Position reads use fixed byte arrays, checked addition and complete reads. The stored hint must be three finite, bounded coordinates. Targeted tests cover malformed hints, missing pointers and offset overflow. The periodic report counts unready primary pipeline requests separately from actual dropped draws. No change to the cache format. Check planner startup, warm loading, camera transitions and release stalls during validation.

### Cinematic pipeline history

[Patch 60](../patches/DILIH/compat-main/60-cinematic-history.patch) saves [DILIH cinematic keys](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/created.rs#L207-L212) to cinematic-pipelines.txt beside the other histories. Only first base graphics requests during a detected cinematic qualify. No additional switch. The separate history uses the existing torn-tail recovery and keeps the previous warm, drawn and quad formats. The test simulates an unwritable history followed by a torn tail and checks that retry leaves the other lists intact. File operations stay off the draw path.

### Texture residency by place

[Patch 61](../patches/DILIH/compat-main/61-texture-places.patch) ports [DILIH texture ranking](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/texplaces/v2.rs) and [eviction selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/mips.rs#L1832-L1934) to the existing kept texture store. LARP_MIDLAYER_BUDGET defaults to atlas. The position worker copies kept names and age samples under the lock, then ranks outside it. A trim consumes the ranking only for the same name and tick, with oldest first as fallback. The upstream second-chance guard still owns reinsertion and retirement accounting. Both the ceiling and pressure paths use this selection.

Use 0 for oldest first without learning, age for oldest first with statistics, hybrid for a bounded oldest window, or place for full synchronous ranking. LARP_TEX_LINKS=1 records texture requests. Keep local learned data and logs private. Optional Atlas tables use the existing build packer. No shader format change. Validate stale rankings, second chances, the no-budget path and frame-time cost of snapshots and eviction. The position worker can also serve texture users when pipeline planning is off.

### Kept texture ceiling

[Patch 62](../patches/DILIH/compat-main/62-texture-ceiling.patch) ports the [adaptive ceiling and tests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/mips.rs#L2015-L2237). The automatic floor is one twenty-fourth of the target, clamped to 128 MiB through 1 GiB. LARP_MIDLAYER_CAP defaults on and lets the store grow into spare room up to one twelfth of the target, capped at 1 GiB. Zero disables that growth. Both paths keep the upstream pressure trim and second-chance accounting.

A number in LARP_KEPT_MAX_MB takes precedence over the LARP_KEPT_MIPS_MB alias and a positive LARP_MIDLAYER_KEEP. Explicit zero retains nothing. LARP_KEPT_AUTO_CAP=0 disables the automatic ceiling with a known budget unless the cap is explicitly auto. Without a reported budget only an explicit number keeps textures. These options are read at startup or first use. The settings adapter follows separately. No persistent cache format change. Validate pressure and committed memory alongside frame times.

### Texture cache options

[Patch 63](../patches/DILIH/compat-main/63-texture-settings.patch) connects the [two DILIH Picture settings](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-game/src/settings.rs#L1494-L1513) to the ceiling. Both take effect at the next start. Leave kept_textures at default for adaptive sizing or choose 2, 4, 8 or 16 GB. kept_auto_cap defaults on. A manual ceiling still wins with automatic sizing off.

Use user.env for launch overrides. LARP_KEPT_MAX_MB accepts auto, a whole MiB count or the same four menu choices. LARP_KEPT_AUTO_CAP accepts the upstream boolean spellings. The menu and first trim share numeric parsing. Includes override tests and both labels and help entries in every catalogue. No cache invalidation or change to installed settings.

### Optional texture heap selection

[Patch 64](../patches/DILIH/compat-main/64-heap-selection.patch) ports the GIMZZY options from [DILIH's allocator shim](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/d3d12ma/shim.cpp) and [kept heap plan](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/mips.rs#L1970-L2013). Both options default off. LARP_TEXHEAP_PACK=1 requests best fit. LARP_KEPT_BY_HEAP=1 tracks bytes per heap so pressure can empty sparsely used heaps first. The ordinary ceiling still uses the texture ranking.

Both upstream attachment paths transfer the allocator reference once. The optional wrapper accounts until final release. If tracking cannot allocate the wrapper, the resource retains the allocation directly. Preserve Intel spare policy and second chances. Check the heap plan and removal tests, native attachment lifetime, allocator errors and pressure behavior during validation. No shader format change.

### Texture allocation queries

[Patch 65](../patches/DILIH/compat-main/65-texture-requirements.patch) ports [DILIH's allocation options](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/d3d12ma/shim.cpp#L232-L320), credited there to LarpCeption f23fa82 and NoxVI. LARP_TEXHEAP_FAST is off by default. Set cache to retain 128 allocation queries per thread, late to check the budget only on a pooled allocation miss, or 1 for both. A cache hit requires matching allocator and descriptor fields. Upstream's allocation_info wrapper handles the Windows GNU return convention. Failed queries are never cached.

The callback runs after the allocator returns. As in the donor, an over-target allocation can still proceed to satisfy a required texture and is counted. The separate allocation-only entry point retains its existing budget argument. The cache lives in memory, with no persistent shader impact. Validate switch parsing and run the ignored hardware test late_budget_is_only_asked_when_a_new_heap_is_needed explicitly. Check the 4 KiB fallback and both attachment paths with native validation.

### Launch guards and budget floor

[Patch 66](../patches/DILIH/compat-main/66-launch-guards.patch) imports [DILIH's settings guards and tests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-core/src/sense.rs). Apply its process-local exclusions before the live switch reader starts. This includes LARP_CVV, an upstream opt-in. LARP_DEV=1 permits the guarded experiments and logs the override. No configuration file is rewritten.

Run budgets below 1536 MiB are raised before Safe Mode and menu processing. Keep upstream CLI bounds checking. Validate sense tests, startup order, CLI rejection and the subsequent Safe Mode overrides. No shader format change. Excluded overrides can change the selected runtime paths.

### Card memory bounds

[Patch 67](../patches/DILIH/compat-main/67-card-bounds.patch) brings [DILIH's independent bounds](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cardmem.rs#L96-L356) to upstream's existing adapter query, room publication, pressure and empty-heap policy. The lowest active bound wins. Keep the launch budget, player percentage and watch hold independent. Use the initialized host only. Warn once about an excessive launch budget. The percentage menu, simulated Pascal profile and memory watch are separate integrations.

LARP_VRAM_BUDGET_MB can lower the launch budget for testing, with a 1536 MiB floor and overflow protection. LARP_CARD_RESERVE_MB (GIMZZY) accepts 1–4096 MiB. Both default unset. DILIH leaves a sixteenth of the budget or 256 MiB, whichever is larger, as margin. This can make texture thinning start earlier. Check the bound, reserve, small-card, spare ceiling, mip and pager tests during validation. No persistent shader change.

### Live video memory limit

[Patch 68](../patches/DILIH/compat-main/68-video-memory-setting.patch) connects [DILIH's larp-frontier setting](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-game/src/settings.rs#L1484-L1493) to the budget bounds. Picture > Video memory limit defaults to off. LARP_CARD_BUDGET_PERCENT accepts off, 0 or 50–90 with an optional percent sign. The F10 choices use five-point steps. A lower system, launch or watch budget continues to apply. This affects the layer's texture and pool decisions at the next budget sample.

Check the settings parser and all locale catalogues. Exercise both live changes and environment precedence during validation. No persistent shader impact.

### Card pressure and deferred room requests

[Patch 69](../patches/DILIH/compat-main/69-card-pressure.patch) ports [DILIH's budget samples](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cardmem.rs#L677-L737) and [room requests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cardmem.rs#L825-L858). Publish advisory counters in sample order under the existing look lock without a second driver query. Retain upstream empty-heap handling outside that lock. Relaxed reads are hints only. Do not use them as an allocation guarantee.

The mip trim consumes at most 512 MiB of additional requests per interval, with saturating arithmetic. No new launch override here. The placed-heap producer follows separately. Validate target crossings, overflow, one-shot consumption, and cache limits. No shader change.

### Empty texture heaps

[Patch 70](../patches/DILIH/compat-main/70-texture-pool-spares.patch) adapts [DILIH's native pool policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/d3d12ma/D3D12MemAlloc.cpp#L8871-L8898). Intel retains upstream's shared oldest-first ceiling for late reads. Other texture pools start with two spares and may keep up to 64 each while use remains at or below both the target and 85% of budget. These limits allocate nothing up front but can increase retained VRAM. Unrelated pools keep upstream behavior.

An early look retries after allocator publication. Only limit changes try to serialize updates. The native pool detaches empty blocks under lock and releases them outside it. Validate thresholds, Intel release order and the ignored hardware test a_pool_reuses_empty_heaps_and_releases_only_the_excess. No new setting or persistent shader change.

### Texture retention after a burst

[Patch 71](../patches/DILIH/compat-main/71-after-burst.patch) integrates [DILIH's burst state machine and tests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cardmem.rs#L457-L675). LARP_SPIKE_GIVE_BACK=1 opts in. After a spike settles under budget for ten seconds, hold non-Intel texture pools at two spares each for up to a minute. A new burst can restart the cycle. Intel keeps the upstream ceiling. Placed heaps and idle chunks consume the hold separately.

Count the bytes released by the native pool limit change, avoiding an estimate across pools. This is allocator accounting, not an OS residency measurement. Run both burst tests and the native per-pool test, including the returned byte count. No persistent shader change.

### Concurrent card placement

[Patch 72](../patches/DILIH/compat-main/72-counted-placement.patch) ports [DILIH's atomic copy admission](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cardmem.rs#L929-L944), credited to LarpCeption f23fa82 and NoxVI. LARP_PLACE_ATOMIC=1 combines the per-sample allowance check and count. The default remains off. This limits concurrent placements within one sampling interval. It does not reserve memory across samples or control separate heap creation.

Reject integer overflow on this path. Run concurrent_placements_cannot_claim_the_same_room with its isolated counter. The optional RR/FG reserve depends on the later RR integration. No persistent shader change.

### Placed-buffer heap layout

[Patch 73](../patches/DILIH/compat-main/73-placed-heap-layout.patch) brings [DILIH's selection and size-aware descriptors](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heaps.rs#L295-L331) to the upstream free-range representation. Count actual size on creation, release and the empty check. Keep [#4620 retry epochs](https://github.com/larpcity/larp/pull/4620), [#5997 test serialization](https://github.com/larpcity/larp/pull/5997) and existing placement eligibility. This preparation alone keeps first fit within the fullest eligible heap.

Validate best-fit ties, short heaps, free-range merging, cooldown reuse and stale creation completions. No new switch or shader change.

### End-of-run counters

[Patch 74](../patches/DILIH/compat-main/74-exit-summaries.patch) ports [DILIH's cnf-extras callback registration](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/stall.rs#L295-L334). Register once before the stall observer checks its timeout. Warn if CRT registration fails. Copy the callback list before invocation so consumers do not run with its lock held. Abnormal termination can skip summaries.

Check the normal process exit and disabled observer paths on Windows. No new switch or shader impact.

### Placed-buffer worker and pressure response

[Patch 75](../patches/DILIH/compat-main/75-placed-heap-worker.patch) integrates [DILIH's worker, counters and pressure rules](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heaps.rs#L590-L1662) with upstream's retry epochs. LARP_HEAP_AHEAD defaults to 1. Use report to measure on-demand creation or 0 to disable ahead allocation and timing. The worker can still sweep under pressure. LARP_HEAP_AHEAD_UPLOAD_HEAPS defaults to 4 (0–64) and LARP_HEAP_AHEAD_UPLOAD_MB to 1024 (256–8192). The bound controls prefetch and retention. Required allocations may exceed it.

LARP_HEAPS_GIVE_BACK defaults on. Use 0 for first fit within the fullest heap and no pressure-driven spare sweep. LARP_HEAPS_FREE_RANGES=1 shortens the hold for unused mapped chunks under pressure. LARP_HEAPS_BUDGET=1 requests cache room and uses 32 MiB card heaps on a miss past the target. Both default off. Only unreferenced chunks qualify and queue retirement stays upstream's. LARP_SPIKE_GIVE_BACK also triggers a sweep after a burst.

Recheck room after acquiring the creation turn. Only demand may claim a cooldown retry. Failed speculative calls defer another attempt without disabling demand. Check actual upload bytes under lock before prefetching. No driver creation inside the pool lock. Run the heaps, sparse and shadow tests, and verify counters under contention and device memory pressure. Check startup memory and worker wait times during matched runs. No persistent shader change.

### Memory monitor inputs and notices

[Patch 76](../patches/DILIH/compat-main/76-watch-inputs.patch) adapts the [DILIH overlay notice token](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/overlay.rs#L195-L209), nonblocking mip-cache sample and pipeline totals. Hold the top slot through the identity check and removal to avoid clearing a newer panel. The visibility lock never acquires the panel lock. A busy mip store returns no sample.

Check progress replacement during a notice and totals with empty and busy caches. No new switch or shader change.

### Process allocation accounting

[Patch 77](../patches/DILIH/compat-main/77-allocation-accounting.patch) adapts [DILIH's sharded heap counter](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapcount.rs) to wrap upstream mimalloc in the normal executable. Leave the separate diagnostics allocator in place. Follow [upstream realloc ordering](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/copystat.rs#L515-L531) to protect against immediate reuse of the old address. A failed resize restores the original tracking entry.

The numbers cover Rust global allocations, including calls made on behalf of the title. They exclude independent native and GPU allocations. The normal build pays for atomic counters and stack capture from 16 MiB. Check the failed-resize test and allocator selection in normal and diagnostics builds. No new switch or shader change.

### Memory watch

[Patch 78](../patches/DILIH/compat-main/78-memory-watch.patch) ports [DILIH's memory monitor](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/memwatch.rs), its tests and summary callback. LARP_MEM_WATCH=0 disables the minute sampler. LARP_MEM_WATCH_WARN_MB_MIN defaults to 20 over a 30-minute window. LARP_MEM_TRIM_PCT defaults to 100, with zero disabling trimming. LARP_SMALL_CARD_TRIM=1 selects 93 percent on small cards, or set 90–95 explicitly. An explicit trim percentage wins.

The pipeline planner now uses the monitor's last sample. Upstream's existing descriptor spare-page trim is exposed to the monitor. Crash summaries read the cached pipeline switches without initializing them. The host must already exist. Check the disabled path, pressure hysteresis, low-memory notices and restoration, summary and descriptor tests. A missing sampler disables sample-driven release. No shader format change.

### Descriptor trimming in release builds

[Patch 79](../patches/DILIH/compat-main/79-release-spare-count.patch) exposes the existing [page count](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/descriptor/entries.rs) to the memory watch trim from patch 78 even when diagnostics are disabled. Keep the larger inspection helpers gated. Check a normal release build and the descriptor spare-page tests. No new switches or cache changes.

### Allocation totals with diagnostics

[Patch 80](../patches/DILIH/compat-main/80-watch-diagnostic-allocations.patch) reads the [existing diagnostics allocator](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/copystat.rs) for the memory watch. Only one allocator is active in the binary. The watch also handles a diagnostics-enabled GPU crate paired with the ordinary executable. The existing snapshot test now checks that only bytes contribute to this total. Verify both configurations during validation. No new allocator hooks, switches or cache changes.

### View table accounting

[Patch 81](../patches/DILIH/compat-main/81-view-counters.patch) ports [DILIH descriptor counters](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor/entries.rs) to upstream's existing generation checks and second-chance queue. Count releases, second chances, page turnover and placed views that require a table lookup. A busy table yields a missing sample. Include upstream's reuse bitmap in the memory estimate. The counters use relaxed atomic increments on the tracked events. Check the spare-page test and ownerless generation tests. No new switches, eviction changes or shader cache impact.

Upstream already implements the first-submission-per-frame mip trim and tests the locked recheck under concurrent submission. Keep that implementation without introducing another setting for it.

### Placed view activity

[Patch 82](../patches/DILIH/compat-main/82-shape-usage.patch) records the last two samples of [DILIH placed view activity](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor.rs). A pair of bitmaps replaces the wrapping minute stamp. Only the memory sampler allocates them (1 MiB total). A disabled sampler leaves one initialization check per lookup. Counts are approximate at interval boundaries. Check repeated lookups, adjacent words and expiration beyond 255 samples. No shader or cache change.

### Optional memory breakdown

[Patch 83](../patches/DILIH/compat-main/83-memory-line.patch) adds the sampler and tests from [DILIH memline](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/memline.rs). The driver cache thread calls it only with LARP_MEMORY_LINE=1. Keep it off during pacing benchmarks because it walks the address space. Sample the default process heap only. Other heaps may disappear between enumeration and use, so their private bytes stay in the remainder. Allocation totals overlap the address-space categories. Missing descriptor snapshots are labelled. Validate the classification, private commit, formatting and allocation tests. No cache changes.

### Driver cache working set

[Patch 84](../patches/DILIH/compat-main/84-driver-cache-worker.patch) connects [DILIH's cache worker](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/drivercache.rs) and [indexed walk](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cpuports.rs) to the existing one-second meter. By default it checks five times, 60 seconds apart. LARP_DRIVER_CACHE_TRIM sets seconds between checks (0 disables trimming). LARP_DRIVER_CACHE_QUIET defaults on and delays first attempts until warm-up ends at the menu or 120 seconds in world. LARP_DRIVER_CACHE_PRESSURE_MB sets an optional available-memory threshold for repeats (0 disabled). LARP_DRIVERCACHE_INDEX=1 opts into the indexed scan. LARP_MEMORY_LINE=1 keeps sampling beyond five checks, every 60 seconds when trimming is disabled.

Only Windows mappings under NVIDIA/DXCache are targeted. A custom path missing that directory pair does not match. Recheck the mapped name and allocation boundary before each 64 MiB piece. This reduces the stale address window without guaranteeing the driver keeps a mapping alive. A trim request can fail or cause subsequent page faults. No files are removed and there is no shader cache invalidation. Run the path, quiet period, pressure, stale mapping, indexed-walk and private mapping residency tests on Windows.

### GPU wait and barrier accounting

[Patch 85](../patches/DILIH/compat-main/85-drain-accounting.patch) adapts [DILIH's drain counter and tests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/drains.rs) to upstream host submissions, including relay fetch waits. The host list carries counters even when disabled. LARP_DRAIN_COUNT=1 enables 30-second summaries. LARP_BARRIER_NEED=1 and LARP_BARRIER_TAGS=1 require that counter. Set LARP_BARRIER_TAGS_FILE to a writable TSV path for the latter. The related tables are snapshots, overwritten at each interval. Keep tags off for scored comparisons because they add locking.

The address of a memory wait alone cannot establish its producer queue. Such matches are marked address_only and never promoted to cross-queue dependencies. Preserve upstream fence and queue behavior. Check list boundaries, cross-queue producer attribution, range tracking and tag output. No change to the pipeline cache.

### Command list observations

[Patch 86](../patches/DILIH/compat-main/86-command-list-tags.patch) connects the [DILIH list hooks](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/list.rs) to upstream's legacy barriers, copies, resolves, clears and value operations. Both widths of value writes pass through the same helper. Timestamp writes are excluded. The observations mark title requests and cannot prove GPU completion. Check enablement in both build modes and verify unchanged copy and fence tests. No additional switches or cache changes.

### Bound resources and work counts

[Patch 87](../patches/DILIH/compat-main/87-draw-drains.patch) connects [DILIH bound-resource observations](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/draw/drainsbind.rs) to the upstream draw paths. Count actual root changes inside the existing bind callback, successful draws and dispatches, and one indirect command even when split into parts. Check table alignment and bounds before reading diagnostic descriptors. Resource tracking requires the optional barrier tags or need sets from patch 85. Verify the root reuse, indirect, mesh and descriptor tests. No shader cache changes.

### Barrier scopes and targets

[Patch 88](../patches/DILIH/compat-main/88-barrier-map.patch) connects [DILIH barrier classification](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers/drainmap.rs) after upstream widening, access correction and coalescing. Label structure copies separately. The optional map samples streamed identities without waiting for the mip store. A texture description can represent several allocations. Count an unresolved buffer once and treat its dependency as unknown. The verdict is diagnostic and never removes an ordering constraint. Run the new missing-resource tests plus the upstream scope and structure copy tests. Uses patch 85 controls and leaves caches unchanged.

### Texture barrier refinement

[Patch 89](../patches/DILIH/compat-main/89-deep-texture-barriers.patch) adapts [DILIH Deep](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers/deep.rs), credited there to Atlas Loom C46/C51A/C51B after VIKit d50d6df8. LARP_DEEP_BARRIERS defaults on. It removes eligible read-only same-layout entries and narrows render target and depth write scopes after title state tracking. Preserve split barriers and skip batches with indexed zero or copy plans. Global and dispatch helpers are for the subsequent Loom integration. No shader cache change. Run the coverage, split, indexed plan and upstream hardware scope tests, then inspect captures for missing or stale rendering.

### Indirect argument ordering

[Patch 90](../patches/DILIH/compat-main/90-indirect-wait.patch) adapts [DILIH clampwait](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers/clampwait.rs). LARP_NARROW_INDIRECT defaults on and orders the clamp and diagnostic check immediately before they read the record. Off restores widening title barriers. LARP_CLAMP_WAIT_NARROW optionally restricts producer scopes. LARP_SYNC_AFTER_COPY is reserved for the buffered barrier integration. Preserve the post-clamp fetch wait and aggregate both waits in diagnostics. Run the clamp scope, widened read and indirect execution tests in both modes. No shader cache change.

### Per-list barrier state

[Patch 91](../patches/DILIH/compat-main/91-loom-state.patch) adapts [DILIH Loom and RT state](https://github.com/RicerBoy/DropItLikeItsHot/tree/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers) for both HostList constructors, close and reuse. HostList::stated retains the named textures until reset. Use both source and destination scope coverage for deferred waits, including COMMON. Summary counters follow the enabled info level. Subsequent patches connect command boundaries before allowing any waits to be held. LARP_COMPUTE_CHAIN_TEX, LARP_SYNC_AFTER_COMPUTE and LARP_RT_PARALLEL_BUILDS default on, LARP_COMPUTE_CHAIN and LARP_BARRIER_COALESCE default off. No shader cache change. Run Loom, deferred COMMON, RT range and list reuse tests.

### Command boundaries for buffered waits

[Patch 92](../patches/DILIH/compat-main/92-loom-boundaries.patch) follows the [DILIH command list hooks](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/list.rs). Keep both direct compute entry points distinct from mesh and indirect work. Cover this base's query segment handover before list cuts, copyback into blocks, DLSS and FSR. Only RT recording may keep compatible build waits pending. No new switch or cache impact. Check list splits with active queries, copies, indirect draws and upscaler transitions in the GPU suite.

### Buffered title barriers

[Patch 93](../patches/DILIH/compat-main/93-loom-buffering.patch) enables [DILIH title barrier batching](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers.rs) after the list hooks. Preserve immediate legacy transitions, depth twins, split barriers, indexed clears and copies. Flush before explicit waits. LARP_SYNC_AFTER_COPY optionally treats the clamp as a dispatch. No shader cache change. Run immediate-path, layout and deferred wait tests and inspect direct and compute queues for ordering errors during validation.

### Buffer copy scopes

[Patch 94](../patches/DILIH/compat-main/94-scoped-buffer-copies.patch) adapts [DILIH's scoped buffer waits](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers.rs), credited there to DelusionFix 1.5.2 via CNF. LARP_SCOPED_COPY_BARRIER defaults off. With it on, include RT stages only when initialized, without triggering setup. Keep texture and acceleration structure copies on their existing paths. Flush the title barrier helper before hardware tests issue raw commands. No shader cache change. Check both RT states, fallback scopes and the copyback hardware suite.

### Ray-tracing build order

[Patch 95](../patches/DILIH/compat-main/95-rt-build-order.patch) wires [DILIH build synchronization](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs) to the per-list RT state. LARP_RT_ENHANCED_BARRIERS and LARP_RT_POST_BUILD_SYNC default on. LARP_RT_PARALLEL_BUILDS requires the former. A single level with disjoint scratch and destination ranges can overlap. Mixed batches, GPU size copies, intersecting ranges and structure copies settle prior work. Preserve per-batch checks, cross-queue tracking, mapped size slots and the existing driver workaround. No cache change. Run level, range, post-build, structure-copy and hardware tests. Check direct and compute queues for flicker, missing reflections and device faults.

### Consecutive card buffer copies

[Patch 96](../patches/DILIH/compat-main/96-batch-owned-copies.patch) adapts [DILIH Atlas C56](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers/copybatch.rs). LARP_COPY_BATCH_BARRIERS defaults off and requires Loom buffering. Only a lone held wait from copy_owned can join the next buffer copy after any needed intermediate allocation succeeds. Texture copies, structure copies, pass recording and diagnostic builds keep individual waits because these paths can issue intervening GPU work. No shader cache change. Exercise lone, deferred and intervening waits plus same-buffer and mixed-copy hardware cases.

### Ray-tracing barrier selection

[Patch 97](../patches/DILIH/compat-main/97-rt-barrier-selection.patch) ports [DILIH's RT barrier controls](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs). LARP_RT_FEWER_BARRIERS and LARP_RT_NARROW_BARRIERS default off. The default global UAV waits on structure copies and instance outputs may reduce top-level overlap versus upstream. Narrow mode tracks legacy output resources including title scratch, with no extra scratch references on the default path. Retain dedicated structure copy waits. Omit a pre-build wait only with a covering global wait and no bottom levels or position writes. Test coverage decisions, legacy and enhanced builds, compaction and mixed levels. No cache change.

### Global barrier coverage

[Patch 98](../patches/DILIH/compat-main/98-common-coverage.patch) uses [DILIH's COMMON access limits](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers.rs) for immediate and buffered barriers. Keep upstream automatic global coalescing instead of adding a second opt-in pass. A full common-layout wait must preserve separate render, depth, resolve and ray-tracing structure edges in either order. Keep split and no-access entries exact. No new setting or shader cache change. Run coalescing, deferred coverage and enhanced barrier hardware tests.

### Legacy texture transitions

[Patch 99](../patches/DILIH/compat-main/99-legacy-transitions.patch) adapts [DILIH's transition runs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/barriers.rs) from [LarpCity #2112](https://github.com/larpcity/larp/pull/2112). LARP_BATCH_TRANSITIONS defaults off. Batch distinct textures within a single legacy call only. Split at repeated title handles, shared host textures, depth twins or the record limit. Flush each run before legacy commands. No cache change. Validate the four run-partition tests and the hardware paths for twin copies, FSR and aliasing.

### Submission retirement budget

[Patch 100](../patches/DILIH/compat-main/100-submit-retirement.patch) adapts [DILIH's submission retirement budget](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/trims.rs). Wave 16 by uwutaube (DILIH #272). LARP_SUBMIT_TRIMS defaults off. Raise the byte limit from 64 to 256 MiB and the channel to 256 batches when enabled. Preserve upstream limits of 4096 entries and 64 unknown-sized entries. Return allocator leases outside the lock and prepare aligned texture scratch. Exercise the budget tests in both modes. No shader or pipeline cache change.

### Texture staging arenas

[Patch 101](../patches/DILIH/compat-main/101-texture-staging.patch) adapts [DILIH's texture staging arenas](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/staging.rs). DILIH #272 uses 32 MiB arenas for pieces up to 16 MiB under LARP_SUBMIT_TRIMS=1. Defaults remain 16 and 4 MiB. Keep the resource-relative 512-byte offset and fall back to dedicated uploads. Check both size boundaries and mixed descriptor and texture writes. No shader or pipeline cache change.

### Relay priority

[Patch 102](../patches/DILIH/compat-main/102-relay-priority.patch) adapts [DILIH's relay priority](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/perf_flags.rs). LARP_RELAY_PRIORITY=1 requests above-normal priority on Windows for the flight worker and frame generation pacer only. Default off. Verify thread placement and CPU contention separately. No shader or pipeline cache change.

### Low address guard

[Patch 103](../patches/DILIH/compat-main/103-rt-null-guard.patch) adapts [DILIH's low address guard](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs). From LarpCeption c884a22. LARP_RT_NULL_GUARD=1 rejects RT and BVH structure addresses below 64 KiB. Off by default. Test zero, field offsets and the 64 KiB boundary. No shader or pipeline cache change.

### RT update size queries

[Patch 104](../patches/DILIH/compat-main/104-rt-update-size.patch) adapts [DILIH's rt update size queries](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs). Vodka 0.2.2 inspired the live LARP_RT_UPDATE_NO_SIZE switch. Leave off pending GPU validation. Only confirmed in-place updates without explicit queries can skip reporting size. A larger compacted size may otherwise go undetected. Test explicit queries, rebuilds and switch registration. No shader or pipeline cache change.

### RT build preferences

[Patch 105](../patches/DILIH/compat-main/105-rt-fast-trace.patch) adapts [DILIH's rt build preferences](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs). LARP_RT_FAST_TRACE defaults to 0. Modes 1 and 2 prefer traversal on selected or all builds. Modes 3 and 4 favor faster builds for some or all structures and require LARP_DEV=1 due to reflection artifacts. Test numeric aliases, update flags and mode gates. No shader or pipeline cache change.

### Open buffer upload suppression

[Patch 106](../patches/DILIH/compat-main/106-open-send-once.patch) adapts [DILIH's open buffer upload suppression](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/opensend.rs). LARP_OPEN_SEND_ONCE=1 skips an upload after all overlapping closes queued their writes. Default off. Preserve existing per-submission deduplication and fall back on reopen or incomplete sends. Test concurrent close ordering and fallback. No shader or pipeline cache change.

### Changed page uploads

[Patch 107](../patches/DILIH/compat-main/107-changed-pages.patch) adapts [DILIH's changed page uploads](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/shadow/pagesend.rs). LARP_PAGE_SENDS defaults off. Seed from a full send and use changed ranges for eligible CPU-written objects. Diagnostics, direct mappings, unreadable sources or changes of at least 75% use the existing whole path. Page fingerprints add CPU and memory cost and a collision risk. Test partial copies, shared arena lifetime, alignment and fallback. No shader or pipeline cache change.

### Release batches

[Patch 108](../patches/DILIH/compat-main/108-release-batches.patch) adapts [DILIH's release batches](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/trims.rs). DILIH #272 uses LARP_SUBMIT_TRIMS=1 to group release-only objects. Charge each item and keep sparse mappings, descriptor callbacks and leases on the ordered path. Check accounting under pressure and fence lifetime with partial uploads. No shader or pipeline cache change.

### Upload counters

[Patch 109](../patches/DILIH/compat-main/109-upload-counters.patch) adapts [DILIH's upload counters](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/opensend.rs). Report duplicate and already queued use counts separately from bytes actually uploaded by changed pages. Report every five seconds only for the corresponding enabled option. Compare counts against a known mixed write sequence. Retain upstream aggregate reporting. No shader or pipeline cache change.

### Bottom-level refits

[Patch 110](../patches/DILIH/compat-main/110-rt-refit.patch) adapts [DILIH's bottom-level refits](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rtbuilds.rs). LARP_RT_REFIT defaults off. Require compatible build flags, shape, packing and scratch. Reused index addresses must still identify the same contents. Retain command order for timing as scratch and destinations may be reused. Test changed shapes, flags, refit count and destination reuse. No shader or pipeline cache change.

### Top-level instance batching

[Patch 111](../patches/DILIH/compat-main/111-rt-top-batch.patch) adapts [DILIH's top-level instance batching](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs). LARP_RT_TOP_BATCH defaults off. Share one table upload only while the same Live allocation remains current in a call. Restart the barrier group for a repeated instance array. Test repeated and distinct arrays and invalidation on a bottom-level change. No shader or pipeline cache change.

### RT tracking cost

[Patch 112](../patches/DILIH/compat-main/112-rt-tracking-cost.patch) adapts [DILIH's rt tracking cost](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rtbuilds.rs). Local adaptation. Keep per-kind counts, signatures and reports for either RT experiment, diagnostics, Tracy or card timing. Ordinary runs omit the five-second RT report and its tracking work. Check each activation path and the default-off case. No shader or pipeline cache change.

### Deferred list translation

[Patch 113](../patches/DILIH/compat-main/113-deferred-lists.patch) adapts [DILIH's deferred list translation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/list/thin.rs). LARP_DEFER_LISTS defaults off. Use 1 for workers or auto to compare translation paths. LARP_DEFER_LISTS_THREADS overrides the worker count, with LARP_THIN_THREADS as a fallback. Preserve PIX calls and global table serialization. Wait for translated lists before submission in original order. Check adaptation, both queues, list abandonment, table rewrites and DLSS dispatch mapping. VRS slots require the later VRS extension. No shader or pipeline cache change.

### Pipeline writer queue

[Patch 114](../patches/DILIH/compat-main/114-blob-writer-cap.patch) adapts [DILIH's pipeline writer queue](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/blobs.rs). From LARP Frontier RC1 via DelusionFix and CNF. LARP_BLOB_QUEUE_MB defaults to uncapped. Set 1 for 128 MiB or a larger value for that many MiB. Gameplay can skip persistence at capacity. Offline precompile waits outside the pending lock. Charge one oversized entry alone and release reservations on disconnect. Test saturation, overflow and offline completion. Editing pipeline sources refreshes the warm manifest. Existing native blobs and translated shader identities stay valid.

### Variable rate shading

[Patch 115](../patches/DILIH/compat-main/115-vrs.patch) adapts [DILIH's variable rate shading](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/vrs.rs). LARP_VRS and LARP_VRS_CACHE default off. Require Tier 2 direct lists and tracked image layout. Keep downsample outputs and descriptor slots leased until all users release them. This can use more VRAM than the original rotating pool. Check concurrent recordings, invalidation on writes, replay and unsupported hardware. No shader or pipeline cache change.

### Deferred shading rate commands

[Patch 116](../patches/DILIH/compat-main/116-deferred-vrs.patch) adapts [DILIH's deferred shading rate commands](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/list/thin.rs). Route slots 124 and 125 through the same shading-rate handlers as synchronous lists. Copy optional combiners into recorded storage before returning. Test both null and supplied combiners and image rebinding after a list cut. No shader or pipeline cache change.

### Held submission merging

[Patch 117](../patches/DILIH/compat-main/117-held-merge.patch) adapts [DILIH's held submission merging](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/queue.rs). LARP_SUBMIT_MERGE=1 combines adjacent held parts across confirmed memory waits only. Set 0 to report only. Leave unset for neither. Keep both queue fences and original list order. Stop at signals, queue waits, PIX events, unreadable memory, aside work and forced drains. Exercise the merge and fence tests with both queue paths. No shader or pipeline cache change.

### Pipeline compiler guard

[Patch 118](../patches/DILIH/compat-main/118-compiler-guard.patch) adapts [DILIH's pipeline compiler guard](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/blobs/guard.rs). Use the original MSVC SEH shim. The guard defaults on for AMD and Intel on MSVC and off on NVIDIA. LARP_COMPILER_GUARD=1 or 0 overrides that policy on MSVC. LARP_LOG_PIPELINE_COMPILE can log individual creations. A caught failure omits the affected pipeline and must be investigated. Check vendor selection and synthetic exception tests on MSVC. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Early driver cache initialization

[Patch 119](../patches/DILIH/compat-main/119-driver-cache-at-menu.patch) adapts [DILIH's early driver cache initialization](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/blobs.rs). From nerr-kodachrome patch 5. LARP_DRIVER_CACHE_AT_MENU=1 requests a single extra non-compute creation without its cached blob when the first eligible blob is found. Default off. This may move a driver stall earlier. It does not guarantee driver behavior. Test one-time creation and the ordinary cached path. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Texture submission batching

[Patch 120](../patches/DILIH/compat-main/120-wddm-texture-batch.patch) adapts [DILIH's texture submission batching](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/preludes.rs). Atlas Loom C63. LARP_WDDM_BATCH defaults on. Combine only adjacent mip and texture-event graphics lists, in that order. Publish handles and rebuild related descriptors after submission. Keep the graphics turn and one completion notification per actual call. Test empty, single and paired dispatch plus concurrent readback. No shader or pipeline cache change.

### Recording thread placement

[Patch 121](../patches/DILIH/compat-main/121-recording-placement.patch) adapts [DILIH's recording thread placement](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/recordside.rs). DILIH defaults LARP_RECORD_SIDE to priority only. Reserve requires explicit selection via LARP_RECORD_SIDE_PARTS. LARP_PRIORITY_BOOST preserves existing process behavior by default. Respect process masks and test fallback, classification, duplicate handles and disabled modes. Avoid overlapping priority overrides in comparisons. No shader or pipeline cache change.

### Submission splitting

[Patch 122](../patches/DILIH/compat-main/122-submit-split.patch) adapts [DILIH's submission splitting](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/sendprep.rs). Use DILIH defaults. Automatic preparation splitting is off. LARP_SUBMIT_SPLIT=N sets a fixed command list limit in either path. Repeated lists stay together. With fixed splitting unset, LARP_SEND_AS_PREPARED=report plans only and 1 uses live groups. LARP_SEND_AS_PREPARED_PARTS selects 2–8 groups, default 3. Live mode excludes submit-ahead. Test dependency ordering, duplicate submissions, page conflicts and signal ordering. No shader or pipeline cache change.

### RT rehydration cache

[Patch 123](../patches/DILIH/compat-main/123-rt-rehydration-cache.patch) adapts [DILIH's rt rehydration cache](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt/cache.rs). From GIMZZY v3.0.0 via DILIH. LARP_RT_STRUCT_CACHE defaults off. Use report, verify or 1. Default limits are 64 MiB and 30 seconds via LARP_RT_STRUCT_CACHE_MB and LARP_RT_STRUCT_CACHE_SECS. Live reuse pays for full hashes and requires a retired writer and unique destination. Check replay, pending writes, invalidation and retained slab memory. No shader or pipeline cache change.

### RT memory reduction

[Patch 124](../patches/DILIH/compat-main/124-rt-slim.patch) adapts [DILIH's rt memory reduction](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt/slim.rs). LARP_RT_REHYDRATE_SLIM defaults off. Select compact, positions, or 1 for both. Only compact retired uncached ranges matching their original allocation and size report. Retain positions until the replacement inventory and nested variants exclude consumers. Test variants, retirement and cross-queue reuse. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Asynchronous RT builds

[Patch 125](../patches/DILIH/compat-main/125-async-rt-build.patch) adapts [DILIH's asynchronous rt builds](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs). LARP_ASYNC_RT_BUILD defaults off. Set 0 for reporting or 1 for eligible graphics builds on the second queue with late submission. Preserve predecessor barriers, cross-queue dependencies, and flight retirement. Validate repeat submissions, positions reads, queue waits, and late and synchronous paths. No shader or pipeline cache change.

### Striped graphics heap writes

[Patch 126](../patches/DILIH/compat-main/126-heapfeed-lanes.patch) adapts [DILIH's striped graphics heap writes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapfeed/lanes.rs). LARP_HEAPFEED_SHARDS defaults to one lock. Request 2–16 lanes to stripe writes and disable mapped heap direct mode. Heap-check diagnostics retain the original path. Per-lane arenas can increase RAM. Exercise retry, concurrent drain, ownership and initial fill with the isolated two-lane D3D12 test. No shader or pipeline cache change.

### Repeated list routing

[Patch 127](../patches/DILIH/compat-main/127-async-repeat.patch) adapts [DILIH's repeated list routing](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/list.rs). Local adaptation to async builds. Plan against the complete submission before either queue path detaches lists. Keep repeated lists on their original queue. Existing cuts across explicit waits retain upstream restrictions. Test held and unheld submissions and repeats spanning optional queue boundaries. No shader or pipeline cache change.

### Staged descriptor lifetime

[Patch 128](../patches/DILIH/compat-main/128-staged-fence.patch) adapts [DILIH's staged descriptor lifetime](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor/stage.rs). From NoneNameDev/SomeRandomGame via DILIH. LARP_STAGED_FENCE defaults off. Hold the slots, framed view records and resources until current submissions finish. Delay descriptor nulling and shift reset together to avoid modifying live descriptors. Check the isolated staged-slot D3D12 test with both policies. No shader or pipeline cache change.

### CLZERO and region retention

[Patch 129](../patches/DILIH/compat-main/129-clzero-retention.patch) adapts [DILIH's clzero and region retention](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-loader/src/console_insn.rs). LARP_PATCH_CLZERO defaults on for the recognized title loop. Use 0 for emulation. Publish a separate page after changing it from writable to executable. LARP_REGION_KEEP=1 retains writable-region hints until eviction. Both speculative next-page answers retain upstream #4362 expiry. LARP_CONSOLE_INSN_EXPIRE=1 enables counts. Validate native and emulated paths including page boundaries, stack use and changed mappings. No shader or pipeline cache change.

### Heap scatter dispatches

[Patch 130](../patches/DILIH/compat-main/130-heap-scatter.patch) adapts [DILIH's heap scatter dispatches](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/scatter.rs). LARP_COPY_SCATTER defaults off and requires LARP_OPT_COPY_BATCH. Mode 1 shares a compute-capable copy queue. Mode 2 uses a dedicated queue with copy-fence synchronization. LARP_COPY_SCATTER_MAX limits eligible bytes per piece. Preserve last-write order and fall back for aliases, unsupported ranges or setup failure. Check both isolated readback modes, including conventional-copy and scatter overlap. No shader or pipeline cache change.

### Staged view sweep cadence

[Patch 131](../patches/DILIH/compat-main/131-descriptor-sweep.patch) adapts [DILIH's staged view sweep cadence](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor/stage.rs). [LarpCity #3986](https://github.com/larpcity/larp/pull/3986) by ZerefDragnee1l. Both upstream submission paths already sweep outside the submission lock. The live LARP_DESC_SWEEP_OUTSIDE switch defaults off and lets descriptors follow their own frame cadence behind flights without advancing the copy deadline. Preserve the nonblocking sweep guard. Check incremental and busy-flight sweeps. No shader or pipeline cache change.

### Arena page retention

[Patch 132](../patches/DILIH/compat-main/132-arena-retention.patch) adapts [DILIH's arena page retention](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pager.rs). From dsvk/bandaid via DILIH. LARP_ARENA_KEEP sets a MiB limit, zero by default. Keep returned pages inaccessible until reassignment and fall back to decommit if protection fails. Reuse preserves bytes and raises commit pressure. Check mixed pages, failed protection and counters. No shader or pipeline cache change.

### Texture heap size

[Patch 133](../patches/DILIH/compat-main/133-texture-block-size.patch) adapts [DILIH's texture heap size](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/texheap.rs). From [#2073](https://github.com/larpcity/larp/pull/2073) after Doffi4 #1017. Follow DILIH’s default 64 MiB even on small cards. LARP_TEX_BLOCK_MB accepts 8–256 or auto, which chooses 32 MiB for a nonzero local DXGI budget up to 8 GiB. Check numeric boundaries, unknown budgets and texture placement. No shader or pipeline cache change.

### DLSS padding crop

[Patch 134](../patches/DILIH/compat-main/134-dlss-padding.patch) adapts [DILIH's dlss padding crop](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). From scratchyone [#2111](https://github.com/larpcity/larp/pull/2111). LARP_DLSS_CROP_PADDING defaults off. Exclude only exact grid padding from the NGX render dimensions while preserving physical resources. Test 1920×1088 at 4K output, fractional aspect ratios and no-op inputs. No shader or pipeline cache change.

### Upscaler history reset

[Patch 135](../patches/DILIH/compat-main/135-upscaler-reset.patch) adapts [DILIH's upscaler history reset](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). LARP_UPSCALER_RESET_MS defaults off. Positive values request periodic resets with a minimum interval of 100 ms. Applies to DLSS and the FidelityFX dispatch. The local dispatch copy preserves title memory. Check invalid intervals and watch for flicker. No shader or pipeline cache change.

### DLSS input validation

[Patch 136](../patches/DILIH/compat-main/136-dlss-input-validation.patch) adapts [DILIH's dlss input validation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). ZerefDragnee1l 3c88d8940 and 1fd05bbf0. Validate NGX jitter, motion scale, pre-exposure and frame delta. Preserve valid negative motion-vector scales. Test finite inputs, NaN, infinities and zero without changing the selected model. No shader or pipeline cache change.

### Upscaler auto exposure

[Patch 137](../patches/DILIH/compat-main/137-upscaler-exposure.patch) adapts [DILIH's upscaler auto exposure](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). The startup setting upscaler_auto_exposure defaults off. LARP_UPSCALER_AUTO_EXPOSURE overrides it. Keep AMD-specific FSR overrides and DittoSR behavior. Check exposure changes in night scenes, setting precedence and message keys across locales. No shader or pipeline cache change.

### DLSS feature retention

[Patch 138](../patches/DILIH/compat-main/138-dlss-retention.patch) adapts [DILIH's dlss feature retention](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). Keep one replaced feature on cards with at least 10 GiB of dedicated memory. LARP_DLSS_KEEP=0 disables retention. Check the threshold, flags, exact requested size, history resets and active feature compatibility. Retention can raise VRAM use. No shader or pipeline cache change.

### DLSS reuse across contexts

[Patch 139](../patches/DILIH/compat-main/139-dlss-reuse.patch) adapts [DILIH's dlss reuse across contexts](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). Based on cuddlyblanket/larp-frontier e3236731d. LARP_DLSS_REUSE=1 retains up to two spare features across context destruction. Default off. Check exact render size, output, flags and reset on reuse. Release discarded features outside the spare lock. No shader or pipeline cache change.

### Repeated pipeline notes

[Patch 140](../patches/DILIH/compat-main/140-bind-fast.patch) adapts [DILIH's repeated pipeline notes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/bindfast.rs). LARP_BIND_FAST=1 skips repeated pipeline ownership notes only for the same recording, PSO, root and complete name. Default off. Keep first-bind hang diagnostics. Verify reset and identity changes. The switch is runtime-only. No shader or pipeline cache change.

### Reduce contention on diagnostic counters

[Patch 141](../patches/DILIH/compat-main/141-lock-trims.patch) adapts [DILIH's reduce contention on diagnostic counters](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cpuports.rs). LARP_LOCK_TRIMS is off by default. Enable it to shard periodic counts and avoid repeated shared lookups. Check aggregate counts and the live toggle while preserving per-list tracking. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Bound alias overlap

[Patch 142](../patches/DILIH/compat-main/142-alias-overlap.patch) adapts [DILIH's bound alias overlap](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/poolheap.rs). LARP_ALIAS_OVERLAP_LIMIT=1 checks physical byte spans when packing alias pools. Default off. Verify repeated page references, physical overlap and the existing slot budget. No shader or pipeline cache change.

### Separate shoreline alias pairs

[Patch 143](../patches/DILIH/compat-main/143-shoreline-alias.patch) adapts [DILIH's separate shoreline alias pairs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/poolheap.rs). LARP_SHORELINE_ALIAS_SPLIT=1 separates overlapping RGBA32F storage and R11G11B10 float target pairs. Default off. Credit rison1337, Vodka #443 via DILIH. Verify both member orders and unrelated pairs. No shader or pipeline cache change.

### Alias pool residency priority

[Patch 144](../patches/DILIH/compat-main/144-alias-residency.patch) adapts [DILIH's alias pool residency priority](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/residency.rs). Use the system priority by default as in DILIH. LARP_ALIAS_RESIDENCY=high opts in. Explicit LARP_RESIDENCY_ALIAS_POOL takes precedence and LARP_RESIDENCY_PRIORITY=0 disables priority changes globally. Compare low-budget eviction under pressure against upstream high priority. No shader or pipeline cache change.

### Stage host windows

[Patch 145](../patches/DILIH/compat-main/145-stage-windows.patch) adapts [DILIH's stage host windows](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/shadow.rs). LARP_STAGE_WINDOWS=1 allows eligible windows under 1 GiB to stage after direct mapping fails, with a separate card budget. Default off. Verify partial uploads preserve intervening direct writes, UMA single-copy behavior and host RAM limits. No shader or pipeline cache change.

### Keep runtime tuning outside the warm manifest key

[Patch 146](../patches/DILIH/compat-main/146-runtime-manifest.patch) adapts [DILIH's keep runtime tuning outside the warm manifest key](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/manifest.rs). Classify the 31 ported runtime-only settings alongside existing exclusions. Decode a warm entry after changing each environment key. Previously recorded manifests that included these explicit overrides can miss once on migration. Translation and native blob inputs are unchanged. No shader or pipeline cache change.

### Limit FSR provider selection to AMD

[Patch 147](../patches/DILIH/compat-main/147-fsr-version.patch) adapts [DILIH's limit fsr provider selection to amd](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/fsr.rs). LARP_FSR_VERSION selects an AMD provider only. Verify that DittoSR ignores matching version prefixes and blank requests remain unset. From DILIH fb2de766. No shader or pipeline cache change.

### Report invalid FSR exposure once

[Patch 148](../patches/DILIH/compat-main/148-fsr-pre-exposure.patch) adapts [DILIH's report invalid fsr exposure once](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/fsr.rs). From DILIH fb2de766. Warn once on malformed LARP_FSR_PRE_EXPOSURE while keeping the normal fallback. Check positive finite, invalid and absent inputs. No shader or pipeline cache change.

### DLSS Ray Reconstruction and guide lifetime

[Patch 149](../patches/DILIH/compat-main/149-rr.patch) adapts [DILIH's dlss ray reconstruction and guide lifetime](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). LARP_UPSCALER=dlss-rr or 4 requests native NGX with nvngx_dlssd.dll and a camera. DittoSR keeps 3. Check fallback through DLSS, FSR and title. LARP_DLSS_RR_PRESET accepts default/0, D/4, E/5 and F/6. LARP_RR_GBUFFER_BY_SIZE and LARP_RR_HOLD default on, 0 disables. Hold guides up to 30 frames. LARP_RR_FIXES defaults off and accepts reset, fallback, exposure, all, 1 or on. Validate list retirement, descriptor bounds and VRAM across context changes. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Specular hit distance for Ray Reconstruction

[Patch 150](../patches/DILIH/compat-main/150-rr-specular.patch) adapts [DILIH's specular hit distance for ray reconstruction](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rrspec.rs). LARP_RR_SPECULAR defaults on for RR. Empty, hitdist and 1 enable it. Check guide selection and absent-input handling. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### DLSS memory headroom on small budgets

[Patch 151](../patches/DILIH/compat-main/151-rr-headroom.patch) adapts [DILIH's dlss memory headroom on small budgets](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cardmem.rs). LARP_DLSS_VRAM_RESERVE_MB is off by default. Reserve 1–2048 MiB for RR or frame generation below a 13 GiB budget only. Verify the threshold and saturated subtraction. No shader or pipeline cache change.

### Camera field of view for NGX

[Patch 152](../patches/DILIH/compat-main/152-rr-fov.patch) adapts [DILIH's camera field of view for ngx](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Use the adjusted camera only for matching clip planes and valid field of view. Verify unrelated views still use the supplied value. No shader or pipeline cache change.

### Water history mask for DLSS

[Patch 153](../patches/DILIH/compat-main/153-water-mask.patch) adapts [DILIH's water history mask for dlss](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/watermask.rs). DILIH #270, c39a5354. Pass the reactive or composition mask to DLSS SR and RR, clearing the input when absent. LARP_WATER_MASK defaults on. Set 0, off or false to disable. Verify state restoration on NGX failure and preserve FSR inputs. No shader or pipeline cache change.

### Sharpening status for Ray Reconstruction

[Patch 154](../patches/DILIH/compat-main/154-rr-sharpen-status.patch) adapts [DILIH's sharpening status for ray reconstruction](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/sharpen.rs). Display the existing NIS sharpening mode for DLSS RR as for DLSS SR. Check the HDR and SDR labels with and without a recent evaluation. No shader or pipeline cache change.

### Reuse texture row runs

[Patch 155](../patches/DILIH/compat-main/155-detile-runs.patch) adapts [DILIH's reuse texture row runs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-formats/src/texture.rs). Reuse per-thread row spans across helper bands. LARP_DETILE_LUT=1 selects the macro-tile tables instead. Verify round trips and partial tiles on both paths while retaining corrected thick-slab addressing. No shader or pipeline cache change.

### Select accelerated BC7 reconstruction

[Patch 156](../patches/DILIH/compat-main/156-bcpack.patch) adapts [DILIH's select accelerated bc7 reconstruction](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-formats/src/bcpack.rs). LARP_BCPACK_SCALAR=1 requests scalar decoding. LARP_BCPACK_BC7=fast opts into BMI2 reconstruction when available. Preserve the pinned decoder and storage identity by default. Optional modes change the decoded storage cache key. Compare bytes against the pinned reference and check malformed controls. No shader or pipeline cache change.

### Optional libdeflate for streamed data

[Patch 157](../patches/DILIH/compat-main/157-inflate.patch) adapts [DILIH's optional libdeflate for streamed data](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage/inflate.rs). LARP_INFLATE=fast selects libdeflater 1.27.0. The default stays zlib-rs. Check the decoded length, trailing data, output limits and invalid input against the default. Both lockfile dependency records match DILIH. No shader or pipeline cache change.

### Worker-owned read handles

[Patch 158](../patches/DILIH/compat-main/158-storage-readers.patch) adapts [DILIH's worker-owned read handles](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage.rs). LARP_DSTORAGE_READERS=1 permits independent worker handles only on drives reporting no seek penalty. Default off. Verify shared file fallback when characteristics are unknown or reopening fails. No shader or pipeline cache change.

### Schedule reads within priority classes

[Patch 159](../patches/DILIH/compat-main/159-storage-workers.patch) adapts [DILIH's schedule reads within priority classes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage.rs). DILIH d0150b1d7 credits zeex64, ReVIctory f49e421. LARP_DSTORAGE_ORDER defaults to oldest within a class, with fair as an alternative. LARP_DSTORAGE_WAKE defaults to all, with one experimental. LARP_DSTORAGE_PRIORITY=normal overrides below-normal priority. Verify ordering across barriers, staging release and worker wakeups. No shader or pipeline cache change.

### Storage service timing

[Patch 160](../patches/DILIH/compat-main/160-storage-stages.patch) adapts [DILIH's storage service timing](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage/stats.rs). Diagnostics builds accept LARP_DSTORAGE_STAGES=1 for worker CPU time, scheduler lock duration and process page faults. Default off. Compare enabled and disabled statistics and account for unrelated process faults. No shader or pipeline cache change.

### Direct reads on decoded cache hits

[Patch 161](../patches/DILIH/compat-main/161-storage-direct.patch) adapts [DILIH's direct reads on decoded cache hits](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage/store.rs). DILIH 0d6870a78. LARP_DSTORAGE_HIT_DIRECT defaults on, 0 disables. Only held, exact-size transient buffers qualify. Verify identity, checksum failure, fallback decoding and bypass while checking cache hits. No shader or pipeline cache change.

### Recognize unchanged decoded destinations

[Patch 162](../patches/DILIH/compat-main/162-storage-same.patch) adapts [DILIH's recognize unchanged decoded destinations](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage/same.rs). LARP_DSTORAGE_SAME=1 uses stable file, request and destination identity plus a full content hash before skipping a repeated decode. Off by default. Verify changed bytes, short writes, unreadable ranges, title notifications and diagnostics bypass. No shader or pipeline cache change.

### Bound decoded storage with a circular store

[Patch 163](../patches/DILIH/compat-main/163-storage-circular.patch) adapts [DILIH's bound decoded storage with a circular store](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dstorage/store.rs). LARP_DSTORAGE_CACHE_GB defaults to 8 GiB. Zero disables storage. The circular-v2 subdirectory starts cold and preserves the prior files. Keep 20 GiB free on the cache drive. Verify wrap, restart, stale offsets and corrupt records. No shader or pipeline cache change.

### Warm mesh pipelines on their compiler worker

[Patch 164](../patches/DILIH/compat-main/164-mesh-warm.patch) adapts [DILIH's warm mesh pipelines on their compiler worker](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make/meshwarm.rs). DILIH c39a5354 credits dsvk/bandaid. Follow the donor implementation, enabled unless LARP_MESH_WARM=0. Use the existing worker slot after the menu hold. Record once on a private list that never executes and count only successful dispatch recordings. Validate with the debug layer and compare first real dispatch latency. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Hybrid processor placement for background work

[Patch 165](../patches/DILIH/compat-main/165-bulk-cores.patch) adapts [DILIH's hybrid processor placement for background work](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cpus.rs). Credit GIMZZY via DILIH. LARP_BULK_CORES is off by default. Use report for detection, 1 for immediate placement, or after_warm after the menu hold. Check storage, compiler and blob writer placement with existing affinities, preloading masks and processor groups. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Validate complete hook boundaries

[Patch 166](../patches/DILIH/compat-main/166-whole-instructions.patch) adapts [DILIH's validate complete hook boundaries](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-loader/src/detour.rs). Verify instruction boundaries before installing the graphics hooks. Include the partial instruction regression from the reflection reset entry. No shader or pipeline cache change.

### Split oversized indirect GI dispatches

[Patch 167](../patches/DILIH/compat-main/167-q3-split.patch) adapts [DILIH's split oversized indirect gi dispatches](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/indirect.rs). Include the additional Q3 programs only when full-resolution stochastic reflections are active. Check the two sorted program sets are disjoint and retain upstream handling otherwise. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Reflection and indirect lighting controls

[Patch 168](../patches/DILIH/compat-main/168-rt-clarity.patch) adapts [DILIH's reflection and indirect lighting controls](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/rt_clarity.rs). DILIH e8a552a0, fc49d612 and c39a5354 credit sov87 #248 and #282 and frontier. LARP_RT_Q3_NAN_GUARD defaults on. LARP_GI_ULTRA_PROBES may require the guard. LARP_GI_BATCH, LARP_RT_CLARITY and LARP_GI_HIGH_PLUS remain opt-in. Check title identity, hook failure handling, RR detection and all 11 active locales. No shader or pipeline cache change.

### XMA packet boundaries

[Patch 169](../patches/DILIH/compat-main/169-audio-frames.patch) adapts [DILIH's xma packet boundaries](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-formats/src/xma.rs). Check split frames, packet skips, truncation and safe continuation across the buffer boundary. No shader or pipeline cache change.

### XMA carry and sound controls

[Patch 170](../patches/DILIH/compat-main/170-audio-seams.patch) adapts [DILIH's xma carry and sound controls](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio.rs). LARP_XMA_CARRY defaults on. LARP_XMA_KEEP_DRY is opt-in. LARP_AUDIO_GAIN defaults to 1 and clamps to 0.25–4. Verify carry transitions and snapshot safety. No shader or pipeline cache change.

### Bound XMA decode ahead

[Patch 171](../patches/DILIH/compat-main/171-audio-buffer.patch) adapts [DILIH's bound xma decode ahead](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio.rs). LARP_AUDIO_BUFFER_MS defaults to 60 ms and accepts 0–500. LARP_XMA_PAD_END=1 allows terminal silence. Check the single-block limit and ended voices. No shader or pipeline cache change.

### Reuse XMA voices

[Patch 172](../patches/DILIH/compat-main/172-audio-pool.patch) adapts [DILIH's reuse xma voices](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio/pool.rs). Credit Dan, Nerr eb8337b via DILIH. LARP_XMA_POOL and LARP_XMA_RESCAN require 1. Verify the 1,024-voice prefill bound and on-demand fallback. No shader or pipeline cache change.

### Title floating point mode

[Patch 173](../patches/DILIH/compat-main/173-audio-denormals.patch) adapts [DILIH's title floating point mode](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/placement.rs). Credit GIMZZY via DILIH. LARP_DENORMALS defaults to flushing denormals. Set keep, 0 or off to opt out. Check the main thread and title-created threads. No shader or pipeline cache change.

### Refill decoded audio without blocking the mixer

[Patch 174](../patches/DILIH/compat-main/174-audio-refill.patch) adapts [DILIH's refill decoded audio without blocking the mixer](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio.rs). LARP_XMA_REFILL defaults on. LARP_XMA_HOLD_MS defaults to 50 and accepts 0–1000. Verify contended voice locks and publication against the live ring. No shader or pipeline cache change.

### Audio scheduling

[Patch 175](../patches/DILIH/compat-main/175-audio-schedule.patch) adapts [DILIH's audio scheduling](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio.rs). LARP_AUDIO_PRIORITY and LARP_AUDIO_MMCSS default on unless set to 0. Preserve explicit LARP_XMA_PRIORITY. Check the eight-thread limit and frame thread exclusion. No shader or pipeline cache change.

### Monitor Windows audio endpoints

[Patch 176](../patches/DILIH/compat-main/176-audio-watch.patch) adapts [DILIH's monitor windows audio endpoints](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/audio_watch.rs). Report the initial default output and subsequent changes. Check disconnect and reconnect while avoiding repeated unchanged messages. No shader or pipeline cache change.

### Optional audio buffer duration

[Patch 177](../patches/DILIH/compat-main/177-audio-device.patch) adapts [DILIH's optional audio buffer duration](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio/device.rs). Credit GIMZZY via DILIH. LARP_AUDIO_DEVICE_MS is off by default and capped at 200. Check shared-mode initialization, fallback and the potential increase in audio latency. No shader or pipeline cache change.

### Reuse Opus decoder state

[Patch 178](../patches/DILIH/compat-main/178-audio-opus.patch) adapts [DILIH's reuse opus decoder state](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/apu.rs). Reset reused decoders by channel count. Verify converter scratch reuse, unaligned destinations and gain on both output layouts. No shader or pipeline cache change.

### Optional APU workers

[Patch 179](../patches/DILIH/compat-main/179-audio-workers.patch) adapts [DILIH's optional apu workers](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/apu/workers.rs). LARP_APU_WORKERS=1 requests up to three workers per connection. Default synchronous. Check ordering, synchronous fallback on spawn failure, and joins before release. No shader or pipeline cache change.

### Post-processing choices during translation

[Patch 180](../patches/DILIH/compat-main/180-postfx.patch) adapts [DILIH's post-processing choices during translation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/postfx.rs). DILIH 6b9db2a4 and 48e671ee. LARP_NO_DOF, LARP_NO_SCREEN_GRADIENT, LARP_NO_SCREEN_OVERLAY and LARP_NO_VIGNETTE default off. Share the word selection between normal translation and cold cache insertion. Verify unchanged controls preserve the original program. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Scope optional composite edits to affected programs

[Patch 181](../patches/DILIH/compat-main/181-postfx-rules.patch) adapts [DILIH's scope optional composite edits to affected programs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash.rs). Use the donor vignette and gradient tables and tag the exact ordered post-processing edits. Match the normal and cached translation paths without extending the six-bit manifest format. Recompute program facts for affected containers. Check positions, words, order, untouched programs and both wave widths. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### DSP convolution and reverb modes

[Patch 182](../patches/DILIH/compat-main/182-audio-reverb.patch) adapts [DILIH's dsp convolution and reverb modes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dsp.rs). LARP_DSP_REAL_FFT=1 and LARP_DSP_AVX2=1 opt into real FFT and capable AVX2/FMA targets. Default to DILIH full scalar processing for matching arithmetic. LARP_AUDIO_REVERB=0 preserves short responses. Explicit upstream dry bypass takes priority. Check convolution and rounding. No shader or pipeline cache change.

### Optional DSP worker

[Patch 183](../patches/DILIH/compat-main/183-audio-dspthread.patch) adapts [DILIH's optional dsp worker](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/dsp/thread.rs). LARP_DSP_THREAD=1 moves convolution to the DSP worker. Verify serialized ticket handling and completion before release. No shader or pipeline cache change.

### Portable audio tests

[Patch 184](../patches/DILIH/compat-main/184-audio-portable.patch) adapts [DILIH's portable audio tests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio.rs). Keep the portable audio test harness synchronized with the playback interfaces. Verify buffer ownership and mock scheduling without Windows dependencies. No shader or pipeline cache change.

### Bound optional audio page locking

[Patch 185](../patches/DILIH/compat-main/185-audio-lockbudget.patch) adapts [DILIH's bound optional audio page locking](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio.rs). DILIH 69d088d8c. LARP_AUDIO_LOCK is off unless 1, on or true. Reserve against the 1 GiB limit before locking outside the heap mutex and roll back failed attempts. Check concurrent growth and failure paths. No shader or pipeline cache change.

### Audio starvation logging

[Patch 186](../patches/DILIH/compat-main/186-audio-stall.patch) adapts [DILIH's audio starvation logging](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/audio.rs). At debug level report a drained queue once after one second. Verify recovery and avoid repeated messages while drained. No shader or pipeline cache change.

### Optional anisotropic filtering

[Patch 187](../patches/DILIH/compat-main/187-aniso16.patch) adapts [DILIH's optional anisotropic filtering](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/aniso16.rs). DILIH c39a5354 credits Jordanmuss99, [LarpCity #2910](https://github.com/larpcity/larp/pull/2910). LARP_ANISO_16=1 promotes existing anisotropic samplers only. Default off. Preserve persisted sampler positions and verify static and dynamic filtering agree. The pipeline source digest changes. Enabling this option needs separate pipeline blobs for changed samplers.

### Optional final picture pass

[Patch 188](../patches/DILIH/compat-main/188-picture-pass.patch) adapts [DILIH's optional final picture pass](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/postfx.rs). DILIH c39a5354 and fb2de766. LARP_LUMASHARPEN (0–3) and LARP_VIBRANCE (−1–1) both default to zero. LARP_LUMASHARPEN_CLAMP accepts 0.001–1 and LARP_VIBRANCE_BALANCE accepts three weights of 0–4. Check open queries, descriptor exhaustion, restored VRS and render state, and retirement before reuse. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Explicit floating point edge handling

[Patch 189](../patches/DILIH/compat-main/189-nan-exact.patch) adapts [DILIH's explicit floating point edge handling](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower/nanexact.rs). LARP_NAN_EXACT=1 and LARP_CVT_SATURATE=1 opt into strict comparisons and explicit conversion bounds respectively. Both default off. Check NaN, signed and unsigned endpoints, rounding and the retained AMD and WARP paths. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional shorter half conversion

[Patch 190](../patches/DILIH/compat-main/190-f16-native.patch) adapts [DILIH's optional shorter half conversion](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/f16native.rs). LARP_F16_NATIVE=1 or on requests the shorter lowering. Default off. Compare with emulated half bits for both rounding modes, boundaries, denormals and NaN payloads. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Hardware-gated half rounding

[Patch 191](../patches/DILIH/compat-main/191-f16-host.patch) adapts [DILIH's hardware-gated half rounding](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/f16host_tests.rs). LARP_F16_HOST_ROUND=1 requests nearest-even conversion on devices reporting native 16-bit support. Unknown and unsupported devices use portable conversion. Include the effective choice in the cache identity. The exhaustive hardware tests require explicit execution on the target adapter and driver. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Separate multiply and add rounding

[Patch 192](../patches/DILIH/compat-main/192-fma-split.patch) adapts [DILIH's separate multiply and add rounding](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/levers.rs). DILIH credits the Bandaid fork. LARP_FMA_SPLIT defaults on. Only 0 disables it. Keep separate multiply and add rounding for the affected fused instructions, including when relaxed floating point is enabled. Verify strict lowering preserves both rounding steps. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### DILIH floating point defaults

[Patch 193](../patches/DILIH/compat-main/193-fast-fp.patch) adapts [DILIH's dilih floating point defaults](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/bitcode/fastfp.rs). DILIH 1.4.1 enables LARP_FAST_FP by default. An empty string, 0, off, false or no disables it. Its legacy half conversion takes precedence over LARP_F16_HOST_ROUND and LARP_F16_NATIVE. Verify split multiply-add, position, depth and clip outputs retain their strict protections. Compare water and lighting on hardware before accepting image parity. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Replacement shader choices

[Patch 194](../patches/DILIH/compat-main/194-replacement-choices.patch) adapts [DILIH's replacement shader choices](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/shader_replace.rs). DILIH selects Vodka replacements by default with LARP_VODKA_SHADERS and leaf alpha by default unless LARP_SUN_LEAF_ALPHA=0. LARP_NO_VIGNETTE=1 enables novig files without tone mapping. LARP_FAST_REPLACE=1 requests only the fast twin of the selected file. Preserve native overrides, interface checks and the selected file name for hardware variants. Check precedence and incomplete twin sets. Changed file contents produce distinct replacement digests. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Consistent local shadow atlas layout

[Patch 195](../patches/DILIH/compat-main/195-shadow-atlas.patch) adapts [DILIH's consistent local shadow atlas layout](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash/shadow_atlas.rs). DILIH credits eipastel, [LarpCity #3096](https://github.com/larpcity/larp/pull/3096). LARP_SHADOW_ATLAS_LAYOUT and LARP_LAMP_SHADOW_FIX default on. The lamp pass requires atlas mode. Select the new encoding only with the matching set of seven compute readers, including usable wide files on a wide heap. Keep the original layout for partial packs or earlier translation. Verify both writers, missing readers, lamp precedence and the stock fallback. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional lens flare removal

[Patch 196](../patches/DILIH/compat-main/196-lens-flare.patch) adapts [DILIH's optional lens flare removal](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash/no_lens_flare.rs). LARP_NO_LENS_FLARE requires the literal 1 and defaults off. Apply only the matching code spans on the intended wave sizes. Check decoding and disjointness of the 17 programs against the other optional tables. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Fog classifier control

[Patch 197](../patches/DILIH/compat-main/197-fog-bounds.patch) adapts [DILIH's fog classifier control](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash.rs). Upstream includes all four edits from [#2998](https://github.com/larpcity/larp/pull/2998). The instruction words and offsets match DILIH. Retain that single table and allow only LARP_FOG_TILE_BOUNDS=0 to disable the whole group. Verify lookup and cache digest follow the same selection. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### GI Ultra reflection cache and filtering

[Patch 198](../patches/DILIH/compat-main/198-gi-ultra-reflect.patch) adapts [DILIH's gi ultra reflection cache and filtering](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash/gi_ultra_reflect.rs). DILIH credits zeldapkmn/larp-RT 60d5d4a16. LARP_GI_ULTRA_REFLECT_FIX defaults on unless set to 0. The four programs use 45 nonoverlapping edits. Two temporal resolves also require the matching shared memory sizes in lowering, bounds checks and cache keys. Includes the donor reflection tests. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Check shadow writer and reader layouts

[Patch 199](../patches/DILIH/compat-main/199-shadow-variant-tests.patch) adapts [DILIH's check shadow writer and reader layouts](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/tests/shadow_atlas.rs). Includes both DILIH shadow_atlas and lamp_shadow_fix tests. The writer table matches the donor exactly. Reader source assertions require local replace-atlas or replace-lamp HLSL under LARP_SHADERS_DIR. No shader assets are included. No shader or pipeline cache change.

### HDR tone mapping for replacement draws

[Patch 200](../patches/DILIH/compat-main/200-hdr-tone-map.patch) adapts [DILIH's hdr tone mapping for replacement draws](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/tonemap.rs). DILIH credits sov87/hdr-larp and RenoDX. HDR must be enabled and a tone mapper selected at startup. LARP_HDR_PQ_REBUILD defaults on. Only a selected replacement declaring b13 space50 gets the 16 root constants. Fallback shaders keep their original root layout. The replacement registry uses upstream’s compact hashes. The warm manifest tracks the changed host code and the tone map module. Selected replacement bytes and root layouts affect the relevant pipelines.

### HDR grading settings

[Patch 201](../patches/DILIH/compat-main/201-hdr-menu.patch) adapts [DILIH's hdr grading settings](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings.rs). Game launch and standalone precompile read HDR options before opening replacements. A mapper selected after starting without one requires a restart. Keep hdr_peak_nits for LarpCity’s display limit (LARP_HDR_MAX_NITS) and use hdr_tonemap_peak_nits for DILIH’s separate grading peak (LARP_HDR_PEAK_NITS). The other eight DILIH grading keys retain their names. Defaults remain implicit. Selecting a different replacement can change the affected pipeline keys.

### Wave size for compute replacements

[Patch 202](../patches/DILIH/compat-main/202-compute-wave32.patch) adapts [DILIH's wave size for compute replacements](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/build.rs). DILIH pins a single compute entry lacking a wave size to 32 lanes. Existing explicit widths, including 64, remain untouched. Prepare one immutable build copy for the existing DXC jobs, preserving the source path for includes and diagnostics. Rebuild replacement DXIL and check both wave widths before release. Changed replacement bytes affect pipeline identities.

### Optional replacement source folders

[Patch 203](../patches/DILIH/compat-main/203-replacement-sources.patch) adapts [DILIH's optional replacement source folders](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/build.rs). Keep the mandatory checkout shaders/replace and build local HLSL from replace-hdr, replace-atlas, replace-novig, replace-lamp, replace-leaf, replace-vodka and replace-fast under LARP_SHADERS_DIR (default shaders). Each variant suffix has one output owner. Includes resolve beside the source and then in replace. Use a clean build output when switching private packs. The repository contains no private shader inputs. Affected entries depend on the selected replacement bytes.

### Check shadow readers before heap selection

[Patch 204](../patches/DILIH/compat-main/204-atlas-heap-probe.patch) adapts [DILIH's check shadow readers before heap selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/shader_replace.rs). Compatibility fix for patch 195. Consult the host’s existing LARP_VIEW_HEAP request before its first probe. An explicit uncapped request needs all seven reader programs in both layouts until the heap width is known. A failed wide allocation can still use the portable layout. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Select the HDR heap slot at draw time

[Patch 205](../patches/DILIH/compat-main/205-hdr-heap-slot.patch) adapts [DILIH's select the hdr heap slot at draw time](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/tonemap.rs). Compatibility fix for patch 200. DILIH’s 606783 is the one-million-view slot. Read the translator’s actual first dynamic slot after heap probing so the 2097152-view layout uses 1703935. Preserve the raw u32 bits in the replacement constant block. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Restrict cleanup passes for two programs

[Patch 206](../patches/DILIH/compat-main/206-program-pass-limits.patch) adapts [DILIH's restrict cleanup passes for two programs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash/opt_passes.rs). Keep DILIH’s lighting and particle masks, including its workaround for [LarpCity #1723](https://github.com/larpcity/larp/issues/1723). Apply the mask at both translation consumers, after reading the global LARP_SHADER_OPT value. Tag 18 records the per-program limit independently of the process-wide cache setting. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Tiled shadow lane selection

[Patch 207](../patches/DILIH/compat-main/207-tiled-shadow-selection.patch) adapts [DILIH's tiled shadow lane selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash/tiled_pairs.rs). DILIH credits [#2586](https://github.com/larpcity/larp/pull/2586) and larp-frontier. Use the same eleven entries already in WHOLE. LARP_TILED_SHADOWS defaults to lane pairs. With it off, LARP_HAIR_SHADOWS=pairs keeps the two hair programs paired. Cache tags 3 and 6 follow the active selection. Keep the distinct NVIDIA cascades rule. This patch does not relax loop guards. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Whole-wave local lighting and fog selection

[Patch 208](../patches/DILIH/compat-main/208-wave-wide-selection.patch) adapts [DILIH's whole-wave local lighting and fog selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash.rs). DILIH credits BenjaminEmag’s [#2941](https://github.com/larpcity/larp/pull/2941) for the shadow classifier. LARP_LOCAL_SHADOW_CLASSIFIER defaults on unless 0. LARP_RESOLVE_VOLUMETRICS_WHOLE requires 1. The two program hashes reuse LarpCity’s WaveWide lowering and per-program rule tag. Test local lighting bands and sky haze. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Pixel interpolation diagnostics

[Patch 209](../patches/DILIH/compat-main/209-interp-high-half.patch) adapts [DILIH's pixel interpolation diagnostics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/interphigh.rs). DILIH credits GIMZZY v3.0.0. Keep upstream high-half writes with modifiers and clamp by default. LARP_INTERP_HIGH_HALF=report counts legacy low-half output, 0 disables the count with legacy output, 1 enables corrected output and counts. Scan each translated hash outside the tally lock and report changes every 20 seconds. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Opt-in tiled shadow loop policy

[Patch 210](../patches/DILIH/compat-main/210-tiled-loop-guard.patch) adapts [DILIH's opt-in tiled shadow loop policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/by_hash.rs). Keep the full LarpCity #432 guard by default. Only LARP_TILED_GUARD=relaxed opts into the DILIH shortcut for stripped shadows. DILIH reports a prior RTX 4080 hang. Preserve paired forms including the NVIDIA override, guarded hair, water and all provably non-terminating loops. Cache tag 19 distinguishes relaxed translations. Unset the switch to restore the full guard. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### NVIDIA graphics user-data opt-out

[Patch 211](../patches/DILIH/compat-main/211-nv-user-zero.patch) adapts [DILIH's nvidia graphics user-data opt-out](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/mod.rs). Keep LarpCity graphics user-data protection on NVIDIA by default. DILIH’s LARP_NV_USER_ZERO=0 disables only this protection for diagnosis. Preserve the real GPU vendor for other translation rules and include the override in the shader cache key. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Water and plane shader fault guards

[Patch 212](../patches/DILIH/compat-main/212-water-lds-guards.patch) adapts [DILIH's water and plane shader fault guards](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash.rs). Preserve the LarpCity water-cull and plane-shot safety fixes by default. Only LARP_WATER_LDS_GUARD=0 disables them for diagnosis. DILIH groups these cases under #3531 (BeegSchmooze, #2404 and #2410 by vanya890). Existing rule tag 5 tracks both translations. Disabling the guards risks a GPU fault. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional shadow tile iteration limit

[Patch 213](../patches/DILIH/compat-main/213-tile-balance-limit.patch) adapts [DILIH's optional shadow tile iteration limit](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/levers.rs). Darner de329bf via DILIH. LARP_TILE_BALANCE_CAP defaults to unset. Zero preserves the default, 1 means 1024 iterations and other positive u32 values specify rounds for the shadow balance compute shader. A named global loop limit takes precedence. Short limits can leave visible shadow tiles. Rule tag 20 keys the per-program override. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Wave32 destination and row-mask diagnostics

[Patch 214](../patches/DILIH/compat-main/214-wave32-destination-reads.patch) adapts [DILIH's wave32 destination and row-mask diagnostics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/lower.rs). Keep LarpCity #2096 (egemego) enabled by default. DILIH’s LARP_W32_DST_READS=0 restores the earlier wave-uniform analysis and host-lane masks for comparison. The override participates in translation identity. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Bit-preserving moves and rounding comparison

[Patch 215](../patches/DILIH/compat-main/215-isa-exact.patch) adapts [DILIH's bit-preserving moves and rounding comparison](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/lower/valu.rs). Preserve LarpCity #2095 (egemego) by default. DILIH’s LARP_ISA_EXACT=0 restores floating-point source modifiers and the earlier single-precision rounding for comparison. The override is included in the shader cache key. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Signed bit-field optimizer prerequisite

[Patch 216](../patches/DILIH/compat-main/216-bfe-bounds.patch) adapts [DILIH's signed bit-field optimizer prerequisite](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/levers.rs). Take the bounds and regression hunks only from [LarpCity #6672](https://github.com/larpcity/larp/pull/6672) ([5cd8c0b](https://github.com/larpcity/larp/commit/5cd8c0bcb73138ecd53bbb62181e3e7539a73985), vanya890 and vezlin1). DILIH can emit signed Ibfe (51). Preserve unsigned clamps on its sign-extended result. Only Ubfe (52) has a narrow unsigned bound for nonzero widths. Keep DILIH’s emitter selection separate. See [#6671](https://github.com/larpcity/larp/issues/6671). Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional native bit-field extraction

[Patch 217](../patches/DILIH/compat-main/217-native-bitfield.patch) adapts [DILIH's optional native bit-field extraction](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/levers.rs). LARP_BFE_NATIVE=1 selects DILIH’s native DXIL bit-field operations. Preserve sign extension, zero widths and full-width shifts. The default uses the existing lowering. Requires patch 216 for correct signed-result bounds. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional finite colour exports

[Patch 218](../patches/DILIH/compat-main/218-colour-guard.patch) adapts [DILIH's optional finite colour exports](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/levers.rs). LARP_COLOUR_GUARD=1 bounds floating-point pixel colour exports to ±64512 and replaces NaNs with zero. Integer targets, depth and mesh outputs are unchanged. Off by default. Preserve DILIH’s constant and dynamic paths and its bit-pattern tests. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional min and max constant proof

[Patch 219](../patches/DILIH/compat-main/219-minmax-nonzero.patch) adapts [DILIH's optional min and max constant proof](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/levers.rs). LARP_MINMAX_NONZERO=1 extends LarpCity’s existing nonzero constant proof to subnormal values when the signed-zero fix is active. Keep the original default and both signs of zero. Check the switch only for subnormal constants. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Relative register waterfall proof

[Patch 220](../patches/DILIH/compat-main/220-movrel-waterfall.patch) adapts [DILIH's relative register waterfall proof](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/resource.rs). Darner de329bf via DILIH. LARP_MOVREL_WATERFALL=1 lets each lane use its own register index only for a proven M0 selection loop. Keep the original loop when proof fails. Off by default. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Device memory fence selection

[Patch 221](../patches/DILIH/compat-main/221-uav-barrier-selection.patch) adapts [DILIH's device memory fence selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/levers.rs). LARP_BARRIER_UAV=1 keeps device fences for reads and writes reaching an emitted barrier without an intervening fence. Keep all original fences in LarpCity fence-only programs and preserve group waits and shared-memory ordering. Off by default. Includes the donor loop, omission, load and store regressions. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### D2 shader optimization passes

[Patch 222](../patches/DILIH/compat-main/222-d2-passes.patch) adapts [DILIH's d2 shader optimization passes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/bitcode/d2.rs). Atlas Loom C47/C64/C65B via DILIH and jaylikesbunda/VIKit. Integrate wave specialization, LDS range analysis, descriptor hoisting, barrier refinement and fence coalescing after the upstream optimizer. Reuse its dominator order and rerun cleanup on changed graphs. LARP_SHADER_D2 defaults on, with 0, off or false disabling it. Includes all twelve donor regressions. Use with the following memory-ordering adaptation. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### D2 read-before-write protection

[Patch 223](../patches/DILIH/compat-main/223-d2-fence-proof.patch) adapts [DILIH's d2 read-before-write protection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/bitcode/d2.rs). Local safety adaptation for patch 222. Carry reads as well as writes across control-flow joins and loop back edges. A later store can race an earlier read. If bounded propagation does not settle, retain the original barriers or fall back to within-block proofs. Regression covers both a prior UAV load and an exit-only store. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Vodka shader optimization passes

[Patch 224](../patches/DILIH/compat-main/224-vodka-passes.patch) adapts [DILIH's vodka shader optimization passes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/bitcode/opt/vodka.rs). Port the eleven passes from [skuza-oss/vodka 0.6.1](https://github.com/skuza-oss/vodka/commit/a3afc7a) through DILIH. LARP_VODKA_PASSES defaults on. An empty value, 0, off, false or no stops the automatic addition of bits 12 through 22. Explicit LARP_SHADER_OPT bits still apply within per-program restrictions. Preserve LarpCity heap index protection, refresh function effects after new intrinsics and restrict cooperative scans to wave32 compute. Test the host base mask with both random generators in place of the donor-specific 1.4.1 binary digest. Compare reused and fresh dominator trees with the passes both off and on. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Mesh output count selection

[Patch 225](../patches/DILIH/compat-main/225-mesh-exact.patch) adapts [DILIH's mesh output count selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/meshexact.rs). Adapt DILIH and [Vodka](https://github.com/skuza-oss/vodka/commit/a3afc7a) mesh count selection to LarpCity’s existing planner. LARP_MESH_EXACT defaults on. An empty value, 0, off, false or no selects static maxima. Keep the host proof of all-lane execution, out-of-range normalization, primitive guards and LDS limits. A rejected proof uses static maxima. The donor test checks both settings at the count emission site. The accepted shader sets can differ between planners. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Opt-in exact DXIL folds

[Patch 226](../patches/DILIH/compat-main/226-dxil-exact-folds.patch) adapts [DILIH's opt-in exact dxil folds](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/bitcode/opt.rs). Adapt uwutaube’s [#272](https://github.com/larpcity/larp/pull/272) as carried by DILIH. LARP_DXIL_EXACT=1 adds bit 1024 for integer and bit packing identities after the base FOLD pass. Off by default. Keep the donor exclusion of clamp elimination following a device removal at load. Reuse the range proof from the Vodka series and carry the donor arithmetic and determinism tests. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Exact instruction selection for integer operations

[Patch 227](../patches/DILIH/compat-main/227-dxil-exact-integers.patch) adapts [DILIH's exact instruction selection for integer operations](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower/valu.rs). Complete the integer lowering paths of DILIH’s [#272](https://github.com/larpcity/larp/pull/272) port. With LARP_DXIL_EXACT=1 use DXIL integer min and max for signed and unsigned 16-bit, packed and 32-bit operations and mask unsigned 24-bit products. Keep signed 24-bit shifts and the original compare and select paths when disabled. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Exact half-precision conversions

[Patch 228](../patches/DILIH/compat-main/228-dxil-exact-halves.patch) adapts [DILIH's exact half-precision conversions](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower.rs). Carry GIMZZY’s half conversion selection via DILIH and [#272](https://github.com/larpcity/larp/pull/272). Reuse the existing rounding mode and short converter. Skip rounding only for already representable results without a scale modifier. Keep the host rounding and fast FP switches independent. With LARP_DXIL_EXACT=1 omit redundant masks on packed floating point results. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional legacy multiply policies

[Patch 229](../patches/DILIH/compat-main/229-legacy-products.patch) adapts [DILIH's optional legacy multiply policies](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/levers.rs). Carry DILIH’s optional legacy product forms and zero-case tests. LARP_LEGACY_MUL=fast clears NaN products. LARP_LEGACY_NEUTRAL=1 reduces zero checks and LARP_LEGACY_FINITE=1 assumes finite reads and intermediate values. All three default off. The finite assumption can cause visible speckling. Preserve LarpCity’s ordinary proof-based path and the existing fast FP exclusions. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Diagnostic reciprocal correction switch

[Patch 230](../patches/DILIH/compat-main/230-rounded-reciprocal.patch) adapts [DILIH's diagnostic reciprocal correction switch](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower/rcp.rs). LarpCity already merged [#3251](https://github.com/larpcity/larp/pull/3251). Retain its exponent cutoff of 251 and single arithmetic step before rounding. LARP_RCP_ROUNDED=0 bypasses the correction for comparison and may restore tiled reflection artifacts. Defaults on. The integer divide estimate stays untouched. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Ray start bias and diagnostic clamp control

[Patch 231](../patches/DILIH/compat-main/231-ray-bounds.patch) adapts [DILIH's ray start bias and diagnostic clamp control](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower/tminbias.rs). Keep the default [#3586](https://github.com/larpcity/larp/pull/3586) guard. LARP_RT_TMIN_CLAMP=0 is diagnostic only and can allow invalid negative ray starts. LARP_RT_TMIN_BIAS is off unless set to 1 (relative 1e-6 and 0.002 metres) or relative[,metres]. Apply it to both query forms after validation. Compare the endpoint encodings to preserve subnormal bounds. Includes DILIH parser and distance tests with additional subnormal cases. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Additional DXIL arithmetic simplification

[Patch 232](../patches/DILIH/compat-main/232-extra-dxil-folds.patch) adapts [DILIH's additional dxil arithmetic simplification](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/bitcode/opt.rs). Port DILIH’s extra identities from [SomeRandomGame](https://github.com/NoneNameDev/SomeRandomGame/commit/f15bdec). LARP_DXIL_OPT=1 combines those folds with LarpCity’s existing loop invariant code motion. Defaults off. Preserve LARP_SHADER_OPT bit 512 for guarded demand and use 0x800000 for the additional folds. Test both bit assignments and the donor constant gathering example. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Shader feature flags after optimization

[Patch 233](../patches/DILIH/compat-main/233-shader-usage-flags.patch) adapts [DILIH's shader feature flags after optimization](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/shader.rs). Set the wave operation declaration whenever the cooperative scan introduces wave instructions. This is required independently of LARP_SHADER_FLAGS_EXACT=1, which also removes unused rasterizer ordering declarations and adds missing wave flags for other passes. Port the optional flag checks from LarpCeption f23fa82 via DILIH and distinguish ordered views from coherent views in a regression test. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional cold shader benchmark identity

[Patch 234](../patches/DILIH/compat-main/234-dxil-salt.patch) adapts [DILIH's optional cold shader benchmark identity](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/shader.rs). DILIH's LARP_DXIL_SALT changes llvm.ident for deliberate cold-cache measurements. Unset, blank and 0 retain the normal identity. Use a fresh value per cold run and leave it unset for warm gameplay. The existing settings key tracks the raw switch. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Split 64-bit carry and comparison on AMD

[Patch 235](../patches/DILIH/compat-main/235-amd-integer-forms.patch) adapts [DILIH's split 64-bit carry and comparison on amd](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower/valu.rs). Use DILIH's high-word-first multiply carry and signed or unsigned integer comparison on native Windows AMD drivers. LARP_MAD64_CARRY_DWORDS and LARP_I64_COMPARE_DWORDS accept 1 to force or 0 to disable. Preserve LarpCity inline64 decoding and include both effective choices in shader identity. Credit DILIH 79c0c93f9 and Tom Stefanou's tomasoft/larp 1c7f13e89. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional wave32 tile-list allocation

[Patch 236](../patches/DILIH/compat-main/236-tile-allocation.patch) adapts [DILIH's optional wave32 tile-list allocation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/tile_alloc.rs). Keep the CNF DelusionFix module from DILIH #239 unchanged, including its positive and negative fixtures. LARP_TILE_ALLOC_PATCH=1 rewrites the matching pair of allocations in wave64 compute programs on wave32 hosts. Off by default pending visual validation. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Optional NaN store counters and targeted cleanup

[Patch 237](../patches/DILIH/compat-main/237-nan-diagnostics.patch) adapts [DILIH's optional nan store counters and targeted cleanup](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/lower/nancount.rs). Port both DILIH modules and tests. LARP_NAN_COUNT=1 allocates an 8 MiB mapped counter table at root UAV 247 and reports approximate NaN store counts every five seconds. Counts may collide. A failed allocation prevents instrumented draws. LARP_NAN_SCRUB accepts auto or comma-separated program hashes or names and changes selected shader outputs. Leave both unset for performance comparisons. Reuse the image-store operands in place. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Bypass preparation for empty calls

[Patch 238](../patches/DILIH/compat-main/238-skip-empty-work.patch) adapts [DILIH's bypass preparation for empty calls](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/draw/emptywork.rs). DILIH's Atlas Loom C52, gated by LARP_SKIP_EMPTY_WORK=1 (default off). Skip zero-dimensional dispatches, empty draws and zero indirect maxima before mutating state. Use LarpCity's MaskedOut outcome for skipped indirect work to avoid counting drops or updating occlusion. Positive maxima still go through normal preparation, including a GPU-provided count. No shader or pipeline cache change.

### Title fence wait selection

[Patch 239](../patches/DILIH/compat-main/239-title-fence-timeout.patch) adapts [DILIH's title fence wait selection](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/fencewait.rs). Reuse LarpCity's [#4477](https://github.com/larpcity/larp/pull/4477) address wait and [#5602](https://github.com/larpcity/larp/pull/5602) 25 ms safety timeout by default. LARP_FENCE_WAITONADDRESS=1 selects DILIH’s 1 ms timeout and 0 selects title waiting. The live file takes precedence on the next wait. LARP_OPT_FENCE_WAIT=0 prevents installation entirely. Wake after publishing the value regardless of live state so existing sleepers can finish. No shader or pipeline cache change.

### Optional title and relay wait profiling

[Patch 240](../patches/DILIH/compat-main/240-wait-profile.patch) adapts [DILIH's optional title and relay wait profiling](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/waitprof.rs). LARP_WAIT_PROFILE=1 enables DILIH’s five-second summaries of title polling, event waits, sleep loops and fence signals from the relay. Default off. Retain LarpCity’s null-event condition variable, event lock order and alertable wait handling. Only WAIT_OBJECT_0 consumes a recorded answer. Correlation by handle and time is diagnostic evidence and cannot prove causality. Profiling adds locks and timing overhead. No shader or pipeline cache change.

### Retire resources by completed submission

[Patch 241](../patches/DILIH/compat-main/241-retirement-buckets.patch) adapts [DILIH's retire resources by completed submission](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/retirebuckets.rs). Adapt Atlas C11 via DILIH (Darner #274). LARP_RETIRE_BUCKETS=1 groups stamped objects by submission, drains completed buckets in ascending order with FIFO ties and retains up to 64 empty vectors per queue. Off by default. Preserve LarpCity registration tokens, locked completion rechecks, reaper charges, synchronous completion actions and destruction outside locks. Includes queue ordering and capacity coverage. No shader or pipeline cache change.

### Opt-in EXECZ scalar-load rewrite

[Patch 242](../patches/DILIH/compat-main/242-exec-load-skips.patch) adapts [DILIH's opt-in execz scalar-load rewrite](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/ir.rs). Carry DILIH’s earlier [#2978](https://github.com/larpcity/larp/pull/2978) implementation. The author subsequently replaced that approach after artifact reports. LARP_EXEC_LOAD_SKIPS=1 explicitly attempts eligible wave64 compute programs, including terrain. Unset or any other value keeps LarpCity’s normal translation even on wave32. Preserve per-program rules, require a matching EXEC save and restore and reject live scalar overlap. No new multiplication policy. Check terrain and shadow edges before enabling. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Report card waits and enforce an optional deadline

[Patch 243](../patches/DILIH/compat-main/243-cardwait.patch) adapts [DILIH's report card waits and enforce an optional deadline](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/cardwait.rs). Keep the host’s device-removal and failed-wait checks in every mode. LARP_CARD_WAIT=report collects minute and exit summaries for card waits and synchronous release submissions. Only LARP_CARD_WAIT=1 ends the run on a timeout after LARP_CARD_WAIT_BOUND_S seconds (30 by default, 0 disables the deadline). Unset leaves the existing waits in place. Includes a deadline policy test. No shader or pipeline cache change.

### Time submission stages and preparation work

[Patch 244](../patches/DILIH/compat-main/244-submission-times.patch) adapts [DILIH's time submission stages and preparation work](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/preptimes.rs). LARP_SUBMIT_TIMES=1 reports stage time and submission size each second. LARP_PREP_TIMES=1 summarizes stage and step costs every 30 seconds. Both default off. Keep LarpCity’s batched source checks and count each table fill within the timed batch. Measure slot publication in the host prelude that actually performs it. Include DILIH’s preparation tests and check that the report enumerates every stage once. No shader or pipeline cache change.

### Prepare eligible fills when a list closes

[Patch 245](../patches/DILIH/compat-main/245-prep-at-close.patch) adapts [DILIH's prepare eligible fills when a list closes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/fillclose.rs). LARP_PREP_AT_CLOSE=1 moves eligible root views, footprints, list-owned uploads and transient rectangle reads to the recording thread. Preserve submission ordering for other reads and buffer copies. The default keeps LarpCity’s compact table batch, including its watch-lock fallback. Cover reset, execution without close, ownership and exactly-once consumption. No shader or pipeline cache change.

### Separate submission memory-map phases

[Patch 246](../patches/DILIH/compat-main/246-vmcall-phases.patch) adapts [DILIH's separate submission memory-map phases](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/vmcalls.rs). In diagnostics builds, attribute virtual memory calls separately to texture uploads, copy queue recording, command execution and post-submit work. Reuse the existing stage transitions. No extra clock or configuration is required. No shader or pipeline cache change.

### Defer uncached quad-mask variants during play

[Patch 247](../patches/DILIH/compat-main/247-scratch-async.patch) adapts [DILIH's defer uncached quad-mask variants during play](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs). LARP_SCRATCH_ASYNC=1 restricts in-play quad-mask creation to usable cached blobs. A miss leaves the base pipeline drawing whole for the session, which may change dithered edges. First use records the variant for the next warmup. Default off. Preserve the manifest race retry, recorder spans, resident builds and existing driver counters. Scope the policy to one worker call even on unwind. Include fake-driver and nesting tests. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Report pipeline costs after world entry

[Patch 248](../patches/DILIH/compat-main/248-playstat.patch) adapts [DILIH's report pipeline costs after world entry](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make/playstat.rs). With LARP_CACHE_LISTS_ON_UPDATE=keep or trim, report entry and cumulative activity at 1, 3, 5 and 10 minutes. Use the host’s primary unready count rather than claiming a dropped draw. Include all three title wait scopes in the 20 ms count. Preserve LarpCity’s newest-frame budget and worker ownership checks, which already cover the donor budget fix and worker boost. No additional scheduler lock or priority override. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Protect depth and visibility pipelines from budget skips

[Patch 249](../patches/DILIH/compat-main/249-cull-first.patch) adapts [DILIH's protect depth and visibility pipelines from budget skips](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cullfirst.rs). LARP_CULL_FIRST defaults on. Match compute and pixel programs by container name once. Protect the culling chain from LARP_SKIP_PIPELINES and wait for it even when the ordinary budget is exhausted. This trades a possible first-use wait for correct indirect draw counts. Set LARP_CULL_FIRST=0 to restore normal budget and skip handling. Include donor classification tests. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Export cached pipeline keys for offline Atlas analysis

[Patch 250](../patches/DILIH/compat-main/250-atlas-keydump.patch) adapts [DILIH's export cached pipeline keys for offline atlas analysis](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/keydump.rs). The ignored keydump test reads LARP_KEYDUMP_DIR and requires a new TSV path in LARP_KEYDUMP_OUT. Use cargo test -p larp-gpu --release --lib keydump -- --ignored --nocapture. Use the current catalog reader, fixed-width shader hashes and the live quad key function. Keep the output private. No runtime cache writes or test output in source control. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Bound the optional stall watcher to the mapped image

[Patch 251](../patches/DILIH/compat-main/251-stall-feed.patch) adapts [DILIH's bound the optional stall watcher to the mapped image](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/stallfeed.rs). LARP_FEED_ON_STALL is off by default. The report mode only logs. With 1 or on, after ten seconds without a frame, increment the recognized build’s heartbeat once per second only while a layer wait is open, up to 300 increments per stall. This can delay a real hang report. Keep the image alive and join the watcher on exit or startup failure. Include parser and shutdown tests. No shader or pipeline cache change.

### Share biased shadow pipelines on supported command lists

[Patch 252](../patches/DILIH/compat-main/252-dynamic-depth-bias.patch) adapts [DILIH's share biased shadow pipelines on supported command lists](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/host.rs). DILIH via larp frontier RC1 and DelusionFix/CNF. `LARP_DYNAMIC_DEPTH_BIAS=1` opts into shared shadow pipelines on a live OPTIONS16 device with list9. Reapply changed bias even for successive draws sharing a PSO. Keep static state for unsupported devices, inexact or nonfinite bias, or a healthy driver refusal. Dynamic keys carry a separate tag. Check shadows on supported hardware before enabling by default. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Defer root creation on exact warm graphics and mesh hits

[Patch 253](../patches/DILIH/compat-main/253-warm-root-skip.patch) adapts [DILIH's defer root creation on exact warm graphics and mesh hits](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/blobs.rs). DILIH via [#1925](https://github.com/larpcity/larp/pull/1925). `LARP_WARM_ROOT_SKIP=1` checks the exact blob key before requesting a shared device root during blob-only warmup. Preserve manifest names and let the existing pending worker count each pass once. Compute and resident requests continue to materialize. The switch alone leaves identities unchanged. Startup benefit remains unmeasured. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Retry a refused compute pipeline on a fixed-wave device

[Patch 254](../patches/DILIH/compat-main/254-compute-retry.patch) adapts [DILIH's retry a refused compute pipeline on a fixed-wave device](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/mod.rs). Follow [DILIH’s retry](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/host.rs) only after refusal. Check device health and actual wave limits, remove a redundant wave pin in both DXIL and PSV, and reject any binding change. Retry bytecode bypasses the normal translation cache and has a distinct PSO key. `LARP_REFUSE_PIPELINES=<16-hex-hash>[:all],...` injects first or both refusals for isolated testing only, unset by default. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Isolate simultaneous image publications

[Patch 255](../patches/DILIH/compat-main/255-loader-per-writer.patch) adapts [DILIH's isolate simultaneous image publications](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-loader/src/windows.rs). DILIH 7a4f0018b. LarpCity already separates processes. `LARP_STAGE_PER_WRITER=1` also separates concurrent calls within one process. Retain default per-process names, Unicode filenames, cleanup and acceptance of a competing identical image. Added a concurrent publication test. No shader or pipeline cache change.

### Reuse descriptor records within one list

[Patch 256](../patches/DILIH/compat-main/256-table-entry-cache.patch) adapts [DILIH's reuse descriptor records within one list](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/draw/entrycache.rs). Atlas Loom C61 via DILIH. `LARP_ENTRY_CACHE=1` optionally caches up to 512 entries per active list state. Preserve LarpCity’s slot type and incremental owed-work accounting. Recheck generation counts on reads, never share list-owned views, and invalidate on release, reset, heap, staging or list changes. Per-frame counts use the existing card report. Retain donor tests and add cross-context coverage. No shader or pipeline cache change.

### Pipeline and presentation overlap on the pinned main revision

- [Pipeline workers](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/pipeline/make.rs) already boost a worker whose pipeline a caller needs. The frame budget belongs to the newest frame. Older requests cannot spend or restore time in a newer budget. Keep these host behaviors without duplicating DILIH’s `LARP_PIPELINE_WAIT_BOOST` or `LARP_PIPELINE_BUDGET_FIX`.
- [The presentation copy](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/host.rs) already has a dedicated submission path. Keep the submit guard, texture dependencies on compute and ordered flight tracking in `execute_own`. DILIH’s [short path](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/presentfast.rs) also handles donor-specific preparatory work. Recheck those dependencies if presentation starts carrying title work. No `LARP_PRESENT_FAST` override is needed for the existing host path.

### Configure sparse geometry mapping granularity

[Patch 257](../patches/DILIH/compat-main/257-geometry-chunk.patch) adapts [DILIH's configure sparse geometry mapping granularity](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pieces.rs). nerr-kodachrome patch 15 via DILIH. `LARP_GEOMETRY_CHUNK_MB=1` trades more tile mappings for less unused space in large reserved geometry buffers. Keep 4 MiB for unset, `4` or invalid values. The donor parser test checks the supported sizes and tile alignment. No change to committed allocations. No shader or pipeline cache change.

### Recover off-grid typed shader views

[Patch 258](../patches/DILIH/compat-main/258-exact-byte-srv.patch) adapts [DILIH's recover off-grid typed shader views](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/byteviews.rs). DILIH via LarpCeption f23fa82 and NoxVI. `LARP_SRV_EXACT_OFFSET=1` tries a byte-offset SRV only when the normal typed view lacks an aligned alias. Requires byte views enabled, Device15 and OPTIONS22 support. Retain the existing null fallback on refusal. Validate format and clip whole elements to the actual allocation with overflow tests. This uses the same device method and lifetime rules as ordinary byte views. No shader or pipeline cache change.

### Index changed heap ranges

[Patch 259](../patches/DILIH/compat-main/259-heap-watch-index.patch) adapts [DILIH's index changed heap ranges](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heappass.rs). LarpCeption 53abddc and f4064c7 via DILIH. `LARP_FAST_HEAP_PASS=1` selects a tiered watch index instead of scanning every range. Keep the existing shared span snapshot, unchanged-slot check, pass completion stamp and final slot deduplication. The index replaces the linear slot map in this mode. Added a move and release test beside the donor’s randomized comparison. Disabled by default. No shader or pipeline cache change.

### Batch deferred heap refresh requests

[Patch 260](../patches/DILIH/compat-main/260-heap-refresh-batch.patch) adapts [DILIH's batch deferred heap refresh requests](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/heapspans.rs). DILIH’s `LARP_FAST_HEAP_PASS=1` also submits due spans under one deferred-list lock after dropping the heap lock. Use LarpCity’s existing span snapshot and atomic whole-refresh stamp. Retain per-copy ownership, open-write tracking and refresh deduplication. Diagnostics builds keep individual instrumented requests. Disabled by default. No shader or pipeline cache change.

### Share held buffer snapshots across heap passes

[Patch 261](../patches/DILIH/compat-main/261-heap-held-snap.patch) adapts [DILIH's share held buffer snapshots across heap passes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/heapspans.rs). LarpCeption f4064c7 via DILIH. `LARP_HEAP_HELD_SNAP=1` requires `LARP_FAST_HEAP_PASS=1` and a non-diagnostics build. Publish immutable 64-bucket sets for copies only held. Refresh affected buckets from the existing span map, keep open-write notifications and include sets in both queue overlap checks and submission lifetime tracking. Retain donor randomized checks and add a deferred-release and bidirectional overlap test. Off by default. No shader or pipeline cache change.

### Scope the in-flight compare barrier to flags

[Patch 262](../patches/DILIH/compat-main/262-scoped-differs-barrier.patch) adapts [DILIH's scope the in-flight compare barrier to flags](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/scopedbarrier.rs). Atlas Loom C69B via DILIH. `LARP_SCOPED_DIFFERS_BARRIER=1` orders the compare output read by the fetch. Preserve the global barrier before the compare and the default global barrier between dispatches. Release the optional resource reference after recording. Validate on hardware before enabling by default. No shader or pipeline cache change.

### Reuse packed index block storage per thread

[Patch 263](../patches/DILIH/compat-main/263-packed-index-scratch.patch) adapts [DILIH's reuse packed index block storage per thread](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/bvh.rs). Read the header in one call and reuse DILIH’s per-thread record storage. Preserve [#2282](https://github.com/larpcity/larp/pull/2282) unconditionally, including all 131,071 possible blocks and conservative sizing after an unreadable record range. No 4,096-block truncation switch. A nested read gets private storage. Added a nested-read test alongside the existing size tests. No shader or pipeline cache change.

### Reuse ray tracing work buffers after list reset

[Patch 264](../patches/DILIH/compat-main/264-rt-lean.patch) adapts [DILIH's reuse ray tracing work buffers after list reset](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/rt.rs). DILIH 1.4.1 credits LarpCeption 7dbdce8 and a521335. LARP_RT_LEAN defaults on. Size the live table from its predecessor and retain LarpCity’s existing unique buffer holds and per-entry ranges. Pool decoded inputs, instance arrays and build scratch only after the owning list resets. Keep at most 32 spares totaling 64 MiB, bypassing requests over 32 MiB. Set LARP_RT_LEAN=0 for exact table sizing and fresh allocations. Includes switch and best-fit tests. No shader or pipeline cache change.

### Export position-fetch shader sources

[Patch 265](../patches/DILIH/compat-main/265-posfetch-export.patch) adapts [DILIH's export position-fetch shader sources](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/xtask/src/posfetch.rs). The host lacks DILIH’s xtask. Use `cargo run --locked -p larp --example posfetch610 -- <source-replace> <empty-output-replace>` to generate local developer sources. Reject unsupported reads, overflowing offsets and nonempty destinations. Preserve the three donor rewrite tests. The generated files stay outside Git. No shader or pipeline cache change.

### Build optional SM 6.10 replacements separately

[Patch 266](../patches/DILIH/compat-main/266-sm610-build.patch) adapts [DILIH's build optional sm 6.10 replacements separately](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/build.rs). Set `LARP_SHADERS_610_DIR` to the parent of the exported `replace` folder and `DXC_610` to the preview compiler executable. Build both heap layouts as applicable under `target/shader-replace-610`. Keep ordinary DXC, the SM 6.6 inventory and optional visual variants separate. This only adds optional build artifacts. Runtime selection and cache isolation follow separately.

### Separate native pipeline blobs by D3D12 runtime

[Patch 267](../patches/DILIH/compat-main/267-agility-blob-scope.patch) adapts [DILIH's separate native pipeline blobs by d3d12 runtime](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/blobs.rs). Use the device’s actual SDK version along with adapter, driver and PIX mode. Keep the existing Agility 620 directory. Other SDKs use separate cold directories, including SDK 722 and unknown SDK 0. Wine and translated shader identities are unchanged. Add the donor 620→722→620 isolation regression and pass the hardware test’s real device through the same path.

### Read hit positions from the bottom level on preview devices

[Patch 268](../patches/DILIH/compat-main/268-position-fetch.patch) adapts [DILIH's read hit positions from the bottom level on preview devices](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/posfetch.rs). Developer opt-in only. `LARP_RT_POSITION_FETCH=1` requests Agility 1.722.0-preview and experimental shader models in Windows Developer Mode. `LARP_SM610_SDK` can name the local directory containing D3D12Core.dll and d3d12SDKLayers.dll. Missing files are copied beside the executable into `D3D12-sm610` on request only. No SDK or shader files are included. Read the sibling `shader-replace-610` folder only when requested. Use it only after the driver reports SM 6.10 and RT tier 1.1. Keep position copies if any required variant is absent or a nested variant still reads them. A failed capability check keeps ordinary replacements, although the selected runtime may already be preview. Includes fallback, cost, flag and coverage tests. The existing per-entry key covers selected replacement bytes. Patch 267 isolates native runtime blobs.

### Trim empty screen dispatch parts

[Patch 269](../patches/DILIH/compat-main/269-screen-dispatch-parts.patch) adapts [DILIH's trim empty screen dispatch parts](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/indirect.rs). DILIH credits [Atlas C53](https://github.com/ciips/ATLAS/commit/6bb8a64). Live `LARP_INDIRECT_SPLIT` defaults on for nine screen-derived programs. Use the larger output or render dimensions, clear on reset and retain all four parts for unknown extents, content-driven programs and Q3 additions. Set 0 to execute all four. Includes size-grid, title-size and switch tests. The existing [#1477](https://github.com/larpcity/larp/pull/1477) clamp matches the donor fast shader after excluding comments and whitespace, so no redundant clamp switch. No shader or pipeline cache change.

### Expose the optional water resolve skip

[Patch 270](../patches/DILIH/compat-main/270-water-resolve-switch.patch) adapts [DILIH's expose the optional water resolve skip](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline.rs). DILIH via NoneNameDev/SomeRandomGame 82d9a95. The implementation only skips CS_TemporalResolve2_Water with explicit `LARP_SKIP_WATER_RESOLVE=1` or a matching `LARP_SKIP_PIPELINES` entry. Leave both unset in performance comparisons. Retain the culling exemption. Includes exact opt-in and duplicate tests. No shader or pipeline cache change.

### Clear the shallow-water targets at creation

[Patch 271](../patches/DILIH/compat-main/271-water-set-clear.patch) adapts [DILIH's clear the shallow-water targets at creation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/texevents.rs). DILIH credits larp-dan and DelusionalWizard’s DelusionFix v1.6.0. [Creation hook](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/copyback.rs) records the last ten targets on the creating thread. Zero the backing memory and feed the normal upload path before simulation. Missing targets retain their slots to avoid clearing an unrelated earlier object. Includes a set-boundary regression. Default on, `LARP_WATER_CLEAR=0` disables. Verify water startup on hardware. No shader or pipeline cache change.

### Publish filled texture levels at copy completion

[Patch 272](../patches/DILIH/compat-main/272-filled-levels.patch) adapts [DILIH's publish filled texture levels at copy completion](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/texevents.rs). DILIH 827990626 and NoneNameDev/SomeRandomGame 82d9a95. `LARP_FILLED_LEVELS` defaults on. Clamp placed views to available levels, invalidate staged copies, remake affected slots and revisit up to 256 incomplete textures every eight frames. `LARP_LEVELS_AFTER_COPY` defaults on. The worker stores its finding before the read settles. Publish first or coarser levels at submission, finer levels after the graphics fence completes. Retain host buffer retirement, diagnostics and batched slot lookup. Set either switch to 0 to disable that part. Includes boundary and publication-order tests. Verify late streams, address reuse and dependency ordering under load. No shader or pipeline cache change.

### Order geometry mappings after outstanding copy writes

[Patch 273](../patches/DILIH/compat-main/273-geometry-tiles-after-copy.patch) adapts [DILIH's order geometry mappings after outstanding copy writes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/sparse.rs). DILIH via larp-amd 4.6.1 and larp-frontier v2026.12.08-exp2. Wait on the graphics queue for earlier copy writes before changing geometry mappings on the same resource. Avoid a duplicate wait after unmaps. Preserve the [#3215](https://github.com/larpcity/larp/pull/3215) unconditional unmap wait and compute ordering, ordinary map fast path and post-map signal. `LARP_TILES_AFTER_COPIES=0` opts out only for new mappings. Expanded call-order and switch tests. Verify D3D12 message 1047 and queue latency on hardware. No shader or pipeline cache change.

### Prepare buffer views ahead of the first submission

[Patch 274](../patches/DILIH/compat-main/274-view-pass-ahead.patch) adapts [DILIH's prepare buffer views ahead of the first submission](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/viewpass.rs). DILIH ports dsvk/bandaid heapahead (GPL-3.0-or-later). With late submissions, LARP_VIEW_PASS_AHEAD defaults on, 0 keeps inline preparation and 1 adds statistics. LARP_VIEW_PASS_PRIORITY=above raises worker priority. LARP_VIEW_PASS_CATCHUP defaults on (0 disables it) to refresh slots written after the sweep. Keep held slots, drain before present, submit ahead of the first dependent list in either mode and prevent merges across that boundary. Speculative lists bypass the monotonic whole-refresh stamp so a discarded list cannot suppress an inline refresh. Check animated geometry, queue waits and frame-time tails on hardware. No shader or pipeline cache change.

### Release retired title buffer slots only while idle

[Patch 275](../patches/DILIH/compat-main/275-kept-buffer-sweep.patch) adapts [DILIH's release retired title buffer slots only while idle](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor/keptsweep.rs). LARP_KEPT_SWEEP=1 enables the optional DILIH buffer sweep (off by default). [#905](https://github.com/larpcity/larp/pull/905) was superseded after a stale generation snapshot could null a live view. Recheck the exact record and generation under its stripe, skip busy slots, retain texture and held slots and use the host’s typed/raw null builders. Adapt the first-bind gate and lifetime regression from larping-clanker’s [#2640](https://github.com/larpcity/larp/commit/83a47633), with the landing retry from [vanya890](https://github.com/larpcity/larp/commit/3f699f0a8a26b410a2ceb1b80b01d2856b0506b6). Never drain for a sweep. Continuous recording may delay reclamation. Verify descriptor reuse and GPU readback under load before enabling. No shader or pipeline cache change.

### Bound descriptor lifetime test subprocesses

[Patch 276](../patches/DILIH/compat-main/276-descriptor-test-deadline.patch) follows [the LarpCity #6491 review](https://github.com/larpcity/larp/pull/6491) for the preceding DILIH adaptation. Reuse the host’s 20-second timeout and concurrent pipe drains for the first-bind regression from [#2640](https://github.com/larpcity/larp/pull/2640). Child settings stay local to each test. No runtime change. No shader or pipeline cache change.

### Sweep an index of kept staging entries

[Patch 277](../patches/DILIH/compat-main/277-kept-view-index.patch) adapts [DILIH's sweep an index of kept staging entries](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor/stage.rs). LARP_KEPT_LIST_SWEEP=1 enables the GIMZZY active-entry lists for ordinary and placed views. By default the host retains its incremental page sweep. Both paths share the host’s range retirement and batched releases, including [#6491](https://github.com/larpcity/larp/pull/6491). An entry busy at sweep time stays listed. Its next making can insert it again after retirement. This switch is independent of the title-slot sweep. No shader or pipeline cache change.

### Reuse identical input views and read staged hits concurrently

[Patch 278](../patches/DILIH/compat-main/278-record-pack.patch) adapts [DILIH's reuse identical input views and read staged hits concurrently](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/draw/iacache.rs). LARP_RECORD_PACK=1 (Atlas C48 after VIKit d50d6df8) skips redundant vertex and index bindings after the host’s input-key checks. The list still retains each buffer and refreshes its bytes. Forget bindings on a list change, reset, table release and rectangle expansion. Shared placed views use read/write locks, with concurrent clean hits only when enabled. Misses and changes still recheck under the write lock. Default off. No shader or pipeline cache change.

### Keep idle write-combined pages within a budget

[Patch 279](../patches/DILIH/compat-main/279-wc-keep.patch) adapts [DILIH's keep idle write-combined pages within a budget](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/wcdemand.rs). Port the GIMZZY page cache via DILIH. LARP_WC_KEEP defaults on (0 or off disables), LARP_WC_KEEP_MB defaults to 64 and caps at 65536 MiB. Oldest idle ranges retire first. Preserve LarpCity #3328 live-range credits and failed-commit protection. Skip the host commit only for fully known pages, reset the bitmap on reservation and report reuse and trim safety on the existing reporting path. Includes range splitting, age and bitmap tests. No shader or pipeline cache change.

### Simulate conservative compute retries offline

[Patch 280](../patches/DILIH/compat-main/280-offline-conservative.patch) adapts [DILIH's simulate conservative compute retries offline](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/translate.rs). Use `larp translate --conservative` with matching `LARP_HOST_MIN_WAVE` and `LARP_HOST_MAX_WAVE` values (for example 32). Each worker omits only a redundant pin. A missing limit or variable wave width preserves pins. Runtime retries still use device limits. Includes command-line and scoped wave tests. The shared emitter source participates in the shader fingerprint and can require retranslation.

### Guard optional task graph join diagnostics

[Patch 281](../patches/DILIH/compat-main/281-join-wake.patch) adapts [DILIH's guard optional task graph join diagnostics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/joinwake.rs). From [DILIH #363](https://github.com/RicerBoy/DropItLikeItsHot/pull/363) via LarpCeption 274567a and GimzzyLarp V4. `LARP_JOIN_WAKE` defaults off. `report` samples queue and worker snapshots without waking workers, with `LARP_JOIN_WAKE_MS` default 12 (1–1000). Sampling costs host reads and rejects unreadable or changed pool headers. Player mode refuses `1` and `all` because of reported crashes. The donor developer override remains unsafe and must stay out of benchmarks. Check exact image and sites before installation. Includes mode, warning and snapshot tests. No shader or pipeline cache change.

### Bound small CPU heap page retention

[Patch 282](../patches/DILIH/compat-main/282-heap-l-keep.patch) adapts [DILIH's bound small cpu heap page retention](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/heapkeep.rs). Port the GIMZZY experiment via [DILIH #239](https://github.com/RicerBoy/DropItLikeItsHot/pull/239). `LARP_HEAPL_KEEP=1` is opt-in. Retain mappings until `LARP_HEAPL_KEEP_REGIONS` (256, range 1–480) or `LARP_HEAPL_KEEP_MB` (64 MiB, range 1–65536) is reached. Keep the original allocation fallback and check the image, site and release signatures. Sample the free list under its lock and report on the existing callback. Includes limit and site tests. The donor observed no benefit with an exhausted free list. Leave off for comparisons. No shader or pipeline cache change.

### Protect pending submission readers from early heap copies

[Patch 283](../patches/DILIH/compat-main/283-early-feed-fifo.patch) adapts [DILIH's protect pending submission readers from early heap copies](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/submitahead.rs). Compatibility fix for [LarpCity #6200 review](https://github.com/larpcity/larp/pull/6200) and the DILIH FIFO. A popped call can still be preparing a read before the host submission counter advances. Under the submission lock, defer the optional early drain if the FIFO is busy or its pushed and completed counts differ. Never wait on the FIFO lock. Normal submission still drains. Includes an isolated worker test and an adapter test with a reader held after dequeue. No extra switch. No shader or pipeline cache change.

### Fill exclusive upload slices after releasing the feed lock

[Patch 284](../patches/DILIH/compat-main/284-heapfeed-unlocked.patch) adapts [DILIH's fill exclusive upload slices after releasing the feed lock](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapfeed.rs). Adapt GIMZZY’s unlocked uploads and [DILIH’s LarpCeption wait policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapfeed/takewait.rs). `LARP_HEAPFEED_UNLOCKED` defaults on, `0` disables. Only private slices on the single-lock path qualify. Preserve initial fill, sharded lanes, diagnostic snapshots, direct-store stripes and [#936](https://github.com/larpcity/larp/pull/936) small-write scratch. Both send paths detach in order and wait outside the lock before releasing arena credits or exposing copies. `LARP_HEAPFEED_WAIT=block` selects a short spin then a condition variable instead of the default spin and yield. Includes concurrent overlap and wake tests. No shader or pipeline cache change.

### Skip per-announcement clock reads in the single-lock feed

[Patch 285](../patches/DILIH/compat-main/285-heapfeed-trim.patch) adapts [DILIH's skip per-announcement clock reads in the single-lock feed](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heapfeed.rs). Port dsvk/bandaid via DILIH. `LARP_TRIM` defaults on. `LARP_TRIM=0` restores timing around each single-lock announcement. Keep sharded and drain timing in either mode and label what the diagnostic line actually measures. Upload contents and ordering are unchanged. No shader or pipeline cache change.

### Limit retained command list container capacity

[Patch 286](../patches/DILIH/compat-main/286-list-retention-limit.patch) adapts [DILIH's limit retained command list container capacity](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host.rs). Follow [DILIH #202](https://github.com/RicerBoy/DropItLikeItsHot/pull/202) for `LARP_LIST_KEEP_KB`. The default drops from 256 to 64 KiB per reusable container. Set 256 to compare or 0 to discard nonempty capacity. Larger allocations can recur during recording. Retain [#2416](https://github.com/larpcity/larp/pull/2416) TLS cleanup and reentrancy. Isolate sizing tests from external limits and check overflow saturation. No shader or pipeline cache change.

### Allow host module resolution outside the cache lock

[Patch 287](../patches/DILIH/compat-main/287-host-load-unlocked.patch) adapts [DILIH's allow host module resolution outside the cache lock](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/host.rs). `LARP_HOST_LOAD_UNLOCKED=1` opts into DILIH c719d0cf2 lock ordering to avoid an inversion with Windows loader callbacks. Retain [LarpCity #2027](https://github.com/larpcity/larp/pull/2027) bare-name checks and the shared System32 loader. Recheck publication after loading. Concurrent misses can acquire additional process-lifetime module references. Includes reentrant resolution, cache-hit and retry coverage. No shader or pipeline cache change.

### Start GPU queue clocks on demand

[Patch 288](../patches/DILIH/compat-main/288-card-clock-demand.patch) adapts [DILIH's start gpu queue clocks on demand](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host.rs). Follow [DILIH #363](https://github.com/RicerBoy/DropItLikeItsHot/pull/363). Skip clock fences, signals and watcher threads until a panel, card timing, GPU recording, Tracy or debug logging requests them. `LARP_CARD_CLOCK=always` restores first-send timing. Once active the clock stays active. Preserve LarpCity’s unknown busy share when no samples exist. Includes a fresh-process override test. No shader or pipeline cache change.

### Rank GPU work by pipeline and target

[Patch 289](../patches/DILIH/compat-main/289-gpu-profiler.patch) adapts [DILIH's rank gpu work by pipeline and target](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/gpuprof.rs). Set `LARP_GPU_PROF=1` to collect GPU timestamps and rank up to 300 rows per ten-second window. Disabled by default. Includes draw target dimensions and formats, dispatch counts and group sizes, and shader tags. Cached resource labels are approximate. Card timing summaries share the reporting window when enabled together. Retains recorder handoff timing. No shader or pipeline cache change.

### Separate selected draws from subsequent GPU work

[Patch 290](../patches/DILIH/compat-main/290-card-split.patch) adapts [DILIH's separate selected draws from subsequent gpu work](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cardzones.rs). Port Nipeno’s draw timing from DILIH. With GPU sums enabled through `LARP_CARD_TIMES=1`, set `LARP_CARD_SPLIT` to comma-separated shader hashes to bracket matching direct, indexed and indirect draws. The default empty list avoids extra lookups. Use a nonblocking pipeline peek on prepared draws and only log the first twelve split endings after releasing the sums lock. No shader or pipeline cache change.

### Attribute barriers and list closing separately from draws

[Patch 291](../patches/DILIH/compat-main/291-card-title-marks.patch) adapts [DILIH's attribute barriers and list closing separately from draws](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/list.rs). Preserve Nipeno’s ten non-draw markers and both list-close markers from DILIH when card timing is active. Separate barrier, transfer, clear, resolve, deferred fill and texture restoration costs from preceding shader stretches. Keep existing profiler and recorder hooks. No new switch. No shader or pipeline cache change.

### Make console cache writeback optional on the fed heap

[Patch 292](../patches/DILIH/compat-main/292-writeback-skip.patch) adapts [DILIH's make console cache writeback optional on the fed heap](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/heap_events.rs). DILIH’s port of [LarpCeption c884a22](https://github.com/larpalpatin/LarpCeption/commit/c884a225cdab2f5ba8c9a623c6b15b9cd7d00c87). `LARP_WRITEBACK_SKIP=1` skips the cache-line loop after publishing the range and updating job marks. Disabled by default. When heap feeding is off the original function always runs. No shader or pipeline cache change.

### Allow a process execution speed request under Windows

[Patch 293](../patches/DILIH/compat-main/293-process-qos.patch) adapts [DILIH's allow a process execution speed request under windows](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/runtime.rs). Port the dsvk/bandaid process option from DILIH. `LARP_QOS=high` asks Windows to disable execution speed throttling for the current process. The log records the request only. Unset or other values preserve the existing timer behavior. No affinity or system-wide changes. No shader or pipeline cache change.

### Select a hardware adapter by DXGI index or name

[Patch 294](../patches/DILIH/compat-main/294-adapter-selection.patch) adapts [DILIH's select a hardware adapter by dxgi index or name](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host.rs). Use `LARP_D3D12_ADAPTER` for a zero-based DXGI enumeration index or case-insensitive name substring. A matched adapter must pass device creation and enhanced-barrier checks. Missing or unmatched selections preserve [#852](https://github.com/larpcity/larp/issues/852) and its high-performance selection log. Keep vendor tracking and frame-generation adapter identity. Changing adapters selects that device’s own pipeline blobs. No shader or pipeline cache change.

### Offer Windows file caching for read-only title handles

[Patch 295](../patches/DILIH/compat-main/295-buffered-file-reads.patch) adapts [DILIH's offer windows file caching for read-only title handles](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/files/opens.rs). Port GIMZZY via larp-frontier and DILIH, including the flag and access tests. `LARP_FILES_BUFFERED=1` or `on` permits cached reads and requests sequential access unless random access is specified. Default off. Preserve DirectStorage flags, writable handles, caller-owned extended parameters and upstream’s mounted-drive mask. No shader or pipeline cache change.

### Index heap buffer watch ranges for changed slots

[Patch 296](../patches/DILIH/compat-main/296-watch-index.patch) adapts [DILIH's index heap buffer watch ranges for changed slots](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/draw/watches.rs). Port the Nerr range index and tests from DILIH. `LARP_WATCH_INDEX=1` selects ordered lookups for ranges up to 1 MiB and checks longer ranges separately. Disabled by default. Name each watch only once across disjoint changes. The existing `LARP_FAST_HEAP_PASS=1` index still takes precedence and maintains its own slots. No shader or pipeline cache change.

### Protect shared shaders and active pipeline sets during pruning

[Patch 297](../patches/DILIH/compat-main/297-inactive-blob-policy.patch) adapts [DILIH's protect shared shaders and active pipeline sets during pruning](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-pipeline/src/prune.rs). Adapt cleanup to the shared LarpCity layout. Never delete shader shards, directories, unmarked sets or the newest sets. Readers share a marker lock. Cleanup requires an exclusive lock, a recognized driver folder and a matching blob name, header and length. Inactive sets and their entries must both be idle for 60 days or seven days under pressure from the 24 GiB soft cap. Retain unknown files and reparse points. Shader and pipeline keys stay unchanged.

### Run automatic cache pruning only with an active default store

[Patch 298](../patches/DILIH/compat-main/298-cache-prune-worker.patch) adapts [DILIH's run automatic cache pruning only with an active default store](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/cache_prune.rs). Use the process-wide blob store lease in gameplay and precompile. If it cannot be acquired, retain blobs in memory. Only gameplay starts the low-priority sweep after two minutes. It skips custom pipeline paths and unopened stores. `LARP_CACHE_PRUNE=0` or `off` disables automatic cleanup, `dry` previews it and the default enables it. `LARP_CACHE_MAX_GB` specifies the soft limit in GiB (24 by default, 0 disables pressure trimming). `larp clean-cache --dry` previews cleanup and `larp clean-cache` explicitly runs it unless dry mode is set. Active shared shaders stay untouched. No cache key changes.

### Allow striped first-bind locks under explicit opt-in

[Patch 299](../patches/DILIH/compat-main/299-striped-global-tables.patch) adapts [DILIH's allow striped first-bind locks under explicit opt-in](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/hooks.rs). Port GIMZZY’s 64 locks and the DILIH nesting rule. The default and deferred-list paths keep a single lock. `LARP_GLOBAL_TABLE_LOCKS=64` permits parallel first binds by block. **Experimental:** a nested lower stripe still busy after 4,000 attempts runs unlocked and warns once. This avoids waiting in a cycle but can race with a writer. Leave unset for serialized updates. No shader or pipeline cache change.

### Keep software structure walks on explicit request

[Patch 300](../patches/DILIH/compat-main/300-software-rt-walks.patch) adapts [DILIH's keep software structure walks on explicit request](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/sites.rs). Port the DILIH translator switch after gleb4456 via larp-frontier. `LARP_SOFTWARE_RT=1` or `on` leaves original structure walks in translated programs and suppresses the corresponding site contribution to their rule digests. Off by default. This applies to translation only. It does not bypass device admission checks or replace a supplied shader. Performance and rendering on pre-DXR hardware remain unverified. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Check shader requirements against reported device capabilities

[Patch 301](../patches/DILIH/compat-main/301-device-capability-report.patch) adapts [DILIH's check shader requirements against reported device capabilities](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/hostcaps.rs). Preserve LarpCity startup checks. After admission, log missing capabilities and check selected DXIL feature flags before pipeline creation on limited hardware, including replacement retries. `LARP_PRETEND_GPU=pascal` (also `1080ti` or `gtx1080ti`) simulates missing mesh, inline ray queries, barycentrics, stencil reference, GPU upload heaps, byte-offset views, heap tier 2 and DLSS. It caps the memory budget at 10,496 MiB. Off by default. This tests feature selection, not GPU speed. No shader or pipeline cache change.

### Gate NVIDIA features by selected adapter

[Patch 302](../patches/DILIH/compat-main/302-vendor-features.patch) adapts [DILIH's gate nvidia features by selected adapter](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/vendor.rs). Use the existing host adapter query, driver summary, wave controls and cached NGX probe for DILIH device and memory classification. Decline DLSS before loading NGX on known non-NVIDIA Windows adapters. Preserve Wine and unknown adapter probing, plus the Pascal simulation guard. No shader or pipeline cache change.

### Separate DLAA and upscaling defaults by GPU family

[Patch 303](../patches/DILIH/compat-main/303-dlss-card-presets.patch) adapts [DILIH's separate dlaa and upscaling defaults by gpu family](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). Apply DILIH preset E on RTX 20/30, M for upscaling and K for DLAA elsewhere. Explicit LARP_DLSS_PRESET values still control both, including M on the comparison fixture. Retain [upstream validation and architecture detection](https://github.com/larpcity/larp/pull/6611) and keep Ray Reconstruction hints independent. The upstream RTX 3080 native result for E versus K was within run variance. No shader or pipeline cache change.

### Apply DILIH frame generation limits to NGX and Streamline

[Patch 304](../patches/DILIH/compat-main/304-generation-card-limits.patch) adapts [DILIH's apply dilih frame generation limits to ngx and streamline](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Match DILIH 2x through 4x options. Hold RTX 20/30 DLSS to 2x, warn when RTX 40 exceeds 2x and accept LARP_FG_UNLOCK_CAP=2 to cap it. Below 10 GiB cap all generators at 2x unless LARP_FG_SMALL_CARD_ANY=1 is explicitly set for testing. Reapply after late provider loads. The comparison fixture keeps frame generation off. No shader or pipeline cache change.

### Reserve presentation buffers from the startup offer

[Patch 305](../patches/DILIH/compat-main/305-generation-swap-buffers.patch) adapts [DILIH's reserve presentation buffers from the startup offer](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Use the DLSS or selected MVFG startup offer to size the host swap chain, retaining that count on resize. As in DILIH this can reserve extra buffers even with FG initially off. Keep LARP_SWAP_BUFFERS as a minimum, Wine UMA handling and the separate Streamline proxy count. No shader or pipeline cache change.

### Rotate depth and motion-vector copies for frame generation

[Patch 306](../patches/DILIH/compat-main/306-generation-input-rotation.patch) adapts [DILIH's rotate depth and motion-vector copies for frame generation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Use four pairs in turn instead of immediately reusing one. The optional live LARP_FG_COPIES_FREE_ONLY=1 prefers unheld pairs up to six, then warns once and reuses in turn when all are held. This follows DILIH and Vodka 0.5.2 and is not a GPU fence guarantee. Keep in-flight references on resize. Use stack storage for the bounded selection scan. No shader or pipeline cache change.

### Gate the experimental title TAA bypass on a working external upscaler

[Patch 307](../patches/DILIH/compat-main/307-external-taa-bypass.patch) adapts [DILIH's gate the experimental title taa bypass on a working external upscaler](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings.rs). Port DelusionFix v1.6.0 via DILIH. LARP_BYPASS_GAME_TAA=1 only overrides an implicit positive TAA setting with a usable external upscaler. Respect explicit picks and queued resets. Default off. Switching back to the title upscaler after bypass may leave TAA off until restart. No shader or pipeline cache change.

### Reset only for the active upscaler scale

[Patch 308](../patches/DILIH/compat-main/308-upscaler-reset-key.patch) adapts [DILIH's reset only for the active upscaler scale](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). Use the active scale in the reset key to avoid resetting the title when only an inactive upscaling mode changes. Keep the host ratio hooks and exact integer comparison for the distinct default and explicit two-thirds output sizes. Provide the effective title scale for the TAA path. No shader or pipeline cache change.

### Route title render scale through the existing host size hooks

[Patch 309](../patches/DILIH/compat-main/309-title-scale-setting.patch) adapts [DILIH's route title render scale through the existing host size hooks](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-game/src/settings.rs). Add LARP_TAA_SCALE for the title upscaler with named fractions or decimal values from 0.33 to 1. Use the host render and resolve size hooks instead of a fixed image address. Preserve the console default when unset and apply menu changes at frame reset. DLSS and FSR keep independent render sizes. No shader or pipeline cache change.

### Align localized frame generation descriptions with the effective ceiling

[Patch 310](../patches/DILIH/compat-main/310-generation-localized-limits.patch) adapts [DILIH's align localized frame generation descriptions with the effective ceiling](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Correct the localized rate descriptions for the DILIH four-times ceiling, including the startup option and generator selector. Retain existing translation keys. No shader or pipeline cache change.

### Share bound table views between temporal passes and diagnostics

[Patch 311](../patches/DILIH/compat-main/311-shared-table-views.patch) adapts [DILIH's share bound table views between temporal passes and diagnostics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor.rs). Move the existing diagnostic table view and texture lookup to the descriptor module for use by the title TAA and ambient passes in release builds. Preserve the same lookup and list bounds. No extra dispatch-time scan unless a consumer requests it. No shader or pipeline cache change.

### Supply generation inputs and sharpening from the title temporal pass

[Patch 312](../patches/DILIH/compat-main/312-title-temporal-consumers.patch) adapts [DILIH's supply generation inputs and sharpening from the title temporal pass](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/gametaa.rs). Identify the resolve once at shader creation. Pass the recording list directly, select depth and vectors, and skip sharpening when the output becomes history. LARP_GAME_TAA_VIEWS accepts output, vectors and depth slot/entry overrides. Use the settings menu to select title TAA with generation prepared. Explicit LARP_UPSCALER=off skips startup preparation in both sources. The fixed DLSS benchmark does not use the title pass. No shader or pipeline cache change.

### Select FidelityFX CAS for sharpening

[Patch 313](../patches/DILIH/compat-main/313-cas-sharpen.patch) adapts [DILIH's select fidelityfx cas for sharpening](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/sharpen.rs). `LARP_SHARPEN_MODE=cas` opts into AMD FidelityFX CAS for the existing sharpen pass. NIS remains the default, zero strength skips both, and FSR and DittoSR retain their own sharpening. Keep the localized NIS messages, separate SDR and HDR pipelines, and the MIT license for the AMD headers (trailing whitespace normalized). Mode parsing and constant packing passed isolated tests. Shader compilation checks are deferred to validation. No shader or pipeline cache change.

### Bound indirect light after screen probe resolution

[Patch 314](../patches/DILIH/compat-main/314-ambient-band.patch) adapts [DILIH's bound indirect light after screen probe resolution](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/ambient.rs). Default off. `LARP_AMBIENT_BAND=1` selects 0.7 to 1.5 times the screen estimate, or provide a lower and upper multiplier separated by a comma. `LARP_AMBIENT_SHARE` defaults to 0.8. `LARP_AMBIENT_CHROMA_SCRUB=1` clears extreme probe colors. Use `LARP_AMBIENT_BAND_LOG=1` to check descriptors before overriding `LARP_AMBIENT_BAND_VIEWS`. Restore title bindings after the extra dispatches. Isolated tests compiled all five entry points and the previous CAS and NIS shaders in both SDR and HDR. GPU behavior remains unverified. No shader or pipeline cache change.

### Track exposure readbacks by submission and fence

[Patch 315](../patches/DILIH/compat-main/315-exposure-readback.patch) adapts [DILIH's track exposure readbacks by submission and fence](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/copyback/exposure.rs). Keep the default read unchanged. `LARP_EXPOSURE_READ_LOG=1` counts read ages. For small float targets `LARP_EXPOSURE_READ_SYNC=wait` waits up to 4 ms for a write, while `hold` repeats the last value without waiting for up to two reads. Both use eight slots. Keep the host barrier scopes, footprint checks and allocation tracking. Allocate sequence storage only for tracked copies. Reject the device removal sentinel as a fence completion. Test late arrivals after slot reuse and exercise both policies with simulated completions. No shader or pipeline cache change.

### Refresh live photo readbacks behind texture writes

[Patch 316](../patches/DILIH/compat-main/316-photo-readback.patch) adapts [DILIH's refresh live photo readbacks behind texture writes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/copyback/buffers.rs). By default, recopy a live photo target when the submission writes it after the original copy point. `LARP_PHOTO_COPY_BEHIND=0` keeps only the original copy. Preserve checked item pitch and subresource math, deduplicate barriers across both source sets and retain host queue scopes. A weak allocation reference prevents matching recycled texture addresses. Inspect sampled buffers at retirement, so the log describes the retired bytes only. Isolated selection and 256 barrier overlap cases passed. No shader or pipeline cache change.

### Retry stalled frame generation after a pause

[Patch 317](../patches/DILIH/compat-main/317-fg-resume.patch) adapts [DILIH's retry stalled frame generation after a pause](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/fgresume.rs). DILIH credits the two-present recovery pattern to Vodka (skuza-oss). Keep recovery state with the owning presenter. After 90 unsuccessful world frames, retire the old feature behind its fence and retry with bounded backoff. Release empty heaps only under pressure. Ten frames without the world reset the retry budget. `LARP_FG_RESUME=0` restores the earlier failure policy. This patch connects the layer and FSR proxy, leaving Streamline and Skodar integration for subsequent patches. It does not enable frame generation. Isolated pause, rearm and retirement checks passed with simulated presentation. No shader or pipeline cache change.

### Validate Streamline state on a memory warning

[Patch 318](../patches/DILIH/compat-main/318-streamline-state.patch) adapts [DILIH's validate streamline state on a memory warning](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/streamline.rs). Use the existing LarpCity Streamline API and fallback counts. With recovery enabled, accept option updates that return the out-of-VRAM warning. Count frames or query capacity on that warning only when the driver filled the state. `LARP_FG_RESUME=0` requires success as in DILIH. Test both modes with empty and populated states, success, warnings and errors. No shader or pipeline cache change.

### Recover Streamline generation on returning to the world

[Patch 319](../patches/DILIH/compat-main/319-streamline-resume.patch) adapts [DILIH's recover streamline generation on returning to the world](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Carry DILIH’s pause reasons through the existing before/after present hooks. Immediate readbacks skip generation. Retry after 90 valid world presents with no generated frames, then every 900 after three attempts. With `LARP_FG_RESUME=0` stop at three attempts. With recovery enabled reset camera history and release empty heaps if Streamline warned about memory. Preserve the host exception for external OptiScaler counts. Isolated policy and ABI tests passed. A separate simulated provider returned a populated memory warning, switched off at 90 and resumed at two shown frames. No real proxy was loaded. No shader or pipeline cache change.

### Correlate frame generation timeouts with device removal

[Patch 320](../patches/DILIH/compat-main/320-fg-timeouts.patch) adapts [DILIH's correlate frame generation timeouts with device removal](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/fg_hang.rs). Capture fence, flush and pacer timeout warnings before log rate limiting. Append the count and elapsed time only for a timeout within 60 seconds of device removal, preserving the actual device error and DRED evidence. Concurrent callbacks cannot move the timestamp backwards. A timeout alone does not establish the cause of removal. Checked matching, stale events and recent marking in isolation. No shader or pipeline cache change.

### Share the host Streamline loader with Skodar

[Patch 321](../patches/DILIH/compat-main/321-skodar-backend.patch) adapts [DILIH's share the host streamline loader with skodar](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/skodar.rs). Stage DILIH’s Darner-derived Skodar implementation as a separate backend under `slfg`. Reuse the host ABI, loader, signature verification, wide strings and device limits. Preserve the project identifier shared with NGX. The Darner state-warning test and Skodar count and retry tests are included. The backend is connected in subsequent patches. No vendor runtime is bundled. Isolated tests used the Windows bindings and mocked loader services. No shader or pipeline cache change.

### Route Reflex markers and sleep through Skodar

[Patch 322](../patches/DILIH/compat-main/322-skodar-reflex.patch) adapts [DILIH's route reflex markers and sleep through skodar](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/reflex.rs). When Skodar provides the Reflex backend, send it the requested mode and its own markers even in Off mode. Keep the host `LARP_REFLEX_SLEEP=0` switch independent of marker delivery. No change to the native NVAPI or original Streamline dispatch when Skodar is unavailable. Mocked dispatch tests exercised Off, On and Boost with and without sleep. No shader or pipeline cache change.

### Skodar generator selection and limits

[Patch 323](../patches/DILIH/compat-main/323-skodar-selection.patch) adapts [DILIH's skodar generator selection and limits](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Add Skodar as generator 5 with a three-buffer request when ready. Refresh its limit after proxy creation, keep card limits and distinguish missing runtimes from failed active generators. Preserve the original four settings numbers. Includes selection tests. No shader or pipeline cache change.

### Skodar presentation and camera history

[Patch 324](../patches/DILIH/compat-main/324-skodar-present.patch) adapts [DILIH's skodar presentation and camera history](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Use a single interposer owner at startup and carry its queue and factory through swap-chain creation. Skodar tags the camera, motion, depth and HUD-free picture and leaves presentation to the host. Keep the last eight sets of tagged resources alive, reset history on resize and use the shared recovery controller. Includes a camera regression. The explicit host Streamline backend takes precedence. No shader or pipeline cache change.

### Skodar startup selection in settings and F10

[Patch 325](../patches/DILIH/compat-main/325-skodar-settings.patch) adapts [DILIH's skodar startup selection in settings and f10](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings.rs). Select Skodar before startup with frame_generator = skodar or LARP_FRAME_GENERATOR=skodar in user.env. Accept 5 and the older streamline spelling only for this selector. Keep LARP_FG_BACKEND=streamline distinct. Includes settings regressions and localized startup guidance. No shader or pipeline cache change.

### Optional Reflex sleep suppression during generation

[Patch 326](../patches/DILIH/compat-main/326-reflex-fg-sleep.patch) adapts [DILIH's optional reflex sleep suppression during generation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/reflex.rs). LARP_REFLEX_FG_NOSLEEP=1 skips sleep only while generated_each is positive. Keep the Reflex mode and markers, honor LARP_REFLEX_SLEEP=0 unconditionally and leave both settings implicit by default. The tradeoff can be an additional frame of input latency. From nerr-kodachrome patch 7 via DILIH. No shader or pipeline cache change.

### Generated-frame pacing history

[Patch 327](../patches/DILIH/compat-main/327-generation-interval.patch) adapts [DILIH's generated-frame pacing history](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Use the DILIH 4–100 ms sample bounds for the default 50/50 interval. LARP_FG_PACE_SMOOTH=1 instead weights history at 75 percent, bounds the new sample to 8–67 ms and limits generator input timing to 4–100 ms. Frame generation only. From SomeRandomGame via DILIH. No shader or pipeline cache change.

### Frame generation motion diagnostics

[Patch 328](../patches/DILIH/compat-main/328-generation-motion-flags.patch) adapts [DILIH's frame generation motion diagnostics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Optional GIMZZY motion flags via DILIH for NGX and the host Streamline backend. LARP_SLFG_CAMERA, LARP_SLFG_DILATED and LARP_SLFG_JITTERED accept 0 or 1 at startup. Leave unset to retain normal camera, dilation and per-frame jitter flags. Skodar has separate constants. No shader or pipeline cache change.

### Optional periodic frame reset

[Patch 329](../patches/DILIH/compat-main/329-periodic-frame-reset.patch) adapts [DILIH's optional periodic frame reset](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/periodic_reset.rs). LARP_FRAME_RESET_MINUTES=1..600 requests the normal frame reset on a timer for diagnosing blocky shadows. Any reset restarts the interval. Disabled by default because rebuilding render targets can itself hitch. Retains scale and upscaler change requests. No shader or pipeline cache change.

### Release VRAM accounting

[Patch 330](../patches/DILIH/compat-main/330-vram-line.patch) adapts [DILIH's release vram accounting](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/hostmem.rs). LARP_VRAM_LINE=1 prints memory accounting at info level even under budget. Keep the host budget source, 30-second rate limit and existing over-budget reporting. Disabled by default. No shader or pipeline cache change.

### Periodic host object accounting

[Patch 331](../patches/DILIH/compat-main/331-host-object-accounting.patch) adapts [DILIH's periodic host object accounting](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host.rs). LARP_OBJECTS_LINE sets the reporting period in seconds, 60 by default or 0 to disable. Reuse the host retirement entry and allocator counters. Sample cumulative creation and retirement totals without locking the retirement queues or resetting per-frame statistics. No shader or pipeline cache change.

### Correlate long presents with recent layer work

[Patch 332](../patches/DILIH/compat-main/332-hitch-notes.patch) adapts [DILIH's correlate long presents with recent layer work](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/hitch.rs). LARP_HITCH_MS sets the interval threshold, default 50 ms or 0 to disable. Report up to five gaps per second then summarize the rest. Associate pipeline waits of at least 20 ms, feature creation and reuse with the present window. A coincident event alone does not establish causation. Keep future notes for the next window and distinguish failed creation. From larp-frontier via DILIH. No shader or pipeline cache change.

### World-aware frame and cache summaries

[Patch 333](../patches/DILIH/compat-main/333-heartbeat.patch) adapts [DILIH's world-aware frame and cache summaries](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/heartbeat.rs). Report the first minute in the world separately, then five-minute windows of base frames with the slowest hundredth, gaps over 50 ms, memory and a startup settings fingerprint. Count translation failures from both shader cache entry points. These summaries supplement the recorder and do not change the benchmark window. No shader or pipeline cache change. Each base Present interval enters the summary exactly once.

### Optional bounded instance lookup

[Patch 334](../patches/DILIH/compat-main/334-view-finish-guard.patch) adapts [DILIH's optional bounded instance lookup](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/heap_events/view_guard.rs). Port the cnf-extras view guard via DILIH. LARP_VIEW_FINISH_GUARD=report records apparent misses and still runs the original fill. Value 1 skips a twice-missing instance for one view and frame, which can affect visibility. Disabled by default and restricted to the verified image and matching entry. Includes a synthetic lookup regression. No shader or pipeline cache change.

### Record-set hook panic handling

[Patch 335](../patches/DILIH/compat-main/335-hook-panic-policy.patch) adapts [DILIH's record-set hook panic handling](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/hookguard.rs). Carry the cnf-extras Rust panic policy for the record-set guard only. LARP_HOOK_CATCH=report records the panic and propagates it as by default. Value 1 allows fallback only where the original behavior remains available. Requires unwind support. Never catch calls into the title. No shader or pipeline cache change.

### Optional record-set overflow guard

[Patch 336](../patches/DILIH/compat-main/336-record-set-guard.patch) adapts [DILIH's optional record-set overflow guard](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/recguard.rs). LARP_RECSET_GUARD=report observes 16-bit capacity pressure. Value 1 compacts after dropping the oldest live records only near overflow. Off by default. Install last on known builds after checking the image ranges and expected bytes. Includes synthetic record walk and boundary checks. From cnf-extras via DILIH. No shader or pipeline cache change.

### Per-frame buffer view names

[Patch 337](../patches/DILIH/compat-main/337-view-shape-ring.patch) adapts [DILIH's per-frame buffer view names](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor/setnames.rs). LARP_VIEW_SHAPES=1 enables the DILIH ring for new per-frame placed buffers. LARP_VIEW_SHAPES_FRAMES defaults to 8 distinct frames before promotion (2 to 255). Off by default. Retain host ownerless limits, reserve one shape only when enabled, reject invalid epochs and retire exhausted slots. Pair the word copy with a release fence. From larp frontier and cnf-extras via DILIH. No shader or pipeline cache change.

### View table microbenchmark

[Patch 338](../patches/DILIH/compat-main/338-view-table-bench.patch) adapts [DILIH's view table microbenchmark](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/descriptor/viewbench.rs). Keep the DILIH ignored release timing for descriptor churn. Exercise host generation reads, second-chance eviction state and retirement of dual-resource views without live resources. Include a regression for stale references after reuse. Test only. No shader or pipeline cache change.

### Optional session power request

[Patch 339](../patches/DILIH/compat-main/339-keep-awake.patch) adapts [DILIH's optional session power request](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/keepawake.rs). LARP_KEEP_AWAKE=1 requests display and system availability until the run returns. Off by default. Keep the fallback on its owning thread and restore its previous execution state. The Windows power request test requires explicit opt-in. No benchmark display controls added. No shader or pipeline cache change.

### Game text and subtitle locale

[Patch 340](../patches/DILIH/compat-main/340-title-locale.patch) adapts [DILIH's game text and subtitle locale](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/language.rs). LARP_GAME_LANGUAGE takes precedence over game_language in settings.ini and F10 Picture on the next launch. Both the kernel locale query and XPackage use the same choice. Auto follows Windows. The layer UI language remains separate. From skuza-oss/vodka #231 and #137 via DILIH. No shader or pipeline cache change.

### Optional GPU tile-sort validation

[Patch 341](../patches/DILIH/compat-main/341-ray-tile-sort-test.patch) adapts [DILIH's optional gpu tile-sort validation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/raytiles.rs). Port the ignored DILIH sort regression with the existing host transition helper. Requires a D3D12 adapter and LARP_RAY_TILES_DXIL pointing to a separately supplied compiled sort shader. Tests float and integer views, repeated lengths and denormals. No runtime code or shader payload. No shader or pipeline cache change.

### Lap and distance frame samples

[Patch 342](../patches/DILIH/compat-main/342-drive-frame-meter.patch) adapts [DILIH's lap and distance frame samples](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/abplace.rs). Provide the DILIH drive benchmark with a bounded two-million-row CSV buffer, recording base frame intervals only during an active lap. One relaxed load per interval when dormant. This does not activate the drive benchmark or change the test route. No shader or pipeline cache change.

### Optional scripted lap benchmark

[Patch 343](../patches/DILIH/compat-main/343-drive-benchmark.patch) adapts [DILIH's optional scripted lap benchmark](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/benchfly.rs). LARP_DRIVE_BENCH=1 only. Check the known image and update call before any benchmark input. Respect menu and pipeline input holds. Use only an isolated save because this mode moves the player and sets the clock. LARP_DRIVE_DIR and LARP_DRIVE_DONE should point to unique outputs. Defaults for LARP_DRIVE_LAPS, LARP_DRIVE_BOOT, LARP_DRIVE_SETTLE, LARP_DRIVE_SPEED and LARP_DRIVE_UP are 2 laps, 600 s, 60 s, 20 m/s and 6 m. LARP_DRIVE_STEP overrides speed in metres per frame. LARP_DRIVE_TAPS=0 disables movement taps. LARP_DRIVE_GOD=1 stops on suspected respawn. This mode stays separate from the established input-script route. No shader or pipeline cache change.

### Shared controller discovery and quieter idle scans

[Patch 344](../patches/DILIH/compat-main/344-shared-hid-watch.patch) adapts [DILIH's shared controller discovery and quieter idle scans](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/hidwatch.rs). Share one second of HID discovery, invalidate on Windows device changes, slow unchanged polling after 30 seconds and skip audio endpoint enumeration without a USB DualSense. Keep LarpCity #1651 reconnect and shutdown wake sequencing and per-device fallback. No new setting. The earlier donor timings are not measurements on this port. No shader or pipeline cache change.

### Lower latency for USB haptics

[Patch 345](../patches/DILIH/compat-main/345-usb-haptics-latency.patch) adapts [DILIH's lower latency for usb haptics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/haptics.rs). Use the StrangerIX timing from DILIH. Ask WASAPI for 20 ms and fill up to LARP_HAPTICS_MS (10 by default, clamped to 4 through 40 and capped by the endpoint). Keep two additional mixer blocks in the software backlog. Preserve host ring copies and endpoint selection. No shader or pipeline cache change.

### Controller vehicle context

[Patch 346](../patches/DILIH/compat-main/346-vehicle-haptics-state.patch) adapts [DILIH's controller vehicle context](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-loader/src/vehicle_notch.rs). Publish the last vehicle class and observation time together for 300 ms and carry the live adaptive limiter switch (default on) from StrangerIX via DILIH. Keep the checked LarpCity #2304 call installation and #5682 throttle tests. No shader or pipeline cache change.

### Vehicle-aware adaptive trigger shaping

[Patch 347](../patches/DILIH/compat-main/347-trigger-shaping.patch) adapts [DILIH's vehicle-aware adaptive trigger shaping](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/ps5_trigger.rs). Carry StrangerIX resistance, vibration, comfort, class and brake shaping from DILIH. Retain decoded effects for live updates. LARP_DS_TRIGGER_STRENGTH accepts donor percentages (10 to 100) alongside host strong, medium, weak and off. Bare 0 still releases. Keep test and demo behavior and apply only one intensity scale. No shader or pipeline cache change.

### Bound DILIH DualSense diagnostic pictures

[Patch 348](../patches/DILIH/compat-main/348-dualsense-pictures.patch) adapts [DILIH's bound dilih dualsense diagnostic pictures](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/capture.rs). Schedule a stamped quarter-size PNG three presents ahead for optional DualSense diagnostics. Use the existing writer budget, checked row access and capture folder, falling back to ds-shots in the data directory only when pictures are explicitly enabled. No shader or pipeline cache change.

### Restore DILIH DualSense event and state diagnostics

[Patch 349](../patches/DILIH/compat-main/349-dualsense-diagnostics.patch) adapts [DILIH's restore dilih dualsense event and state diagnostics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/playstation.rs). Keep logging dormant until the controller settings enable it. Track trigger changes, motor levels, vehicle context and F8 markers with optional snapshot frame numbers. Clear the reported pulls on a disconnected wireless adapter. No shader or pipeline cache change.

### Apply DILIH motor shares and quiet menu policy

[Patch 350](../patches/DILIH/compat-main/350-dualsense-motors.patch) adapts [DILIH's apply dilih motor shares and quiet menu policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/playstation.rs). Reuse the LarpCity mousehook HUD checks and map state for the DILIH mouselook menu query. Scale held speeds once per report, saturate boosts, release feedback in menus and publish stick input for haptic shaping. No shader or pipeline cache change.

### Shape DILIH actuator feedback outside the mixer lock

[Patch 351](../patches/DILIH/compat-main/351-haptic-shaping.patch) adapts [DILIH's shape dilih actuator feedback outside the mixer lock](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/haptics.rs). Apply DILIH quiet-sound lift, plane turbulence, hit softening and menu fade after draining the ring. Keep the existing bounded live gain range and soften both actuator peaks. Extra effects default off. No shader or pipeline cache change.

### Send DILIH DualSense actuator audio over Bluetooth

[Patch 352](../patches/DILIH/compat-main/352-bluetooth-haptics.patch) adapts [DILIH's send dilih dualsense actuator audio over bluetooth](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/bt_haptics.rs). Use bounded nonblocking mixer copies, 3 kHz stereo reports and USB priority. Both transports respect the live master switch. LARP_DS_BT_HAPTICS_BUFFER accepts 16–255 (default 48). LARP_DS_BT_HAPTICS_GAIN_DB adds up to ±20 dB (default 0). No shader or pipeline cache change.

### Wire the DILIH DualSense controls into the F10 settings

[Patch 353](../patches/DILIH/compat-main/353-dualsense-controls.patch) adapts [DILIH's wire the dilih dualsense controls into the f10 settings](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-game/src/settings.rs). Expose 21 live options for motors, actuator shaping, Bluetooth, trigger response, vehicle classes, menu quieting and diagnostics. Retain the single host haptics_gain row for DILIH volume choices and named or numeric trigger strength. Set LARP_DS_DIAG=1 in user.env for state lines and F8 markers. Optional Debug pictures saves local stamped PNGs when logging is on. No shader or pipeline cache change.

### Route PlayStation pads through native HID alongside SDL

[Patch 354](../patches/DILIH/compat-main/354-sdl-hid-routing.patch) adapts [DILIH's route playstation pads through native hid alongside sdl](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/sdl.rs). Default to DILIH HID ownership with SDL loaded. LARP_DS_HID=0 leaves PlayStation controllers to SDL. Preserve stable LarpCity rumble slots and hotplug identity including Nintendo prompts. No shader or pipeline cache change.

### Forward SDL trigger effects and quiet motors on focus loss

[Patch 355](../patches/DILIH/compat-main/355-sdl-effects.patch) adapts [DILIH's forward sdl trigger effects and quiet motors on focus loss](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/sdl.rs). Send DualSense light and trigger reports through SDL when it owns the pad. Retain independent LarpCity slots for Xbox trigger levels and resume the latest rumble after focus returns. LARP_RUMBLE=off or 0 silences the motors. Wait up to 150 ms for SDL shutdown and report HID and SDL effect changes once. No shader or pipeline cache change.

### List controllers and optionally test feedback without starting the title

[Patch 356](../patches/DILIH/compat-main/356-pads-command.patch) adapts [DILIH's list controllers and optionally test feedback without starting the title](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/sdl.rs). Expose larp pads with SDL USB and Bluetooth enumeration and XInput and HID fallback. Only --test exercises motors and light bars. Use the existing reusable pad snapshot and preserve the host hotplug implementation. No shader or pipeline cache change.

### Quarantine held menu keys only after sustained menu use

[Patch 357](../patches/DILIH/compat-main/357-key-quarantine.patch) adapts [DILIH's quarantine held menu keys only after sustained menu use](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/keyhold.rs). Port the DILIH revision of [suren1013 #342](https://github.com/RicerBoy/DropItLikeItsHot/pull/342). LARP_KEY_QUARANTINE=1 opts in. Use the verified host menu and map query, respect the current movement and sprint bindings and leave vehicle transitions alone. No shader or pipeline cache change.

### Offer a controller hold for first-person view

[Patch 358](../patches/DILIH/compat-main/358-view-button-hold.patch) adapts [DILIH's offer a controller hold for first-person view](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/viewhold.rs). LARP_PAD_FIRST_PERSON_HOLD=1 or the live F10 option enables a 500 ms View hold. Keep short taps, independent host slots, menu chords and keyboard input intact. Disconnect clears pending gestures. Off by default. No shader or pipeline cache change.

### Restore controller pointer and rumble preferences

[Patch 359](../patches/DILIH/compat-main/359-pad-pointer.patch) adapts [DILIH's restore controller pointer and rumble preferences](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/padcursor.rs). Use the existing window thread and foreground client checks in all input modes. Tolerate two pixels of jitter and restore the pointer on keyboard or mouse use. LARP_PAD_HIDES_CURSOR=0 opts out. Persist both this choice and LARP_RUMBLE via the F10 startup settings. No shader or pipeline cache change.

### Record the native input timeline alongside Present

[Patch 360](../patches/DILIH/compat-main/360-mouse-trace.patch) adapts [DILIH's record the native input timeline alongside present](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/mousetrace.rs). LARP_MOUSE_TRACE=1 enables the separate 17-column CSV. Connect the existing raw mouse and swap-chain events here. The native camera port supplies feed and look events. Use process-specific names and exclusive creation to protect prior captures. No shader or pipeline cache change.

### Stage the native camera and menu input modules

[Patch 361](../patches/DILIH/compat-main/361-native-look-prerequisites.patch) adapts [DILIH's stage the native camera and menu input modules](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/mouselook.rs). Retain DILIH native.rs, mouselook.rs, menumouse.rs and the native-truekeys MIT license byte for byte. Supply existing mouse and F10 state at the integration boundary. This prerequisite does not install a second camera hook. Activation belongs with the native input routing change. No shader or pipeline cache change.

### Port the native action and minigame handlers behind their installation gates

[Patch 362](../patches/DILIH/compat-main/362-native-actions.patch) adapts [DILIH's port the native action and minigame handlers behind their installation gates](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/native_input.rs). Use the DILIH native-truekeys action and minigame implementations with the MIT notice from 361. Only title-specific comment wording differs in those two files. Share the short map click with native input and clear it on focus loss or controller takeover. Hook activation and binding selection follow separately. No shader or pipeline cache change.

### Release the gameplay pointer with F2 on the presenting window

[Patch 363](../patches/DILIH/compat-main/363-free-pointer.patch) adapts [DILIH's release the gameplay pointer with f2 on the presenting window](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/window_mode.rs). Port the larp-frontier toggle into the common HLE window handler. Reuse LarpCity capture accounting so repeats cannot toggle twice and cursor visibility counts do not accumulate across cycles. Keep keyboard input available. No shader or pipeline cache change.

### Select one camera and keyboard path for DILIH bindings

[Patch 364](../patches/DILIH/compat-main/364-native-routing.patch) adapts [DILIH's select one camera and keyboard path for dilih bindings](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/mnk.rs). Keep host input without a valid LARP_MNK_BINDINGS file. With bindings, route the mouse through the DILIH look and menu path. Only hand keyboard actions to native input after successful installation with LARP_NATIVE_INPUT=1 and LARP_NATIVE_BINDINGS. Preserve pad hotplug, tap duration and prompt labels. No shader or pipeline cache change.

### Keep brief key and mouse taps during F10 rebinding

[Patch 365](../patches/DILIH/compat-main/365-binding-capture.patch) adapts [DILIH's keep brief key and mouse taps during f10 rebinding](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/binds.rs). Observe window messages without consuming them. DILIH credits suren1013 for the capture change in PR 342. Retain the LARP_BIND_CAPTURE=old fallback. Keep edits in the selected bindings file and preserve comments and action contexts. No shader or pipeline cache change.

### Use the active keyboard bindings in both F10 layouts

[Patch 366](../patches/DILIH/compat-main/366-controls-page.patch) adapts [DILIH's use the active keyboard bindings in both f10 layouts](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/controls.rs). When LARP_MNK_BINDINGS loads, show the DILIH controls page in the existing host panel. In the modern layout choose Controls then Keyboard and mouse. Sensitivity and turn limits change immediately. Rebound keys take effect at next start. Retain the host controls without a bindings file. No shader or pipeline cache change.

### Trace stick and trigger delivery across independent pad slots

[Patch 367](../patches/DILIH/compat-main/367-pad-delivery-log.patch) adapts [DILIH's trace stick and trigger delivery across independent pad slots](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput.rs). LARP_INPUT_LOG=1 opts into one-second trigger peaks and ten-second stick reports including held virtual key codes when stand-in axes change. Compare the actual delivered slots with the physical inputs and native sources. Warn only on lost motion. Keep both diagnostics off by default. No shader or pipeline cache change.

### Run timed F10 changes without persisting measurements

[Patch 368](../patches/DILIH/compat-main/368-settings-script.patch) adapts [DILIH's run timed f10 changes without persisting measurements](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/script.rs). LARP_SETTINGS_SCRIPT names a text file of seconds with an s suffix, setting key and value per line. LARP_SETTINGS_SCRIPT_AFTER optionally names a start marker file. Both are unset by default. Respect fixed environment values and avoid updating the settings file even on a later unrelated save. Do not use for fixed-setting comparisons. No shader or pipeline cache change.

### Keep world controls neutral until explicitly selected

[Patch 369](../patches/DILIH/compat-main/369-world-state.patch) adapts [DILIH's keep world controls neutral until explicitly selected](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/world.rs). Carry Skodar world choices and the population state credited to skuza-oss (Vodka 225e47f). Default weather, time, field of view, crowd and traffic remain title controlled. This prerequisite only defines state and its tests. No shader or pipeline cache change.

### Gate density scaling on a matching build and complete getter groups

[Patch 370](../patches/DILIH/compat-main/370-population-hooks.patch) adapts [DILIH's gate density scaling on a matching build and complete getter groups](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/hooks.rs). DILIH issue 340 carries skuza-oss Vodka 225e47f. At default density install nothing. Only scale a group when every getter in it matched. Keep density unchanged during performance comparisons. No shader or pipeline cache change.

### Keep requested weather and clock changes on the weather update thread

[Patch 371](../patches/DILIH/compat-main/371-weather-picker.patch) adapts [DILIH's keep requested weather and clock changes on the weather update thread](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/weather_pick.rs). Integrate the DILIH weather picker in larp-hle alongside the existing weather watchdog. Verify the image hash and extent before installing its separate call-site hook. Protect intentional holds and use checked host reads for the optional table dump. Leave the clock and weather under title control by default. No shader or pipeline cache change.

### Coordinate the world camera multiplier with per-view FOV

[Patch 372](../patches/DILIH/compat-main/372-world-fov.patch) adapts [DILIH's coordinate the world camera multiplier with per-view fov](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/fov.rs). Use the DILIH multiplier at the two verified camera sites. A neutral multiplier or unavailable perspective hook preserves the host per-view adjustments. Never multiply a view twice. LARP_FOV_PROBE=1 enables the optional perspective log. Keep it off for scoring. No shader or pipeline cache change.

### Wire nine world controls into F10 and environment parsing

[Patch 373](../patches/DILIH/compat-main/373-world-controls.patch) adapts [DILIH's wire nine world controls into f10 and environment parsing](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings.rs). Keep all settings unset in comparisons. LARP_WEATHER_SEASON, LARP_WEATHER_SET, LARP_WEATHER_HOLD, LARP_TIME_OF_DAY and LARP_DAY_LENGTH control weather and clock. LARP_FIELD_OF_VIEW and LARP_HIDE_CURSOR affect the viewport. LARP_CROWD_DENSITY and LARP_TRAFFIC_DENSITY accept 25% through 100%. Only a reduced startup density installs hooks. Include catalog entries and reject malformed times without slicing through UTF-8. No shader or pipeline cache change.

### Group the world controls and expose weather release in F10

[Patch 374](../patches/DILIH/compat-main/374-world-tab.patch) adapts [DILIH's group the world controls and expose weather release in f10](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/menu.rs). Use the LarpCity tab renderer for the DILIH World page. Release weather gives the current cycle back to the title immediately. A fixed environment value is preserved for the next start. Include the layout regression and messages in each locale. No shader or pipeline cache change.

### Expose the DILIH CPU feature query and running build identity

[Patch 375](../patches/DILIH/compat-main/375-cpu-level.patch) adapts [DILIH's expose the dilih cpu feature query and running build identity](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/cpu_level.rs). larp cpu-level prints base or v3. Query the standard executable before choosing an optional x86-64-v3 build. LARP_CPU_BUILD is reported for the launcher, it does not change executable instructions at runtime. No rebuild profile or launch settings changed here. No shader or pipeline cache change.

### Stop missing instance lookups at a true empty slot when requested

[Patch 376](../patches/DILIH/compat-main/376-tint-probe.patch) adapts [DILIH's stop missing instance lookups at a true empty slot when requested](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/tintfix.rs). LARP_TINT_FIX=1 enables the DILIH variant of [dot-mike’s lookup fix](https://github.com/larpcity/larp/pull/553). It checks the image and both sites before starting title threads. Only 0x80 ends a miss, so deleted slots do not hide a later key. The view finish guard remains independent. Disabled by default. The original author could no longer reproduce the freeze. No shader or pipeline cache change.

### Share the pause dispatcher for Exit Game

[Patch 377](../patches/DILIH/compat-main/377-exit-game.patch) provides [DILIH’s pause-menu exit action](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/exitgame.rs). Use muhammed-aksoy’s [#3282](https://github.com/larpcity/larp/pull/3282) at [db74058e](https://github.com/larpcity/larp/commit/db74058e97eff6e5f69c07243d176d8bba683405) unchanged. It supersedes the [#613](https://github.com/larpcity/larp/pull/613) implementation in DILIH. It edits only the verified pause resource, registers with the existing script dispatcher and stops startup on incomplete hook rollback. LARP_EXIT_GAME=0 disables the receiver and visibility change. Revisit the kill switch after one release without reports. No shader or pipeline cache change.

### Honor the saved Exit Game choice before registering the receiver

[Patch 378](../patches/DILIH/compat-main/378-exit-choice.patch) adapts [DILIH's honor the saved exit game choice before registering the receiver](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-game/src/settings.rs). The F10 Picture setting exit_game defaults on for the recognized build. Apply it on the next start after settings load, before any title thread runs. An explicit LARP_EXIT_GAME wins. Preserve the shared receiver and transactional pause setup from [#3282](https://github.com/larpcity/larp/pull/3282). No shader or pipeline cache change.

### Group title and interface languages together in the display layout

[Patch 379](../patches/DILIH/compat-main/379-display-language.patch) adapts [DILIH's group title and interface languages together in the display layout](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/language.rs). Place the title language beside the interface language in the modern F10 layout. Test explicit placement for both new startup controls so they cannot silently move to Other. No shader or pipeline cache change.

### Restore the camera selector and guard the first View press

[Patch 380](../patches/DILIH/compat-main/380-camera-selector.patch) adapts [DILIH's restore the camera selector and guard the first view press](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/firstperson.rs). Carry the startup choice from F7 and settings into the DILIH camera selector. Restore the saved view on switch-off and during vehicle transitions. Keep the native view-state writer as fallback only if the selector cannot be installed. LARP_FIRST_PERSON_LOG=1 records mode changes and nearby camera state. Leave it unset during comparison runs. No shader or pipeline cache change.

### Coordinate the native View cycle with the camera selector

[Patch 381](../patches/DILIH/compat-main/381-view-cycle.patch) adapts [DILIH's coordinate the native view cycle with the camera selector](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/graphics_menu.rs). Adapt [ReVIctory](https://github.com/ReTerryDavis/ReVIctory) through DILIH in the host input layer. The default cycle stays in third person. LARP_VIEW_FIRST_PERSON=1 includes first person. LARP_GRAPHICS_MENU=1 separately exposes the native graphics and developer tabs. Require the selector and all expected sites before installing. Isolate guard state across selector and View-cycle tests. No shader or pipeline cache change.

### Preserve aim and sprint zoom for an explicit first-person field of view

[Patch 382](../patches/DILIH/compat-main/382-camera-zoom.patch) adapts [DILIH's preserve aim and sprint zoom for an explicit first-person field of view](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/firstperson.rs). DILIH adapts [reqlay’s #1871](https://github.com/larpcity/larp/pull/1871) to one horizontal angle. F10 first_person_fov or LARP_FIRST_PERSON_FOV selects 70 through 120 in five-degree steps. The default game choice keeps the host per-view rows. An explicit angle supersedes those rows only on a first-person camera with its finalize hook in place. This avoids applying the viewport widening twice. Keep the donor’s separate world multiplier independent. No shader or pipeline cache change.

### Describe the seasonal update and rain sites for the recognized build

[Patch 383](../patches/DILIH/compat-main/383-weather-sites.patch) adapts [DILIH's describe the seasonal update and rain sites for the recognized build](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-game/src/hooks.rs). Carry the DILIH dynamic weather table including the rain checks from [DILIH #249](https://github.com/RicerBoy/DropItLikeItsHot/issues/249). Test relative references and decode all ten detour prologues before activating this series. No hook placement in this patch. No shader or pipeline cache change.

### Restore DILIH weather progression and independent rain repairs

[Patch 384](../patches/DILIH/compat-main/384-dynamic-weather.patch) adapts [DILIH's restore dilih weather progression and independent rain repairs](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/weather.rs). Use the DILIH schedule and [rain preset repairs](https://github.com/RicerBoy/DropItLikeItsHot/issues/249) by default on the recognized build. LARP_WEATHER_FIX=0 and LARP_RAIN_FIX=0 disable each independently. Keep manual weather holds and one update owner. Validate the shared sites before placement and stop startup after a partial write failure to avoid calling an absent trampoline. No changes to saved settings or title files. No shader or pipeline cache change.

### Share one readback between photo mode and scheduled captures

[Patch 385](../patches/DILIH/compat-main/385-photo-mode.patch) adapts [DILIH's share one readback between photo mode and scheduled captures](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/capture.rs). Adapt [Geckomacabre’s #1010](https://github.com/larpcity/larp/pull/1010) through its [#3197 successor](https://github.com/larpcity/larp/pull/3197) ([archived diff](../patches/DILIH/larpcity-3197/e494009f5cf022a783dca6264e6c1465136ddd8d/original.patch)). Retain the bounded host PNG writer, the controller snapshot path and the 252-byte screenshot result. Hold the single photo slot through completion. Set LARP_PHOTO_DIR to a writable folder outside the source tree to override Pictures. The shared path parser handles quotes. Moving this folder does not invalidate the warm manifest. No shader or pipeline cache change.

### Separate on-demand capture length from scheduled frames

[Patch 386](../patches/DILIH/compat-main/386-capture-run.patch) adapts [DILIH's separate on-demand capture length from scheduled frames](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/capture.rs). Set LARP_CAPTURE_RUN in user.env to capture that many frames from the capture key. Zero or invalid values select one. When unset, a single number in LARP_CAPTURE_FRAMES still doubles as the run length. Scheduled frame lists are unchanged. No shader or pipeline cache change.

### Keep a configurable number of changed readings per device

[Patch 387](../patches/DILIH/compat-main/387-input-history.patch) adapts [DILIH's keep a configurable number of changed readings per device](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput.rs). DILIH retains 32 readings by default. Set LARP_INPUT_HISTORY in user.env to 8–4096 to bound the history per device. A longer history lets the title query older presses across long frames. Invalid values retain 32. Checked both limits, invalid inputs and eviction. No shader or pipeline cache change.

### Allow a separate first-person keyboard shortcut

[Patch 388](../patches/DILIH/compat-main/388-camera-key.patch) adapts [DILIH's allow a separate first-person keyboard shortcut](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput.rs). Set LARP_FIRST_PERSON_KEY in user.env to F1–F12, a letter, a digit, or off. Defaults to F7. Capture and pass recording still take their keys first. Keep raw key delivery and controller actions unchanged. Checked default, reassigned, disabled and invalid keys through the poll function. No shader or pipeline cache change.

### Preserve motion vectors through rapid camera turns

[Patch 389](../patches/DILIH/compat-main/389-turn-limit.patch) adapts [DILIH's preserve motion vectors through rapid camera turns](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/hooks.rs). Use all 58 additions of [moistman7 #3362](https://github.com/larpcity/larp/pull/3362) at [d069dcf3](../patches/DILIH/larpcity-3362/d069dcf3fd9af93b80eb3bd76b07c9ccd5737f7b/original.patch), based on SASKOMANDO 3c3ed03. Only context moved to preserve the sized FOV hook and adjacent build metadata. The startup hook checks the image and expected bytes. LARP_TURN_LIMIT=1 in user.env keeps the original limit. Verified the original diff against its Git tree, compared every added line and ran the isolated hook tests. Visual validation pending. No shader or pipeline cache change.

### Make the object detail distance hold opt-in

[Patch 390](../patches/DILIH/compat-main/390-lod-hold.patch) adapts [DILIH's make the object detail distance hold opt-in](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/hooks.rs). The host already includes [deebsy #1937](https://github.com/larpcity/larp/pull/1937). Match DILIH 1.4 by letting title initialization set the final scale unless LARP_LOD_HOLD=1 in user.env. Preserve the host live update and fallback thread. Isolated startup tests checked unknown builds, unset, 0, on and 1. Verify the effective scale before drawing conclusions from frame times. No shader or pipeline cache change.

### Honor the overlay switch across panel and menu entry points

[Patch 391](../patches/DILIH/compat-main/391-overlay-master.patch) adapts [DILIH's honor the overlay switch across panel and menu entry points](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/overlay.rs). LARP_OVERLAY=0 or off in user.env disables overlay drawing, including pipeline progress. Prevent a hidden first-start prompt, F10 or a pause request from taking input. The pause resource still serves Exit Game. This does not release the pipeline input hold. Verified text and painted panels, top notification tokens and all three slots with five switch values. No shader or pipeline cache change.

### Move small panel drawing off Present on request

[Patch 392](../patches/DILIH/compat-main/392-overlay-thread.patch) adapts [DILIH's move small panel drawing off present on request](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/overlay/thread.rs). DILIH follows [ninjsi #2505](https://github.com/larpcity/larp/pull/2505). Use the donor worker without the unrelated sampler changes of that PR. LARP_OVERLAY_THREAD=1 in user.env queues at most one pending job per place. Keep menus synchronous, blend decisions and GPU uploads on Present. Check panel identity after a resize or hide, retry a consumed picture after a failed upload, and draw synchronously if thread creation fails. Tested output mismatch, queue deduplication, hide and replacement with a blocked worker, and retry in isolation. Check visual latency on hardware before enabling by default. No shader or pipeline cache change.

### Rasterize DILIH progress and performance grids

[Patch 393](../patches/DILIH/compat-main/393-overlay-grid.patch) adapts [DILIH's rasterize dilih progress and performance grids](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/overlay.rs). Port the DILIH text, logo, draw, theme and grid code with fontdue 0.9.5 and its locked dependencies. The package supplies font and library notices. LARP_FONTS_DIR in user.env overrides the font folder beside the executable. Correct the Windows Segoe UI Semibold fallback to seguisb.ttf. Keep the host renderer if fonts are unavailable or the system font is requested. Reuse host uploads, scaling and blending. A blended progress panel stays at the top. Verified locked Cargo metadata, palette tests, Windows fallback rasterization and the CPU side of both output paths. GPU validation pending. No shader or pipeline cache change.

### Read panel theme and accent as live settings

[Patch 394](../patches/DILIH/compat-main/394-panel-theme.patch) adapts [DILIH's read panel theme and accent as live settings](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings.rs). Use the DILIH ui_theme and ui_accent rows. LARP_THEME and LARP_ACCENT in user.env override the initial value without locking the row. Defaults are dark and orange. Invalid choices retain the file value. Include both indices in the overlay picture and worker request identity. Checked precedence, choice order, settings metadata, palette contrast and all 11 locale catalogues. These settings are outside the title block. No shader or pipeline cache change.

### Show process and system CPU load in the performance panel

[Patch 395](../patches/DILIH/compat-main/395-panel-cpu.patch) adapts [DILIH's show process and system cpu load in the performance panel](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/overlay/perf.rs). Sample process and system times only during the 250 ms panel refresh. Exclude missing readings and use checked deltas. Show both shares of total CPU capacity and a stacked meter with the active accent. Verified the Windows calls, normalization and non-monotonic counters in isolation. No shader or pipeline cache change.

### Apply DILIH position size layout and background to the performance grid

[Patch 396](../patches/DILIH/compat-main/396-panel-controls.patch) adapts [DILIH's apply dilih position size layout and background to the performance grid](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/overlay/perf.rs). Expose perf_position, perf_size, perf_layout and perf_background through the settings file and menu. Keep host painted panel placement separate. Include the style in worker and upload identities. Test both blend and copy output, placement at all six positions, CPU share in compact layout, scale bounds and palette changes during hardware validation. Isolated checks cover configuration, placement, style packing, rasterization and eleven locales. No shader or pipeline cache change.

### Render the settings view through the DILIH F10 panel

[Patch 397](../patches/DILIH/compat-main/397-overlay-menu.patch) adapts [DILIH's render the settings view through the dilih f10 panel](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/overlay/menu.rs). Render the English settings view with DILIH artwork and live host actions. Read cached controller state for prompts. Retain native rendering for translated menus, reset confirmation, custom scaling and opacity. Check CPU rendering at 1080p, 1440p and 4K with the separate preview test. No shader or pipeline cache change.

### Resolve custom sizes and list display modes at startup

[Patch 398](../patches/DILIH/compat-main/398-output-modes.patch) adapts [DILIH's resolve custom sizes and list display modes at startup](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/resolution.rs). Port DILIH display enumeration, auto, shorthand and bounded custom sizes. Preserve the host 3840x1200 preset, saved default, variable precedence and startup mode safety checks. LARP_EXTRA_RESOLUTIONS=1 adds six optional presets. Explicit 3840x2160 remains a title mode. Runtime verification of custom modes is pending. No shader or pipeline cache change.

### Keep inactive choices saved without scheduling ineffective resets

[Patch 399](../patches/DILIH/compat-main/399-dependent-settings.patch) adapts [DILIH's keep inactive choices saved without scheduling ineffective resets](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/coherent.rs). Use the DILIH dependency rules in both F10 views. Dim unavailable settings and explain which prerequisite is missing. Check the separate host tone mapper peak and startup controller settings. Preserve existing choices, bulk resets and scripted measurements. No changes to runtime defaults. No shader or pipeline cache change.

### Offer supported graphics options in both F10 editors

[Patch 400](../patches/DILIH/compat-main/400-menu-device-choices.patch) adapts [DILIH's offer supported graphics options in both f10 editors](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/coherent.rs). Filter DLSS, RR, Reflex and frame generators using existing host capability probes. Preserve DittoSR at value 3 and check RR at 4. Resolve positions back to original indices on selection. Leave stored and environment values untouched when displaying the menu. No unlock overrides. No shader or pipeline cache change.

### Filter downscaled presentation planes without changing cinematic bars

[Patch 401](../patches/DILIH/compat-main/401-plane-filter.patch) adapts [DILIH's filter downscaled presentation planes without changing cinematic bars](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/planes.rs). Average four bilinear samples only when shrinking a plane. LARP_PLANE_FILTER=0 selects a single sample. Preserve the host viewport, both edge tests, exposure and HDR flags. Use one return to avoid FXC warning X4000 and branch explicitly to retain the one-sample path. These presentation shaders compile at runtime. No shader or pipeline cache change.

### Combine a stretched SDR base and one interface plane on request

[Patch 402](../patches/DILIH/compat-main/402-fused-composite.patch) adapts [DILIH's combine a stretched sdr base and one interface plane on request](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/planes.rs). Port DILIH’s opt-in composite after NoneNameDev/SomeRandomGame. LARP_FUSED_COMPOSITE=1 allows a single draw in normal and generated presentation. Keep single-plane roots and descriptor capacity unchanged. Use separate draws for whole copies, mapped UI, letterboxing, HDR or pipeline failure. The fused shader skips intermediate target rounding. Compare its output on hardware before enabling. No shader or pipeline cache change.

### GPU controls already covered by the host

For the [1.4.1 source](https://github.com/RicerBoy/DropItLikeItsHot/tree/dfd823f2cdd918b28ff1a00c91120e42d36b48b6) replay, leave these donor switches out of `user.env`. The following implementations were checked in both the pinned LarpCity source and the integrated tree. The table describes code paths, not measured gains.

| DILIH switch suffix after `LARP_` | What runs in the preview |
| --- | --- |
| `ROOT_SIG_DEDUP` | [cached_root](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/pipeline/host.rs) shares successful signatures by device and serialized bytes. [Draw](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/draw.rs#L4300) binds up to two heaps from the stack. Sharing by bytes alone would mix devices. |
| `BARRIER_DEDUP`, `BARRIER_SUBSUME` | [Global barrier coalescing](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/barriers.rs#L1345) removes duplicates and covered entries within a batch. Keep layout transitions separate. |
| `PLACED_PADDING`, `PLACED_REMAKE` | [Descriptor creation](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/descriptor.rs) normalizes padding and remakes the slot on a new placement so that releasing the old occupant cannot blank it. |
| `VIEW_SLACK` | [Typed and structured views](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/descriptor/host.rs#L3036) include 4096 bytes of slack where the backing copy permits it. |
| `HEAPFEED_COALESCE` | [Heap feed](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/heapfeed.rs) has its own coalescer. Use the host control `LARP_HEAP_COALESCE` if needed. It defaults on. |
| `OWNED_LOCKFREE`, `HEAP_RANGES_LOCKFREE` | [Region snapshots](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/regions.rs) provide fast checks with a locked fallback when the snapshot cannot answer. |
| `CARD_DIRTY_LOCKFREE`, `SNAPSHOT_POOL_CAP` | [Shadow tracking](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/shadow.rs) checks atomic dirty hints and bounds retained snapshot capacity at 64 MiB. |
| `UPLOAD_TRIM` | The [host sweep](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/host.rs) passes completed work to both shadow and heap-feed trimming. [Staging](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/staging.rs#L36) requires five seconds idle and safe reuse. |
| `RT_INDEX_ALL_BLOCKS` | [Packed indices](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/bvh.rs#L55) read all block records. Patch 263 reuses scratch space without reinstating a 4096-block cutoff. |
| `RT_SANITIZE`, `RT_UPDATE_CHECK` | [Decode](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/rt.rs#L4500) rejects invalid indices and sanitizes invalid positions. [Update compatibility](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/rt.rs#L4208) checks flags and geometry before reusing an acceleration structure. |

### Check legacy save layouts and retain a verified original

[Patch 403](../patches/DILIH/compat-main/403-save-migration.patch) adapts [DILIH's check legacy save layouts and retain a verified original](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/xgamesave.rs). Apply [DILIH issue 350](https://github.com/RicerBoy/DropItLikeItsHot/issues/350) safeguards with the current host commit and free-space checks. Skip nested layouts and redirected entries. Read back the copied blobs before renaming the original with a timestamp. Keep both copies on conflicts. LARP_SAVE_MIGRATE=0 leaves legacy folders in place. Tests use synthetic temporary folders only. No shader or pipeline cache change.

### Control opaque reflection history for Ray Reconstruction

[Patch 404](../patches/DILIH/compat-main/404-opaque-reflection-history.patch) adapts [DILIH's control opaque reflection history for ray reconstruction](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/by_hash.rs). Port the history clamp and raw spatial bypass from [DILIH #363](https://github.com/RicerBoy/DropItLikeItsHot/pull/363), credited to rickestrickster and cuddlyblanket. Leave `LARP_RR_RT_BLEND` unset or at `1` for unchanged rendering. `0.75` caps opaque history at 75%, while `0` also skips the two opaque spatial blurs. The same per-program selector controls emission and cache tags. Glass remains unchanged. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Respect opt-in script extender startup

[Patch 405](../patches/DILIH/compat-main/405-optional-vise.patch) adapts [DILIH's respect opt-in script extender startup](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/mods.rs). Adapt DILIH 1.4.1 to the existing Windows mod loader. `LARP_VISE=1` enables an independently installed [VISE](https://github.com/letilav0/VISE) core in `bin/vise` after normal mods. Leave the default off, respect `LARP_NO_MODS=1`, and defer to an existing VISE proxy. Invalid values keep the default. No plugin download or installation is included. No shader or pipeline cache change.

### Keep centred HUD elements separate from edge radar draws

[Patch 406](../patches/DILIH/compat-main/406-radar-group-placement.patch) adapts [DILIH's keep centred hud elements separate from edge radar draws](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/hud_layout.rs). When radar placement or scaling is active, use readable vertex constants to move only draws in the radar region. Keep centred elements in place on missing, short or GPU-owned inputs. `LARP_HUD_GROUP=old` restores the group-wide rule, and `LARP_HUD_LOG=1` logs placement decisions. The native virtual layout remains separate. No shader or pipeline cache change.

### Validate a local shader book in a separate test process

[Patch 407](../patches/DILIH/compat-main/407-shader-book-validation.patch) adapts [DILIH's validate a local shader book in a separate test process](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/levers.rs). With `LARP_BOOK` pointing at a private local capture and `dxil.dll` available, run `cargo test --locked -p larp-shader --test shader_book -- --ignored --nocapture` on Windows. Optional `LARP_BOOK_DIGESTS` must name a new output file for each run. Compare validated counts and per-offset digests across switch settings. Empty input, zero translations and invalid translations fail the test. No shader data is included and this test does not change production cache keys.

### Limit diagnostic shader saves to selected hashes

[Patch 408](../patches/DILIH/compat-main/408-shader-save-only.patch) adapts [DILIH's limit diagnostic shader saves to selected hashes](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline.rs). When local shader saving is already enabled, `LARP_SHADER_SAVE_ONLY` selects complete comma-separated hashes, ignoring case and surrounding whitespace. Empty selects none. Leave both switches unset for normal use. Keep all outputs private. The filter runs only when a dump directory is configured. No shader or pipeline cache change.

### Prevent nested reports from re-entering the unwinder

[Patch 409](../patches/DILIH/compat-main/409-nested-crash-guard.patch) adapts [DILIH's prevent nested reports from re-entering the unwinder](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-loader/src/crash.rs). `LARP_CRASH_GUARD=1` opts into DILIH’s per-thread guard. First-chance reports copy up to 1,024 stack words through the Windows API and mark possible return addresses with `?`. They are hints. Unhandled reports retain the host unwind and dump path. A fault inside reporting emits at most one short diagnostic for the current report. No shader or pipeline cache change.

### Identify approximate wave64 translations on wave32 hosts

[Patch 410](../patches/DILIH/compat-main/410-wave-approximation-survey.patch) adapts [DILIH's identify approximate wave64 translations on wave32 hosts](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/emit/approx_survey.rs). Record the program hash on a fresh approximate translation. Clear the flag on an exact paired retry. The ignored `approx_survey` test reads a private container file named by `LARP_SURVEY_CONTAINERS` and tries the four DILIH rules on a wave32 host. Run `cargo test --locked -p larp-shader --lib approx_survey -- --ignored --nocapture` locally. Survey overrides exist only in tests. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Check fog classifier early exits for skipped barriers

[Patch 411](../patches/DILIH/compat-main/411-fog-barrier-audit.patch) adapts [DILIH's check fog classifier early exits for skipped barriers](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/tests/fog_tile_bounds.rs). Check the four LarpCity fog edits for barrier instructions. With `LARP_CREATED_SHADERS` set to a private local container list, also decode the original skipped section. Fail when a requested file lacks the expected classifier. This test changes no shader or pipeline cache.

### Show the launcher version and developer state in the F10 header

[Patch 412](../patches/DILIH/compat-main/412-settings-version.patch) adapts [DILIH's show the launcher version and developer state in the f10 header](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/settings/menu.rs). Restore `LARP_VERSION` in the DILIH settings panel with a crate-version fallback and a visible developer-mode indicator. Keep the session clock after the version and fit the text before the close prompt. This is a display label only. Use the build receipt to identify an executable. No cache change.

### Include explicitly configured launcher logs in local diagnostics

[Patch 413](../patches/DILIH/compat-main/413-launcher-log-selection.patch) adapts [DILIH's include explicitly configured launcher logs in local diagnostics](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/ziplogs.rs). Include up to eight recent logs per distinct extra directory and the launcher and binding settings with existing text redaction. Keep explicit play-log selection isolated and skip symlink files. Verify selection and redaction on synthetic inputs. No shader or pipeline cache change.

### Additional configuration differences in the 1.4.1 replay

The following DILIH names are suffixes after `LARP_`. Leave them out of the preview configuration. These findings describe source behavior. They do not establish benchmark parity.

| DILIH names | Integrated behavior |
| --- | --- |
| `CARD_COMPARE_RUNS`, `SUBMIT_LEAN` | The host plans comparison runs in `plan_pieces` and indexes declared ranges in `push_declared_range`. |
| `CELL_CACHE`, `PICKS_SAME` | Subrender tracks state in thread-local storage. Draw selection returns early for an unchanged pick. |
| `MERGE_RETRY`, `OWNED_SLABS` | Shadow tracking stores failed merge runs for relay retry and places eligible allocations in owned slabs. |
| `EARLY_COPY_SIGNAL`, `UNMAP_AFTER_COPIES`, `LAZY_TOUCH` | Upload completion is signalled before sparse work. Keep the host ordering for unmapping after copies and resolving pending touches. |
| `HEAP_PASS_STAMP_AFTER`, `MIP_RETIRE_ONCE` | Finish heap passes after the draw work. Deduplicate retiring buffers by key within each batch. |
| `INDIRECT_CLAMP_FAST`, `SWEEP_BEHIND` | The indirect path checks whether the group fits. The sweep checks elapsed time unless settling was requested. |
| `HEAP_INDEX_GUARD`, `UNSPILL_FALLBACK`, `REPLACE_FALLBACK` | Retain heap index bounds checks, the retry with individual spills and the healthy-device retry without shader replacement. |
| `FILES_FAST_DRIVES`, `NET_CLEAR_RESULT`, `THICK_SLABS` | LarpCity already tracks mounted drives, clears the network result and handles thick slabs. See [drive lookup](https://github.com/larpcity/larp/commit/8d824aba), [network result](https://github.com/larpcity/larp/commit/c7f224ea) and [texture layout](https://github.com/larpcity/larp/commit/98afe781). |
| `BCPACK_OLD_BC7` | Keep the integrated BC7 layout in patch 156. |
| `DLSSG_UNLOCK` | The host uses its own `LARP_MFG_UNLOCKER` selection. The two setting names are not aliases. |
| `TITLE_NETWORK`, `OWNED`, `OWNED_DURABLES` | The preview retains loopback-only networking and the host store behavior. It does not implement the donor's network and ownership overrides. |
| `VIEWS_TABLE_TRIM_TEST_OFF`, `VIEWS_TABLE_TRIM_UNSET_IN_TESTS`, `KEEP_USED`, `LIVE_` | Test names, comments or partial names. None are user settings in this preview. |

The [donor mip scheduler](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/mipwaves.rs) has a separate source file. The [host implementation](https://github.com/larpcity/larp/blob/cc19ff33895831cb36d55e4f6ad0d1db10a66774/crates/larp-gpu/src/host.rs) uses a lookup map at 96 textures, rejects self-copies and splits barrier waves when a texture changes role. The donor's optional fast-path accounting line is absent. F2 cursor release lives in the input module so the window handler must not toggle the same key a second time.

### Capture breadcrumbs on later starts after a device removal

[Patch 414](../patches/DILIH/compat-main/414-dred-next-start.patch) adapts [DILIH's capture breadcrumbs on later starts after a device removal](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host.rs). When the runtime cannot provide breadcrumbs with device diagnostics off, mark the effective pipelines folder for up to five game starts. A successful breadcrumb query ends automatic collection. Keep LarpCity switch parsing. Explicit LARP_D3D12_DRED=0 blocks automatic capture and LARP_D3D12_DRED=1 forces it. Precompile and import checks leave the count alone. Replace the marker without truncating linked files. The marker is independent of shader and pipeline identity. No shader or pipeline cache change.

### Prepare a compatible grey fallback before publishing the graphics host

[Patch 415](../patches/DILIH/compat-main/415-neutral-2d.patch) adapts [DILIH's prepare a compatible grey fallback before publishing the graphics host](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host/neutral.rs). Use the reviewed fixes from [setsumi-vrc #1818](https://github.com/larpcity/larp/pull/1818) for the DILIH stand-in. The [original diff](../patches/DILIH/larpcity-1818/22e082a67abc5c1278e3ce0f0603f0dc27f98336/original.patch) has SHA-256 `05c4870298f138ad937d12c83fbf4cd91ffb8bd1932bf17d7cafbb3379a82485`. All added and removed lines match the PR. Preserve dynamic bias detection and pinned buffer null handling. Only resource-backed RGBA8 UNORM 2D shader views qualify. Arrays, explicit nulls, buffers and other formats retain typed nulls. Upload once and wait before publishing the host to avoid a first-use queue wait. Test real-device startup and the first streamed textures during graphics validation. No shader or pipeline cache change.

### Reduce summary work after world entry

[Patch 416](../patches/DILIH/compat-main/416-world-log-filter.patch) adapts [DILIH's reduce summary work after world entry](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-core/src/logging.rs). In user.env, leave LARP_LOG unset for minimal release logging or use LARP_LOG=full to keep all info summaries. Diagnostics builds default to full. Minimal logging changes at the first frame with at least 500 draws. Preserve warnings, errors, the host frame meter, memory summaries, input and recorder lines. The direct-upload counters gated by tracing stop counting when their info lines are filtered. A bare warn keeps heartbeat and memory reports. Explicit filter directives and RUST_LOG fallback keep host normalization and validation. Spell the diagnostics default in the canonical EnvFilter display order so existing assertions compare the same directives. No cache change. No shader or pipeline cache change.

### Select the HDR10 transfer function for FSR frame generation

[Patch 417](../patches/DILIH/compat-main/417-fsrfg-hdr-transfer.patch) adapts [DILIH's select the hdr10 transfer function for fsr frame generation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/fsrfg.rs). Set the HDR context flag for active ten-bit HDR10 output and describe that signal as PQ with a 0 to 10000 nit range at dispatch. Keep scRGB at 80 nits and ten-bit SDR on the SDR path. The host shares this dispatch with DittoSR. Preserve the SDR-only proxy gate from [LarpCity #3624](https://github.com/larpcity/larp/pull/3624). The fixed comparison with frame generation off cannot validate HDR interpolation. Check it separately on supported hardware. No shader or pipeline cache change.

### Report active ten-bit HDR10 to native NGX frame generation

[Patch 418](../patches/DILIH/compat-main/418-ngx-hdr10.patch) adapts [DILIH's report active ten-bit hdr10 to native ngx frame generation](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Set DLSSG.ColorBuffersHDR for scRGB and active HDR10. Leave ten-bit SDR and eight-bit formats clear. Keep Streamline and the frame generation selection unchanged. The isolated format test covers both HDR states and all three formats. A hardware interpolation check remains separate from the frame-generation-off baseline. No shader or pipeline cache change.

### Register the wave survey and optimization tests as auxiliary sources

[Patch 419](../patches/DILIH/compat-main/419-register-shader-tests.patch) adapts [DILIH's register the wave survey and optimization tests as auxiliary sources](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-shader/src/lib.rs). The host source inventory requires the two test-only modules introduced by patches 224 and 410. Include them in aux_sources alongside the other tests. Both unchanged host inventory suites pass. Editing either test file alone leaves runtime translation keys unchanged. The registration itself changes lib.rs, which is part of the fingerprint. Translator source changes invalidate shader translations and may require a warm-manifest rebuild.

### Bound the shared upscaler grid to the final gather capacity

[Patch 420](../patches/DILIH/compat-main/420-lighting-tile-budget.patch) adapts [DILIH's bound the shared upscaler grid to the final gather capacity](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlss.rs). Keep the [shared F10 sizing path](https://github.com/larpcity/larp/pull/6606) and apply the [DILIH width limit](https://github.com/RicerBoy/DropItLikeItsHot/issues/228) and four-dispatch budget there. Preserve the portrait height limit. Wide or tall outputs can use a smaller internal size. 3840x2160 Performance remains 1920x1088. Checked five sizing tests and a separate grid sweep against the actual F10 helper and dispatch constants. No shader or pipeline cache change.

### Tag the primary plane before the interface on Streamline presents

[Patch 421](../patches/DILIH/compat-main/421-streamline-primary-plane.patch) adapts [DILIH's tag the primary plane before the interface on streamline presents](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/dlssfg.rs). Record the window-sized primary colour on the existing present list. Copy at matching sizes or draw through the same scaling path. Keep a destination per proxy buffer and retire the tagged colour with depth and motion. Skip the work for generation off, readbacks, missing inputs or LARP_FG_HUDLESS=0. Clear missing tags. Eight isolated ABI and tag tests passed. GPU validation of resizes, bars and frame generation remains pending. No shader or pipeline cache change.

### Distinguish DualSense from DualShock across HID and SDL

[Patch 422](../patches/DILIH/compat-main/422-dual-reader-pad-kinds.patch) adapts [DILIH's distinguish dualsense from dualshock across hid and sdl](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/playstation.rs). Port the [late connection fix](https://github.com/RicerBoy/DropItLikeItsHot/issues/239). Publish a pair of presence bits for each reader, including when a DualSense disconnects while a DualShock remains. Keep prompts for either kind but apply automatic triggers and the PS5 rumble curve only to DualSense. Verified the donor regression and 128 reader transitions in isolation. Physical controller testing remains outstanding. No shader or pipeline cache change.

### Follow title light bar effects independently of trigger feedback

[Patch 423](../patches/DILIH/compat-main/423-independent-lightbar.patch) adapts [DILIH's follow title light bar effects independently of trigger feedback](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-hle/src/modules/gameinput/playstation.rs). Retain the title colour hook for DualShock and DualSense even if adaptive triggers are disabled. Skip the trigger decoder and do not install the notch or rumble hooks for light-only use. Accept LARP_DS_LIGHTBAR=0 as off and keep live F10 overrides. Three isolated parser and live override tests passed. Physical controller testing remains outstanding. No shader or pipeline cache change.

### Release idle host copies sooner under the DILIH memory policy

[Patch 424](../patches/DILIH/compat-main/424-idle-shadow-timeout.patch) adapts [DILIH's release idle host copies sooner under the dilih memory policy](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host.rs). Restore [GIMZZY and StarRock’s idle policy via DILIH #239](https://github.com/RicerBoy/DropItLikeItsHot/pull/239). LARP_MEMORY_SAVER defaults to on. Loose shadows become eligible after 5 seconds, or 3 below 4 GiB free. Off restores 10 and 5 seconds. Below 2 GiB both keep the 2-second floor. Auto enables this on systems with at most 32 GiB installed, queried once via Windows. Preserve host VRAM pressure, reference and ownership checks. Donor test and boundary checks passed in seven isolated processes. Shorter retention may increase later uploads. No shader or pipeline cache change.

### Preserve small streaming categories when the pool shrinks

[Patch 425](../patches/DILIH/compat-main/425-small-stream-categories.patch) adapts [DILIH's preserve small streaming categories when the pool shrinks](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pager.rs). Port Akspro2006’s [#3895](https://github.com/larpcity/larp/pull/3895) through DILIH. Keep categories up to 16 MiB capped by the lowered pool, while large categories still scale to 64 KiB pages. [#2689](https://github.com/larpcity/larp/pull/2689) instead keeps every category by default. Preserve #6659 and avoid redundant volatile writes. The original test and a boundary sweep passed. A map transition at 2,000 MiB on a 4 GiB adapter remains unverified. This does not affect a run where the pool is unchanged. No shader or pipeline cache change.

### Respect MenuMouse when selecting map controls

[Patch 426](../patches/DILIH/compat-main/426-map-mouse-binding.patch) adapts [DILIH's respect menumouse when selecting map controls](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/launcher/Launcher.cs#L1392-L1403). The host reads `MenuMouse=off` from the selected bindings once, unless `LARP_MAP_MOUSE` explicitly selects a mode. For native input, set `LARP_NATIVE_INPUT=1` in `user.env` and point `LARP_MNK_BINDINGS` and `LARP_NATIVE_BINDINGS` to the same bindings file. Leave `LARP_MENU_POINTER` unset as in the donor launcher. Missing bindings retain the host default. No shader or pipeline cache change.

### Restrict automatic pipeline cleanup to gameplay

[Patch 427](../patches/DILIH/compat-main/427-prune-only-on-execute.patch) adapts [DILIH's restrict automatic pipeline cleanup to gameplay](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/run.rs#L52-L55). Follow the execution guard when starting the background sweep. An import check without `--execute` must never schedule cleanup, even if it opens the default blob store. Manual cleanup and store leases are unchanged. No shader or pipeline cache change.

### Keep offline worker and pruning settings out of the manifest key

[Patch 428](../patches/DILIH/compat-main/428-maintenance-manifest.patch) adapts [DILIH's keep offline worker and pruning settings out of the manifest key](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/precompile.rs#L46-L76). Use [LarpCity’s runtime-only rule](https://github.com/larpcity/larp/pull/6640) for `LARP_PRECOMPILE_MEMORY_CAP` and the [cleanup controls](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-pipeline/src/prune.rs) `LARP_CACHE_PRUNE` and `LARP_CACHE_MAX_GB`. They change job counts or cleanup policy. The manifest still requires matching translation inputs and the selected pipeline directory. Missing blobs still require compilation. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Keep input and diagnostic paths out of warm pipeline identity

[Patch 429](../patches/DILIH/compat-main/429-runtime-controls-manifest.patch) adapts [DILIH's keep input and diagnostic paths out of warm pipeline identity](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/manifest.rs#L54-L86). Match nine exact donor names for the banner, live file path, launcher log lookup, offline listings and key dumps, native bindings, mouse confinement and exit handling. Extend the [upstream identity test](https://github.com/larpcity/larp/pull/6640). Keep unknown live settings, the game directory and language in the identity. This avoids accepting unreviewed changes through a broad prefix exemption. Changed pipeline sources refresh the warm manifest. Existing native blob and shader identities stay valid.

### Bound explicit streaming requests by discrete adapter memory

[Patch 430](../patches/DILIH/compat-main/430-explicit-stream-budget.patch) adapts [DILIH's bound explicit streaming requests by discrete adapter memory](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pager.rs#L209-L215). A nonzero `--stream-budget` above the dedicated capacity of a known discrete adapter is capped at that capacity in 64 KiB units and reported. Use the existing host adapter query and preserve the [LarpCity UMA distinction](https://github.com/larpcity/larp/pull/6282). A shared-memory reservation or missing adapter reading cannot lower the request. Keep the title ceiling, category ratios, explicit precedence and automatic policy unchanged. No shader or pipeline cache change.

### Initialize the GPU test host after the queue and depth bias ports

[Patch 431](../patches/DILIH/compat-main/431-mock-host-fields.patch) adapts [DILIH's initialize the gpu test host after the queue and depth bias ports](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/host.rs). Patches 125 and 252 extend `Host`. Initialize the [LarpCity test fixture](https://github.com/larpcity/larp/pull/6473) with no outstanding asynchronous build and unsupported dynamic depth bias. Keep [the queue ordering checks](https://github.com/larpcity/larp/pull/6189) and production paths unchanged. Both constructors now supply all 30 fields. No shader or pipeline cache change.

### Retain the overlay and decompression dependency notices

[Patch 432](../patches/DILIH/compat-main/432-dependency-notices.patch) adapts [DILIH's retain the overlay and decompression dependency notices](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/package/bin/licenses/fontdue/fontdue-LICENSE-MIT.txt). Carry the six fontdue notices and both [libdeflate notices](https://github.com/RicerBoy/DropItLikeItsHot/tree/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/package/bin/licenses/libdeflate) with the preview. The ttf-parser notice omits a final empty line for strict patch replay. No executable logic, cache changes, fonts or binary inputs.

### Allow temporary draw skips during pipeline compilation

[Patch 433](../patches/DILIH/compat-main/433-opt-in-async-draw.patch) adapts [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/make.rs#L526-L545). Only `LARP_COMPILE_ASYNC=1` skips waiting for eligible geometry. This can omit a draw and cause pop-in. Leave it unset for comparisons. Retain the normal cull, screen, compute, lasting and chunk waits. Count skips after the readiness recheck. The isolated wait matrix matched the host in all 3,072 default cases. No shader translation change.

### Select the discrete streaming policy explicitly

[Patch 434](../patches/DILIH/compat-main/434-discrete-stream-policy.patch) adapts [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pager.rs#L275-L288). Unset keeps LarpCity automatic limits with the 2,400 MiB floor. On known discrete adapters only, `LARP_STREAM_AUTO=0` leaves the title budget alone and `=1` selects the donor third-share policy with a 1,536 MiB floor. Explicit budgets still win. Preserve UMA protection. Nine isolated budget tests passed. No shader translation change.

### Offer the larger standard display pool

[Patch 435](../patches/DILIH/compat-main/435-optional-display-pool.patch) adapts [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/apps/larp/src/hooks.rs#L393-L447). `LARP_DILIH_DISPLAY_POOL=1` opts into a 192 MiB minimum for triple buffering on standard modes. Native ultrawide keeps its existing layout. Check the retail image and instruction bytes, retaining host sizing on a mismatch. Six isolated layout tests passed. No shader translation change.

### Opt in to NVIDIA shader heap updates

[Patch 436](../patches/DILIH/compat-main/436-startup-heap-opt-in.patch) adapts [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/nvprofile.rs#L72-L101). Startup stays read-only unless `LARP_NVPROFILE=1` is set for execution. This writes a persistent driver setting. Only update an existing LARP profile when the executable path and basename agree. Use `nv-profile` for first setup. Do not register siblings or touch cache paths. Target 1,024 MiB below 11 GiB or 2,048 MiB otherwise, correcting legacy 1,536 and 3,072 MiB values. Verified 480 simulated combinations with no driver writes.

### Import missing install data only when requested

[Patch 437](../patches/DILIH/compat-main/437-optional-save-import.patch) adapts [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-core/src/seed.rs). `LARP_IMPORT_SAVES=1` enables import from the installation data folder on direct execution without `LARP_DATA_DIR`. Standard launchers and fixtures that set that path stay isolated. The donor copies missing settings and eligible data when the user has no saves. Publish verified copies without replacing a competing writer. Linked paths are refused and the destination must support hard links. Six isolated tests passed on Windows, including eight concurrent writers. No cache files are imported by the launcher.

### Keep runtime-only scheduling choices out of the warm manifest key

[Patch 438](../patches/DILIH/compat-main/438-runtime-policy-identity.patch) adapts [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/blob/dfd823f2cdd918b28ff1a00c91120e42d36b48b6/crates/larp-gpu/src/pipeline/manifest.rs). The three scheduling, streaming and display allocation switches do not describe a shader or pipeline. Exempt their exact names only. Keep imported settings, driver policy and unknown suffixes conservative. The isolated manifest predicate test passed. For LarpCity defaults leave all five options above unset. Set overrides only in the private launcher configuration, except direct save import which requires a process environment without a launcher data path.

## Main compatibility and regression checks

These small adaptations follow [DILIH 1.4.1](https://github.com/RicerBoy/DropItLikeItsHot/tree/dfd823f2cdd918b28ff1a00c91120e42d36b48b6) on [LarpCity main](https://github.com/larpcity/larp/tree/cc19ff33895831cb36d55e4f6ad0d1db10a66774). The [ordered manifest](../configuration/dilih-main.json) records each file, SHA-256 and output tree. Translation edits can invalidate shader caches. The manifest change can invalidate pipeline sets. Recheck cache identities before reusing any warm seed.

| Patch | Purpose and checks |
| --- | --- |
| 439 | Return released heap ranges before selecting spare heaps. Restore free-range coalescing and retain only the requested empty heaps. Exercise adjacent returns and spare retention. |
| 440 | Use the submitted storage request for diagnostic options. Read options from the request that owns the transfer instead of a missing binding. |
| 441 | Compare tile operands as slices. Accept the integrated operand container while preserving exact instruction and register matching. |
| 442 | Remove the unused presenter watch constructor. Use the existing default initializer owned by the presenter. |
| 443 | Gate position-fetch reporting with its caller. Keep diagnostic reporting in diagnostics builds while retaining the same runtime activation checks. |
| 444 | Release the audio test snapshot guard before publication. Prevent a same-thread lock cycle in the ring test without changing production audio timing. |
| 445 | Test controller trigger transitions with explicit focus. Exercise both unfocused release and focused transitions without requiring a foreground desktop. |
| 446 | Map restart reasons across supported locales. Cover delayed settings, translate the trim reason and shorten three Russian labels to fit the existing checks. |
| 447 | List language values before free-form alternatives. Keep the generated choice list parsable while retaining locale tags and system aliases. |
| 448 | Align the motion-vector generator with its output limit. Match the three generated frames supported by the donor output contract. Keep frame generation disabled in comparisons. |
| 449 | Cover integrated sources in the pipeline manifest. Hash descriptor, draw, pipeline, capability, position-fetch and RT dependencies. Document runtime-only imports and keep the transitive check active. |
| 450 | Ignore detached calls when remapping function IDs. Use only calls still in a block when compacting functions or identifying heap indices. Removed calls may retain obsolete IDs. |
| 451 | Recognize wave32 interval scans before CFG cleanup. Run the existing guarded matcher while both loop exits remain visible. Keep divergent and non-wave32 cases protected. |
| 452 | Narrow unused load lanes before combining adjacent reads. Expose adjacent reads within the same optimization run. Verify the original load plan and the combined pass across stores and clamps. |
| 453 | Check both provably bounded and unbounded shader clamps. Retain the upstream range proof and verify that unknown inputs still keep their clamp. |
| 454 | Exercise live signed heap-index diamonds in the interpreter. Keep the original 300 seeds and add 100 cases for the guarded branch pattern. Preserve output and rewrite thresholds. |
| 455 | Check reference and integrated DXIL separately. Run unchanged upstream goldens in a child process with three donor switches off. Parse the integrated container and compare repeated translations. |
| 456 | Clean up test-only imports and function pointer conversions. Keep the hook pointer conversion explicit and drop unnecessary mutability in the stream fixture. |

Run the [validation workflow](Validation.md) on a clean replay. Confirm shader and pipeline identity, rendering and pacing separately. Unit tests cannot establish gameplay parity.
