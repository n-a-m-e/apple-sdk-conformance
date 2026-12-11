# Disposable declarative experiments

Branch from a reviewed clean-conformance commit, e.g. experiment/uuid. Copy
experiment.example.nix to experiment.nix. Each case specifies one exact
application, target, SDK, compiler, linker and optional alignment. The planner
adds matching native references; impossible cases fail evaluation, and both
replicas remain mandatory. The normal smoke/full/experimental profiles do not
select variants. No workflow per experiment and no results in Git.

Variants inherit an existing Linux SDK, Nix compiler or linker definition.
Only named variants can add patches; do not alter shared base definitions to
test a hypothesis. Place local unified diffs beneath patches/ or specify
HTTPS upstream patches with SRI SHA256 hashes. The registry records local
patch content hashes and uses Nix's native patch phase after base package patches. SDK variants retain the original SDK hash and
separately record the patched compilation and linked SDK hashes. Experimental
patch variants are diagnostic, never official qualification. Native Xcode
is not patched or exported. No vendor source or binary is committed.

Shared package interface: import ./default.nix. Source revision locks are in
ci/sources.nix and SDK archive hashes in sdks.nix. This is a pinned Nix import
interface, not a flake.lock; no lock hash has been fabricated. Nixpkgs'
default signed substituter remains available; the pinned cache-nix-action
also caches runner Nix stores by OS, architecture, replica, shard and
definition digest. GitHub cache visibility is branch-scoped (default branch
caches may be restored); cross-branch shared custom closures would require
a separately configured trusted signed substituter. No custom cache service
or credentials are assumed. Fresh application compilation remains outside
the Nix store and never uses cached application objects or payloads.

Validate without building: nix eval --json --file ci/check-plan.nix.
Review the resolved focused plan with nix eval --json --file ci/plan.nix
--argstr scope focused. Do not activate until approved. Once approved, a
change to ci/start.json containing {"scope":"focused"} on experiment/**
triggers the common workflow. The stable branch still uses the existing
activation path. Record conclusions in an issue; extract only useful
regressions into a clean PR and delete the experimental branch.

Linker source transformations use standard unified patches. SDK target and reference-dependent stub preparation still use shared transformations because their input contents and values vary by SDK/attempt.

Focused experiments may also select only upstream regression suites (`cases = []; regressions = [ "llvm22" ];`). Empty job matrices are skipped. Linux-only dependency caching roots the requested SDK/compiler/linker/inspection closures for GC; macOS stores are never uploaded. The LLVM22 header-reservation edit is included in the LLVM22 patch against the actual pinned release 22.1.8.

All six Mold transformations now use ordered standard unified diffs against the pinned Mold revision (including synthetic identity, which remains diagnostic-only). Source-context and transformation equivalence were checked in memory; actual Nix patchPhase/build parity remains untested. The synthetic profile retains its declared metadata configuration and patched writer digest in package evidence.

The six pinned LLVM releases use four patch files: 18, 19/20, 21/23 and 22. Shared pairs have identical hunk bodies after ignoring line offsets; each release's source replacements were checked in memory before consolidation. LLVM22 also includes the existing stub-alignment and header-reservation modifications. The old override chain and Python source-edit script were removed. A common pinned Git fetch helper is shared by Mold and cctools. No source checkout, Nix build, patchPhase execution or Actions run was performed in this migration; these are structural/source-context checks only.
