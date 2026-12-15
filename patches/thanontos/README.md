# Thanontos shader translation pilot

Select `-Series RecorderDilihThanontos` with Build.ps1 in a new output directory.
The replay order is Recorder → DILIH → Thanontos → production adaptations.
The standard build remains unchanged. The pilot retains 16 compute programs.
The [surface patch](c88cbb96f04d4e969d9b3dc22773caa2ca195ac5/compat-main/retain-surface-shaders.patch)
selects four projected decal and two water transmission programs.
The [shadow and reflection patch](c88cbb96f04d4e969d9b3dc22773caa2ca195ac5/compat-main/retain-shadows-reflections.patch)
adds seven local light variants, tiled cascaded shadows and the main and far
reflection traces. The build and package validator share the allowlist in
`apps/larp/retained-shaders.txt`. Ship the matching metadata and heap and
vendor variants, including the NVIDIA build of `191ecaed66eea3b1`.

For visual checks compare the same view at rest and in motion. Inspect sunlit
hands, local shadows and reflected silhouettes independently. Water transmission
and reflection tracing are separate passes. Screen-space reflections may also
contribute. Loading a replacement does not prove that a frame dispatched it.

When updating the earlier translation-only pilot, remove its `LARP_SHADER_REPLACE=0`
override and replace the entire shader folder with the one from the same build.
Do not overlay it on a larger pack. Changing the inventory can trigger cache preparation.

The [replay manifest](../../configuration/thanontos.json) pins the input tree,
patch checksums, intermediate trees and resulting production trees. The translator
tree at [v1.0.13](https://git.gtahub.st/Thanontos/CNF-Inevitable-Build/src/commit/c4d86da760843d8b86906ae6b892d67a6b0f2555)
matches v1.0.11. Preserve the donor's GPL-3.0 credits, including PlutoVamp/pluto-launcher
for the reflection and probe query work. The archived translator diffs are scoped to
crates/larp-shader and exclude game inputs and compiled shaders.

- [Site support](07abe2251661a734df6a650148378436cebc93da/translator.patch) and
  [query tables](777a38fc8a723da8adfdc3aed9713cf57ce77929/translator.patch) are adapted
  in [compat-main](777a38fc8a723da8adfdc3aed9713cf57ce77929/compat-main).
  The bridges preserve host guards, bind heap views for translated queries and limit
  the larger proof budget to eligible programs.
- [Wave and memory guards](e517a601c98a326265cd6bbe20739a7519574b69/compat-main/wave-guards.patch)
  keep the existing water and shadow safeguards.
- The submerged volumetrics change below applies directly.

Validate with replacements disabled and both host wave limits. Check translator
refusals as well as the process exit code. The wave32 projected-decal
program e4a9f58e3acfcf7b exposed a divergent loop barrier in a transformed form.
The [branch retry](c88cbb96f04d4e969d9b3dc22773caa2ca195ac5/compat-main/branch-retry.patch)
only retries reviewed whole-wave rules when pairing fails on wave32. It requires
a 32-lane result with no flagged loop barrier. The original descriptor refusal
remains in effect when the retry fails. The [registry checks](777a38fc8a723da8adfdc3aed9713cf57ce77929/compat-main/site-registry.patch)
verify the planner interface and identify per-program data by its registry include.
The recorder timing patch is applied to the verified final stack. Translation
validation alone does not establish visual parity or safe in-game execution.

## Inevitable Build v1.0.11

[Upstream source](https://git.gtahub.st/Thanontos/CNF-Inevitable-Build/src/commit/c88cbb96f04d4e969d9b3dc22773caa2ca195ac5) · [GPL-3.0 license](https://git.gtahub.st/Thanontos/CNF-Inevitable-Build/src/commit/c88cbb96f04d4e969d9b3dc22773caa2ca195ac5/LICENSE) · [Credits](https://git.gtahub.st/Thanontos/CNF-Inevitable-Build/src/commit/c88cbb96f04d4e969d9b3dc22773caa2ca195ac5/CREDITS.md)

[Translator patch](c88cbb96f04d4e969d9b3dc22773caa2ca195ac5/translator.patch) is the complete crates/larp-shader diff
from 15408289aa0d1a6d8ab17ab778a79d9d1b718cda to c88cbb96f04d4e969d9b3dc22773caa2ca195ac5.
SHA-256 is 9af6a809838e36f73c35cfd93d266d2600f38f23cbe974568b2c743940cf5d1a.
Recreate with Git diff using --full-index --binary --no-ext-diff --no-textconv and the path above.
It adds scalar escape analysis, guarded wave reads and tests for the two-half treatment
of submerged volumetrics (926c46bab3b86bd6). The existing replacement can mask this route.
Changes to translator sources can invalidate shader translations and warm pipelines.

## Isolated native translation experiment

Run from a clean output directory using PowerShell 7.4 or later.

```powershell
./Build.ps1 -Series RecorderDilihThanontos -NativeTranslation -Output ./build/native-trial
```

The [native manifest](../../configuration/native-translation.json) applies after
recorder timing. The experiment retains the source catalogue for comparison.
The Cargo feature skips replacement compilation and initializes an empty
registry even when the launcher points at an existing pack. Verify the empty
embedded inventory and absence of a packaged shader-replace folder. The
ordinary pilot still ships the 16-program comparison pack.

- Water transmission keeps the thread-zero comparisons in both copies.
  The existing lowering emits one writer for the shared min and max identities,
  even when the first pixel is dry. Check both halves of an 8 by 8 group.
- Full-resolution local shadows redirect inactive lanes to shared word zero
  for the guarded read. Active lanes keep the computed address.
- Both changes use existing per-program cache rules. Prepare a separate cache
  with the same full catalogue and startup policy as the control.

Validate translations for 32- and 64-lane hosts. Compare hands under sun and
local lights, road decals, water boundaries and moving reflections against the
16-program control. Offline validation cannot establish visual parity. The
control resolved the observed hand and water defects in a manual playtest.
The source of the remaining road grain is unresolved.
