# Disposable declarative experiments

Create a branch from a reviewed clean-conformance commit; copy experiment.example.nix to experiment.nix.
The focused planner selects exact cases and adds their native references. Two fresh independent replicas
remain mandatory; ordinary scopes do not expand with focused-only variants.

## Compatibility and runtime options

Use `compatibility = [ "compact-unwind" "stub-binder" ];` to replace the default feature set.
Feature names and dependencies are in ci/compatibility.nix. Required shared includes are added automatically.
Related hunks are kept together (e.g. bind-only-offset modifies a header and implementation).
Use `compatibility = [];` for no project compatibility patches. Runtime keys are validated against the
selected features. An explicit `runtime = {};` disables all switches; an omitted runtime enables the
default switches for the selected features. False is represented by absence, not the string "0".
The same archived runtime configuration is used by both application and lit runners.

Each LLVM release has three focused controls: the existing patched variant, `llvm22-upstream`
(no project patches, Nixpkgs packaging patches retained), and `llvm22-pristine` (no project or Nixpkgs
patches; the build may fail if packaging patches are necessary). Mold has `mold-upstream`.
Cctools already builds pinned portable upstream source without custom compatibility patches.
No control adds jobs to ordinary scopes. Comparing a patched variant with a pristine build does not
make either Apple provenance. Synthetic metadata remains diagnostic-only.

All SDK/compiler/linker overrides use the same standard Nix patch resolver and typed package override
function. Local diffs are hashed; remote patches require SHA256 SRI hashes. Native Apple tools and SDKs
cannot be patched. Typed options: SDK `retarget` (boolean), Linux tool `doCheck` (boolean), LLVM linker
or Clang `cmakeFlags` (restricted -D options), LLD `packagingPatches` (boolean). No arbitrary shell hooks.
SDK target and fresh-reference stub alignment are shared parameterized transforms, not vendored sources.

## Input locks and checks

ci/source-lock.json centralizes Git revisions and independently retrieved tree IDs, existing SDK archive
SHA256s, LLVM release SHA256s inherited from pinned Nixpkgs, and Actions commit pins. Nixpkgs dependencies
and upstream Cargo.lock are reused. This is a revision/content manifest, not a generated flake.lock:
Nix NAR hashes have not been generated. No source trees, Apple SDKs, binaries or results are committed.
ci/check-registry.nix checks patch coverage, unused permanent definitions, pinned workflow actions,
the lit revision and unpatched controls. The focused planner rejects unused experiment variants.
The checks are included in the existing ci/check-plan.nix, without an additional workflow.

Review: nix eval --json --file ci/check-plan.nix. Focused plan: nix eval --json --file ci/plan.nix --argstr scope focused.
Only after approval change ci/start.json to {"scope":"focused"} on experiment/**. Do not commit that file
during design. Keep conclusions in GitHub issues, promote only useful changes and delete the branch.
Linux dependency caching remains separate by replica and GitHub ref; no cached application products.
Source patch splitting and structural checks require fresh Nix evaluation and build parity before qualification.
