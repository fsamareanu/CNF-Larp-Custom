# Exact Git input bundles

The updater creates and verifies a self-contained bundle keyed by every pinned input ref and commit. The archive workflow publishes verified bundles to the independent `archive/frozen-inputs` branch in this same repository. Local bundles may also be retained here. Never commit title files, game assets, proprietary DLLs, or build outputs. See ../Input-Backup.md.

Published bundles use <bundle-name>.parts/manifest.json and ordered binary parts of at most 64 MiB. Each part and the reconstructed bundle have SHA-256 checksums; the original ref and object verification still applies.
