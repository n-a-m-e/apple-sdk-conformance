# Apple SDK conformance

Compare independently compiled unsigned application payloads from public Linux SDKs, compilers and linkers with native Apple builds. See [core objectives](AGENTS.md).

- Nix defines immutable dependencies and selected cases; Hestia prepares and caches Nix dependency derivations.
- GitHub Actions runs fresh independent replicas and transfers measured outputs using artifacts.
- The independent verifier compares original bytes and writes JSON. Upstream test reports are retained.
- Upstream sources are fetched at pinned revisions, not vendored. Proprietary SDKs remain on macOS.

The native Nix lock was generated and validated by [run 49176786045](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/49176786045) and reviewed against all direct pins and upstream transitive locks. The branch remains inactive; structural validation and fresh conformance execution are not yet authorised. See [experiment usage](docs/experiments.md).
