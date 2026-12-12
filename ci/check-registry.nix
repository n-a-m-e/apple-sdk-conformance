# Pure structural checks; no downloads or builds.
let
  compatibility = import ./compatibility.nix;
  active = import ./experiment.nix;
  narLock = import ./check-lock.nix;
  registry = import ./registry.nix {};
  permanent = import ./registry.nix { experiment = null; };
  sources = import ./sources.nix;
  lock = sources.lock;
  full = import ./plan.nix { scope = "experimental"; experiment = null; };
  measured = full.cases ++ full.regressionCases;
  unique = xs: builtins.attrNames (builtins.listToAttrs (map (n: { name = n; value = true; }) xs));
  walk = prefix: dir: builtins.concatMap (name:
    let kind = (builtins.readDir dir).${name};
        path = prefix + "/" + name;
    in if kind == "directory" then walk path (dir + ("/" + name))
       else if kind == "regular" && builtins.match ".*[.]patch" name != null then [ path ]
       else throw ("Unexpected patch-tree entry: " + path)
  ) (builtins.attrNames (builtins.readDir dir));
  patchFiles = unique (walk "patches" ../patches);
  declared = unique (compatibility.paths ++ builtins.concatMap
    (family: builtins.concatMap (d: map (p: p.path) d.patches) (builtins.attrValues registry.${family}))
    [ "sdks" "compilers" "linkers" ]);
  workflowNames = builtins.attrNames (builtins.readDir ../.github/workflows);
  workflowFiles = map (name: ../.github/workflows + ("/" + name)) workflowNames;
  actionFiles = map (name: ../.github/actions + ("/" + name + "/action.yml")) (builtins.attrNames (builtins.readDir ../.github/actions));
  actionPins = unique (builtins.concatMap (path: builtins.concatMap (line:
    let m = builtins.match ".*uses: ([^ @]+)@([0-9a-f]{40}).*" line;
    in if m == null then
      if builtins.match ".*uses: .*" line == null || builtins.match ".*uses: [.](/.*)?" line != null then []
      else throw ("Unpinned action: " + line)
    else [ (builtins.elemAt m 0) + "@" + (builtins.elemAt m 1) ]
  ) (builtins.filter builtins.isString (builtins.split "\n" (builtins.readFile path)))) (workflowFiles ++ actionFiles));
  lockedActions = unique (map (n: n + "@" + lock.actions.${n}) (builtins.attrNames lock.actions));
  unusedDefinitions = builtins.concatMap (family:
    let field = if family == "apps" then "app" else if family == "sdks" then "sdk" else if family == "compilers" then "compiler" else "linker";
    in map (n: family + "/" + n) (builtins.filter (n: !(permanent.${family}.${n}.focusedOnly or false)
      && !(builtins.any (c: (c.${field} or null) == n) measured)) (builtins.attrNames permanent.${family}))
  ) [ "apps" "sdks" "compilers" "linkers" ];
  suite = import ./lit-suite.nix;
  compilerSuites = import ./compiler-suites.nix;
  reduction = builtins.fromJSON (builtins.readFile ../tests/reduction.json);
  classicSuite = builtins.fromJSON (builtins.readFile ../tests/ld64-regressions.json);
  capabilitySuite = builtins.fromJSON (builtins.readFile ../tests/sdk-capabilities.json);
  capabilityPlan = import ./sdk-capability-plan.nix;
  moldSuite = builtins.fromJSON (builtins.readFile ../tests/mold-macho.json);
  officialCatalog = import ./official-references.nix;
  officialPlan = import ./official-plan.nix { selection = builtins.toJSON (builtins.attrNames officialCatalog); };
  qualification = builtins.fromJSON (builtins.readFile ../tests/qualification.json);
  expectations = (builtins.fromJSON (builtins.readFile ../tests/expectations.json)).expectations;
  known = full.cases ++ full.regressionCases ++ (if active == null then [] else let p = import ./plan.nix { scope = "focused"; }; in p.cases ++ p.regressionCases);
  expectedKeys = map (e: e.case + ":" + (if e.test == null then "" else e.test)) expectations;
  upstream = permanent.linkers.llvm22-upstream;
  pristine = permanent.linkers.llvm22-pristine;
