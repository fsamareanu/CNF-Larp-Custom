# Input archive and automatic fallback

The frozen candidate manifest pins the upstream main, every selected upstream and fork PR head, standalone fork commits and the #433 source commit. The checked-in patch index maps every selected integration (including adapted RR and wheelchair) to a source archive and identifies every reference/port patch by its Git blob ID. These files are source diffs, not complete Git objects. They are preserved even when the integration uses an original native merge. The existing adapted ports, #209 and #3096 directly consume local archives.

## Where bundles are stored

The updater creates and verifies a self-contained Git bundle for each exact set of pinned refs and commits. Local bundles live in the repository's ignored `backups/` directory. Published bundles live under `backups/` on the independent `archive/frozen-inputs` branch. Recovery also checks the older bundle paths on that branch.

## Automatic behavior

1. A fresh attempt without `-FrozenInputs` fetches live heads normally. An explicit `-FrozenInputs` replay restores the exact revisions in that manifest. If live metadata describes a different PR head, the audit checks the indexed archive and local pinned object and records the evidence source.
2. If a source fetch fails, the updater selects the entire explicit frozen manifest, or the repository's reviewed frozen manifest if none was specified. It checks that the selected stack and archive identities match. No partial mixture of online and old revisions is allowed.
3. Exact cached Git objects are preferred. Otherwise it restores the exact self-contained bundle from backups or the custom repository's archive/frozen-inputs branch (including a previously fetched branch when offline). It can also retry the original exact commit SHAs if PR refs have disappeared.
4. Before a new attempt is persisted, archive bytes and heads are checked, and a complete Git bundle is created. It is verified and unbundled in an empty bare Git repository, with every expected ref and object graph checked. Resume restores missing attempt refs from exact objects but rejects conflicting pinned refs.
5. Auditing and existing conflict handling continue. If live PR metadata is unavailable for an exactly archived and locally present input, the audit records archive-object rather than claiming a live merge state; ancestry and diff evidence are recomputed and human review remains mandatory. A reachable changed PR head still stops the attempt.
6. If the required history cannot be restored, stop before patching or building. Blindly applying reference archives for stacked or partially upstreamed PRs can duplicate changes or undo newer fixes. Never invent original SHAs or skip an integration.

## Permanent repository archive

The [Archive frozen LARP Git inputs workflow](../.github/workflows/archive-frozen-inputs.yml) runs on matching pushes and supports manual dispatch. It publishes verified bundles to this repository's `archive/frozen-inputs` branch. Each bundle's filename is a SHA-256 fingerprint of the exact ref map. Existing bundles are retained.

Publication uses ordered binary parts of at most 64 MiB under `<bundle-name>.parts/`. The `manifest.json` records the sizes and SHA-256 hashes of every part and the reconstructed bundle. Recovery verifies the hashes, refs, and Git objects before importing them. Legacy single-file bundles remain supported. The workflow checks corruption and missing-part rejection and reads back the published archive for verification.

On Windows, create a verified local copy independently:

    .\scripts\backup\Backup-FrozenInputs.ps1

Or let the normal AuditOnly attempt generate it. Keep the generated bundle in backups or back it up externally. Confirm the workflow succeeded and the corresponding bundle exists in the archive branch before relying on recovery on a fresh machine. The workflow may require Actions to be enabled and permission to write the archive branch. The standalone script is also a manual fallback if CI is disabled.

This backup protects source inputs, not the Windows toolchain, Cargo dependency downloads, external openNR DLL, NVIDIA SDK components, game data or proprietary assets. The source-only ZIP does not preserve original history. A validated build must still pass the complete native replay and regression gates. Historical attempts are replayable when their exact original object set is available; newly indexed archives cover the current frozen candidate.

## PR #3096

The complete reference archive is patches/larpcity/larp/PR3096.patch, pinned at c45ddd142974c1ace97c4f1b83febaaff35859e0. Its nine files include all seven HLSL replacements, two translated writer rules (four Code entries), and the shader atlas regression. Apply together after #521; no runtime switch. The port checks the archive's exact normalized Git blob ID, strict forward/reverse apply and staged diff. Source-context checks passed, native replay is pending.
