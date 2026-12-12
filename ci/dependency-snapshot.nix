# Definition snapshot, not historical test evidence. No packages are built.
{ inputs, packages }:
let
  r = import ./registry.nix {};
  sources = import ./sources.nix;
  digest = p: builtins.hashFile "sha256" p;
in {
  schema = 1;
  derivations = builtins.mapAttrs (_: p: p.drvPath) packages;
  definitions = r;
  inputs = builtins.mapAttrs (_: v: { inherit (v) rev narHash; }) (builtins.removeAttrs inputs [ "self" ]);
  shared = map digest [ ./plan.nix ./registry.nix ./package-overrides.nix ./patches.nix
    ../scripts/build.sh ../scripts/prepare-bundle.py ../scripts/shard.sh ../scripts/verify.py ../scripts/evidence.py ../scripts/junit_report.py ../scripts/upstream-lit.sh
    ../scripts/linker-environment.sh ../scripts/dependencies.sh ../scripts/select-official-xcode.sh
    ../scripts/retarget-sdk-stubs.sh ../scripts/align-libsystem-version.py
    ../minimal-build-profiles.nix ../xcode-policy.nix ../tests/mandatory.json
    ../tests/expectations.json ../tests/qualification.json ../.github/workflows/candidate.yml ../.github/workflows/reference.yml ../.github/workflows/regression.yml ../.github/workflows/dependencies.yml ../.github/workflows/conformance.yml ./dependency-roots.nix ./sdk-assembly.nix ./sdk-source.nix ./sdk-retarget.nix ./scalino-sdk.nix ./check-lock.nix ../scripts/retarget-zig-targets.py ../scripts/prepare-dependencies.sh ../.github/actions/dependency-cache/action.yml ../tests/upstream-macho/suite.json ../tests/upstream-macho/lit.cfg.py
    ../tests/minimal-arm64.s ../tests/minimal-x86_64.s ];
  lit = builtins.intersectAttrs { lit = null; lit22 = null; lit23 = null; } sources.lock.git;
}
