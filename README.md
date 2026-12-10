# Apple SDK conformance

Independent, GitHub-hosted comparisons of official Apple builds and open-source SDK candidates. No CommonGround-specific code, vendored applications or SDKs. Prefer declarative Nix inputs and upstream build commands. No App Store, paid infrastructure or self-hosted runners.

## First milestone: source retrieval

All active sources in `flake.nix` are pinned to upstream commit IDs inspected through the GitHub API. They are source-only inputs, not locally maintained forks. The root licence files were inspected; this is not a comprehensive audit of dependencies, embedded assets or individual examples.

| Source | Root licence | Proposed use |
| --- | --- | --- |
| Day Showcase | Apache-2.0 | Official macOS reproducibility reference |
| Omarchy Apple Dev | MIT | Native examples |
| Kotlin KMP App Template | Apache-2.0 | Compose reference app |
| PeopleInSpace | Apache-2.0 | Networking and native data reference |
| isim | Apache-2.0 | Compatibility fixtures |
| graphics.gd | MIT | Graphics examples/tooling |
| PadMint | MIT | Native examples/tooling |

Not every source is a standalone app; exact build targets and fixture-specific licences must be checked separately before compilation or distribution.

### Candidates on hold

- Pinball-NS: `ReiniShari/Pinball-NS@0d69d288e0904d550a0243c5ab4db00b425e82b0`; no root licence found, no ROM needed or fetched here. Confirm permission before including in build or distribution experiments.
- xcross examples: `arxdeus/xcross_examples@c4619b8237fe58504ab8dc3c6245bbab210700ca`; examples are a separate submodule of `arxdeus/xcross` (parent commit `c9d6122f93ba64276e9d08b51d24db2a52cbcd42`). Parent licence is AGPL-3.0; no separate root licence was found in the examples repository. Verify fixture licence before enabling.

## CI

The fetch workflow uses GitHub-hosted Linux and macOS runners to resolve the source-only flake and retrieve its inputs. It executes no upstream application code and uploads only the generated lock and source-path metadata. The first run generates a candidate `flake.lock`; compare both runners' lock files and commit the reviewed lock before subsequent compilation. The workflow does not automatically write to the repository.

Next: repeat unsigned official Xcode builds on two clean macOS runners; only after establishing an official baseline compare alternative SDKs. No compilation, SDK compatibility, or reproducibility claims have been established yet.
