# Clean Apple SDK conformance

A new minimal architecture, not a historical results migration. Main remains untouched. No workflow runs until deliberate activation.

- sdks.nix: SDK source pins and target capabilities.
- ci/apps.nix: reference fixture and application definitions.
- ci/linkers.nix: linker profiles and scopes.
- ci/plan.nix: resolved test matrix including reasons for all exclusions.
- ci/sdk.nix / ci/linker-package.nix: one materialisation interface each.
- scripts/build.sh: one fresh compile/link/package adapter.
- scripts/verify.py: one report, independent replicas, original payload equality.
- tests/mandatory.json / tests/expectations.json: contract and advisory expectations.
- Two workflow YAML files. Matrix jobs carry only a shard ID, runner and replica; the archived plan is the single source of full cases.

Smoke covers minimal assembly and Handmade C, native Apple and shared/synthetic Mold with MiniDarwin. Full adds iSim, RavynOS, classic cctools and LLVM22. Experimental adds other pinned LLD versions with MiniDarwin. All are unqualified in this branch until fresh execution. New SDKs, linkers and applications are added as data, not as workflows. Other previously tested SDK families and alternative linkers need admission into the generic adapter; the common pinned LLVM Mach-O lit/FileCheck subset is included in full and experimental scopes, executed by the same worker. Hestia caching and runtime testing remain future extensions. Do not copy old results.

## Activation
First review the structure. To explicitly start a fresh run, add ci/start.json with {"scope":"smoke"} on clean-conformance. A change to this path is the only push trigger. GitHub dispatch normally requires a default-branch workflow definition; the path trigger avoids touching main. No automatic PR or scheduled triggers. No historical artifacts are downloaded. Only full workflow reruns are supported: artifacts and the resolved plan are bound to the current run attempt; a partial rerun intentionally cannot borrow earlier attempt artifacts. Same-run reference artifacts are used only for comparison and optional public-stub version alignment, never as build objects or SDKs.

## Design references
Rust and Wasmtime: generated matrices. Nix/Nixpkgs/Hestia: separate evaluation, packages and checks. Meson/Emscripten/Crosstool-NG/WASI SDK: reusable platform/toolchain jobs. Zephyr: resolved plans. WPT/Mesa: expectations and failures. Khronos CTS: mandatory lists. Zig: target dimensions. LLVM: upstream lit/FileCheck. Kubernetes: history distinct from outcomes. Rebuilderd: independent reproduction. See docs/design.md. Inspect all three scopes without building applications with `nix eval --json --file ci/check-plan.nix`. The first activation must run these checks and fresh smoke only.

Compiler choice is a separate matrix dimension (`ci/compilers.nix`), initially Apple Clang and pinned LLVM 22 Clang. A linker-version sweep does not implicitly change the compiler. New compiler pins can be added without changing workflow YAML.

## Disposable experiments

See [declarative experiment interface](docs/experiments.md). `default.nix` exposes the common registry, planner and package functions. `experiment.example.nix` is inert; focused experiments inherit the baseline on `experiment/**` branches. Standard Nix patch variants are diagnostic-only. No activation file is included.

Linker source modifications are ordinary unified diffs in `patches/`, selected by feature in `ci/compatibility.nix`. `ci/source-lock.json` records immutable dependency inputs; `ci/check-registry.nix` enforces patch coverage and active definitions. See [declarative experiments](docs/experiments.md).

The pinned flake exposes packages and structure checks; `ci/affected.nix` compares derivation/definition snapshots, `tests/qualification.json` versions qualification criteria, and focused experiments can select lit tests, compare controls, and opt into Hestia dependency caching. NAR lock generation and actual execution remain pending.

The workflow layer now has twelve files; see docs/experiments.md. All are deliberately activated. The original generic build worker is removed; original-input candidates run independently of reference builds. Official apps and reprotest use separately selected fresh runs.
