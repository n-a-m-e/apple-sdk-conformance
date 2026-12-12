{ pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.x86_64-linux, inputs ? {} }:
let
  inherit (pkgs) lib;
  active = import ./experiment.nix;
  scopes = [ "smoke" "full" "experimental" ];
  example = import ../experiment.example.nix;
  resolve = scope: experiment: import ./plan.nix { inherit lib scope experiment; };
  plans = map (scope: { experiment = null; plan = resolve scope null; }) scopes
    ++ [{ experiment = example; plan = resolve "focused" example; }]
    ++ map (scenario: let e = {
      name = scenario; hypothesis = "Structural check of focused selection";
      scenarios = [ scenario ];
    }; in { experiment = e; plan = resolve "focused" e; }) (lib.subtractLists scopes (builtins.attrNames (import ./scenarios.nix)))
    ++ lib.optional (active != null) { experiment = active; plan = resolve "focused" active; };
  validate = entry:
    let
      p = entry.plan;
      registry = import ./registry.nix { inherit (entry) experiment; };
      packages = import ./packages.nix { system = "x86_64-linux"; inherit pkgs inputs registry; };
      matrices = [ p.references p.candidates p.regressions ];
      replicas = builtins.concatMap (m: m.include) matrices;
    in
    builtins.all (name: builtins.hasAttr name packages) p.dependencies
    && builtins.all (s:
      lib.sort builtins.lessThan (map (r: r.replica) (builtins.filter (r: r.shard == s.id) replicas)) == [ 1 2 ]) p.shards;
  registryChecks = import ./check-registry.nix;
  sample = resolve "focused" example;
  excludedSample = resolve "focused" (example // { cases = example.cases ++ [
    { app = "handmade"; sdk = "isim"; target = "device"; compiler = "llvm22-clang"; linker = "llvm22-upstream"; }
  ]; });
  sampleRegistry = import ./registry.nix { experiment = example; };
  miniSdks = resolve "focused" { name = "minidarwin-releases"; hypothesis = "SDK release selection"; scenarios = [ "minidarwin-releases" ]; };
  openSdks = resolve "focused" { name = "osxcross-releases"; hypothesis = "SDK release selection"; scenarios = [ "osxcross-releases" ]; };
  zigSdks = resolve "focused" { name = "zig-sdks"; hypothesis = "SDK version selection"; scenarios = [ "zig-sdks" ]; };
  zigCompilers = resolve "focused" { name = "zig-compilers"; hypothesis = "Compiler version selection"; scenarios = [ "zig-compilers" ]; };
in
assert builtins.all validate plans;
assert builtins.deepSeq registryChecks true;
assert sample.counts.applications == 3;
assert builtins.length (builtins.filter (c: !c.reference) miniSdks.cases) == 24;
assert builtins.length (builtins.filter (c: !c.reference) openSdks.cases) == 74;
assert builtins.length (builtins.filter (c: !c.reference) zigSdks.cases) == 32;
assert builtins.length (builtins.filter (c: !c.reference) zigCompilers.cases) == 32;
assert excludedSample.counts.applications == sample.counts.applications;
assert excludedSample.counts.excluded == 1;
assert (builtins.head excludedSample.excluded).reasons == [ "unsupported-target" ];
assert map (p: p.path) sampleRegistry.linkers.llvm22-unwind.patches == [
  "patches/llvm-18-runtime-includes.patch" "patches/llvm-22-compact-unwind.patch"
];
assert sampleRegistry.linkers.llvm22-unwind.runtime == { CG_COMPACT_LAST_UNWIND = "8"; };
{
  inherit registryChecks;
  scopes = map (entry: { inherit (entry.plan) scope counts; }) plans;
}
