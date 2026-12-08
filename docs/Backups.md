# Exact Git input bundles

The updater creates and verifies a self-contained bundle keyed by every pinned input ref and commit. Local bundles live in the ignored root `backups/` directory. The archive workflow publishes verified bundles under `backups/` on the independent `archive/frozen-inputs` branch. Recovery also reads bundles stored at the previous path on that branch. See the [input backup procedure](Input-Backup.md).

Published bundles use <bundle-name>.parts/manifest.json and ordered binary parts of at most 64 MiB. Each part and the reconstructed bundle have SHA-256 checksums; the original ref and object verification still applies.
