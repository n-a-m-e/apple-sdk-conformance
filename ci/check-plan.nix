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
    }; in { experiment = e; plan = resolve "focused" e; }) [ "zig" "zig-fixtures" "optimisation" "macho-discovery" "llvm-applications" ]
    ++ lib.optional (active != null) { experiment = active; plan = resolve "focused" active; };
  validate = entry:
    let
      p = entry.plan;
      registry = import ./registry.nix { inherit (entry) experiment; };
      packages = import ./packages.nix { system = "x86_64-linux"; inherit pkgs inputs registry; };
      ids = map (c: c.id) (p.cases ++ p.regressionCases);
      assigned = builtins.concatMap (s: s.caseIds) p.shards;
      matrices = [ p.references p.candidates p.regressions ];
      replicas = builtins.concatMap (m: m.include) matrices;
    in
    builtins.all (name: builtins.hasAttr name packages) p.dependencies
    && builtins.length ids == builtins.length (lib.unique ids)
    && lib.sort builtins.lessThan assigned == lib.sort builtins.lessThan ids
    && builtins.all (s:
      lib.sort builtins.lessThan (map (r: r.replica) (builtins.filter (r: r.shard == s.id) replicas)) == [ 1 2 ]) p.shards
    && builtins.all (m: builtins.length m.include <= 256) matrices
    && builtins.all (c: builtins.any (r: r.reference && r.id == c.ref) p.cases) p.cases
    && builtins.all (c: !(c ? ref) || builtins.any (r: (r.reference or false) && r.id == c.ref) p.regressionCases) p.regressionCases;
  registryChecks = import ./check-registry.nix;
  sample = resolve "focused" example;
  excludedSample = resolve "focused" (example // { cases = example.cases ++ [
    { app = "handmade"; sdk = "isim"; target = "device"; compiler = "llvm22-clang"; linker = "llvm22-upstream"; }
  ]; });
  sampleRegistry = import ./registry.nix { experiment = example; };
in
assert builtins.all validate plans;
assert builtins.deepSeq registryChecks true;
assert sample.counts.applications == 3;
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
