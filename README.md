# Apple SDK conformance

Compare independently compiled unsigned application payloads from public Linux SDKs, compilers and linkers with native Apple builds. See [core objectives](AGENTS.md).

- Nix defines immutable dependencies and selected cases; Hestia prepares and caches Nix dependency derivations.
- GitHub Actions runs fresh independent replicas and transfers measured outputs using artifacts.
- The independent verifier compares original bytes and writes JSON. Upstream test reports are retained.
- Upstream sources are fetched at pinned revisions, not vendored. Proprietary SDKs remain on macOS.

The branch is inactive. Generate and review a genuine flake.lock before conformance activation. Neither lock generation nor execution is authorised yet. See [experiment usage](docs/experiments.md).
