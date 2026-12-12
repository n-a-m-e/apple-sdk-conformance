# Apple SDK conformance

A greenfield conformance project for public Apple-compatible SDKs, compilers and linkers. Compare fresh, independently built unsigned applications with native Apple references. No proprietary SDK is copied off macOS.

## Architecture

- `flake.nix` and `ci/packages.nix`: native package set, dependency jobs and structural checks. A reviewed native lock is required for the Hestia matrix pilot; the core lock still needs generation.
- `ci/scenarios.nix`: explicit routine application scenarios. `ci/plan.nix` resolves only requested rows and their native references.
- `sdks.nix` and `ci/{apps,compilers,linkers}.nix`: reusable definitions, with normalised SDK preparation and ordinary Nix patches.
- `tests/`: declarative qualification contracts and selections of pinned upstream tests.
- `scripts/`: shared build, canonical packaging, evidence integrity and domain-specific comparisons.
- `.github/workflows/`: responsibility-specific CI entry points.

Smoke, full and experimental scopes are cumulative; they run genuine linker configurations with no reference-derived alignment. Retargeted SDKs remain explicitly diagnostic. Focused experiments select exact cases and may explicitly request synthetic or aligned variants. See [experiment usage](docs/experiments.md).

## Evidence

Each application case is built twice on independent runners. Cache dependencies only, never measured application products. Compare original executable and complete canonical payload bytes, record source and tool identities, and distinguish measured failures from missing or invalid evidence. Native runtime and compile-only capability tests are separate observations.

## Activation

The branch is intentionally inactive. Only explicit dispatch or a change to `ci/start.json` activates conformance; no automatic PR or scheduled runs. Use `{"scope":"smoke"}` for initial fresh smoke after validation is authorised. Standalone dispatch may require promotion to the default branch. Do not reuse prior run-attempt artifacts. All definitions remain unqualified until fresh execution. Core source revisions are declared once in flake.nix; the manifest retains tree identities and on-demand pins. The core NAR lock and execution validation remain outstanding.