in
assert builtins.deepSeq registry true;
assert builtins.deepSeq narLock true;
assert lock.schema == 1;
assert builtins.all (s: permanent.sdks.${s.sdk}.host == "linux"
  && builtins.elem s.target permanent.sdks.${s.sdk}.targets
  && permanent.compilers.${s.compiler}.kind == "nix"
  && permanent.linkers.${s.linker}.kind == "lld"
  && s.triple == (import ../minimal-build-profiles.nix).handmade.targets.${s.target}) (builtins.attrValues compilerSuites);
assert builtins.all (p: builtins.match "[0-9a-f]{40}" p.rev != null && builtins.match "[0-9a-f]{40}" p.tree != null) (builtins.attrValues lock.git);
assert builtins.hasAttr suite.commonVersion lock.llvm && suite.tests != [];
assert builtins.length suite.matchingVersions == builtins.length (unique suite.matchingVersions);
assert reduction.schema == 1 && reduction.target == "simulator";
assert builtins.elem reduction.target permanent.sdks.${reduction.sdk}.targets;
assert permanent.linkers.${reduction.control}.kind == "lld" && permanent.linkers.${reduction.candidate}.kind == "lld";
assert permanent.linkers.${reduction.control}.patches == [];
assert builtins.hasAttr reduction.compiler permanent.compilers && builtins.hasAttr reduction.fixture permanent.apps;
assert classicSuite.schema == 1 && classicSuite.source == "ld64" && lock.git ? ld64;
assert classicSuite.tests != [] && builtins.all (n: builtins.match "[A-Za-z0-9_-]+" n != null) classicSuite.tests;
assert capabilitySuite.schema == 1 && capabilitySuite.probes != {};
assert builtins.all (p: p.headers != [] && p.declarations != [] && p.abi != {}) (builtins.attrValues capabilitySuite.probes);
assert builtins.length capabilityPlan.include <= 256;
assert moldSuite.schema == 1 && moldSuite.source == "mold";
assert builtins.all (id: permanent.linkers.${id}.kind == "mold" && permanent.linkers.${id}.identity == "genuine") moldSuite.profiles;
assert builtins.all (mode: let p = import ./runtime-plan.nix { inherit mode; }; in
  builtins.length p.include == 2 * builtins.length moldSuite.profiles
  && builtins.all (row: row.mode == mode && row.runner == moldSuite.runner) p.include
  && moldSuite.modes.${mode}.args != []) (builtins.attrNames moldSuite.modes);
assert builtins.length officialPlan.build.include == 2 * builtins.length (builtins.attrNames officialCatalog);
assert builtins.length officialPlan.compare.include == builtins.length (builtins.attrNames officialCatalog);
assert moldSuite.patterns != [] && builtins.all (p: builtins.match "[a-z0-9-]+" p != null) moldSuite.patterns;
assert builtins.all (v: suite.matching.${v}.commit == lock.git.${"lit" + v}.rev && suite.matching.${v}.release == "llvmorg-" + lock.llvm.${v}.version) (builtins.attrNames suite.matching);
assert qualification.schema == 1 && unique qualification.mandatoryRegressionTests == unique suite.tests;
assert builtins.length expectedKeys == builtins.length (unique expectedKeys);
assert builtins.all (e: builtins.attrNames e == [ "case" "expected" "expires" "issue" "test" ]
  && builtins.isString e.issue && e.issue != "" && builtins.match "[0-9]{4}-[0-9]{2}-[0-9]{2}" e.expires != null
  && builtins.any (c: c.id == e.case && (if c ? suite then (if c.discover then builtins.isString e.test && e.test != "" else builtins.elem e.test c.tests) && builtins.elem e.expected [ "FAIL" "UNSUPPORTED" "UNRESOLVED" "TIMEOUT" "XFAIL" "FLAKYPASS" ] else e.test == null && e.expected == "repeated-failure")) known) expectations;
assert lock.tools.hestia.actionRevision == lock.actions."Mic92/hestia";
assert actionPins == lockedActions;
assert patchFiles == declared;
assert upstream.patches == [] && upstream.runtime == {};
assert pristine.patches == [] && pristine.runtime == {} && pristine.buildOptions.packagingPatches == false;
{ inherit narLock; workflowCount = builtins.length workflowNames; patches = builtins.length patchFiles; lockedGitSources = builtins.length (builtins.attrNames lock.git);
  lockedActions = builtins.length actionPins; inherit unusedDefinitions;
  activeExperiment = if active == null then null else active.name;
}
