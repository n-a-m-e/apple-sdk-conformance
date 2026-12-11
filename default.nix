# Shared Nix API (no IFD, no fetched source needed for planning).
{
  registry = import ./ci/registry.nix {};
  plan = import ./ci/plan.nix;
  checks = import ./ci/check-plan.nix;
  registryChecks = import ./ci/check-registry.nix;
  sdk = import ./ci/sdk.nix;
  compiler = import ./ci/compiler-package.nix;
  linker = import ./ci/linker-package.nix;
  compatibility = import ./ci/compatibility.nix;
  sources = import ./ci/sources.nix;
}
