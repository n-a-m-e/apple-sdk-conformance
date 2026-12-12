let
  plan = scope: import ./plan.nix { inherit scope; };
  scopes = [ "smoke" "full" "experimental" ];
  sample = import ./plan.nix { scope = "focused"; experiment = import ../experiment.example.nix; };
  active = import ./experiment.nix;
  registryChecks = import ./check-registry.nix;
  sampleRegistry = import ./registry.nix { experiment = import ../experiment.example.nix; };
  regressionOnly = import ./plan.nix { scope = "focused"; experiment = { schema = 1; name = "regression-only"; hypothesis = "Test the focused lit-only selector"; cases = []; regressions = [ { linker = "llvm22"; tests = [ "arch.s" "uuid.s" ]; shards = 2; } ]; }; };
  ids = p: map (c: c.id) (builtins.filter (c: c.selected) p.cases) ++ map (c: c.id) p.regressionCases;
  subset = a: b: builtins.all (id: builtins.elem id (ids b)) (ids a);
  # Exercise the exact same planner on all profiles; no package or application builds.
in
assert subset (plan "smoke") (plan "full");
assert subset (plan "full") (plan "experimental");
assert builtins.all (s: let p = plan s; in
  builtins.all (m: builtins.length m.include <= 256) [ p.references p.original p.aligned p.regressions ]
  && builtins.length p.builds.include == builtins.length p.original.include + builtins.length p.aligned.include
  && builtins.all (id: builtins.elem id (ids p)) p.mandatory
  && builtins.all (shard: builtins.length shard.caseIds > 0) p.shards
  && builtins.all (c: c.selected == (c.reasons == [])) p.cases
) scopes;
assert sample.counts.selected == 3 && sample.counts.considered == 3 && sample.counts.regressions == 0;
assert sampleRegistry.linkers.llvm22-unwind.compatibility == [ "runtime-includes" "compact-unwind" ];
assert sampleRegistry.linkers.llvm22-unwind.runtime == { CG_COMPACT_LAST_UNWIND = "8"; };
assert builtins.deepSeq registryChecks true;
assert sample.experiment.name == "llvm-unwind";
assert regressionOnly.counts.selected == 0 && regressionOnly.counts.regressions == 1;
assert regressionOnly.references.include == [] && regressionOnly.builds.include == [];
assert builtins.length regressionOnly.regressions.include == 2;
assert (builtins.head regressionOnly.regressionCases).numShards == 2;
assert builtins.elem "lit-llvm22-upstream-matching" (ids (plan "full"));
assert builtins.elem "lit-llvm23-matching" (ids (plan "experimental"));
assert builtins.length (builtins.filter (c: c.selected && c.sdk == "tinygo-macos" && c.alignment == "aligned") (plan "full").cases) == 0;
assert builtins.all (sdk: builtins.elem ("handmade-simulator-" + sdk + "-llvm22-clang-cctools-original") (ids (plan "full"))) [ "scalino" "puredarwin" "zig-darwin-full" "tinygo-macos" ];
assert builtins.all (c: !c.selected || c.app == "minimal" || c.app == "handmade" || (c.reference && c.target == "simulator" && c.linker == "apple-modern")) (plan "experimental").cases;
{ schema = 2; scopes = map (s: { scope = s; inherit (plan s) counts; }) scopes;
  inherit registryChecks;
  focusedExample = sample.counts;
  activeExperiment = if active == null then null else (plan "focused").counts;
}
