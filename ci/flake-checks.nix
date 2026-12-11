# Native flake checks only evaluate declarative contracts; no SDK builds.
{ pkgs }:
let
  cases = import ./case-manifest.nix;
  profiles = import ./qualification-profiles.nix;
  sources = (import ./dashboard-sources.nix).sources;
  runs = import ./qualification-runs.nix;
  unique = xs: builtins.length xs == builtins.length (builtins.attrNames (builtins.listToAttrs (map (x: { name = x; value = true; }) xs)));
  check = name: condition: assert condition; pkgs.runCommand name {} "touch $out";
in {
  case-catalogue = check "case-catalogue" (cases.total == builtins.length cases.cases && unique (map (r: r.id) cases.cases));
  evidence-registry = check "evidence-registry" (unique (map (r: r.id) sources) && unique (map (r: r.id) runs));
  qualification-contracts = check "qualification-contracts" (profiles.contracts.full-clean-classic.requiredRows == 45 && !(profiles.qualification));
  historical-replay-matrix = check "historical-replay-matrix" (builtins.length (import ./historical-linker-replays.nix { scope = "all"; }).matrix.include == 5);
  upstream-macho-matrix = check "upstream-macho-matrix" (let p = import ./upstream-macho-plan.nix; in builtins.length p.matrix.include == 11 && builtins.length p.focused.include == 2);
  reservation-closure-identity = check "reservation-closure-identity" (
    let
      tool = { kind = "patched-lld"; version = "22"; };
      key = t: (import ./patched-llvm.nix { tool = t; }).key;
      binder = tool // { skipOpportunisticBinder = true; };
      aligned = binder // { alignX86Stubs = true; };
      reserved = aligned // { modernHeaderReservation = true; };
      smalluuid = reserved // { smallContentUuid = true; };
      macos = smalluuid // { legacyMacos = true; };
      arm64small = macos // { smallArm64Uuid = true; };
      macosimports = macos // { legacyMacosImports = true; };
      macostables = macosimports // { legacyMacosTables = true; };
      invalidTables = builtins.tryEval (key (macos // { legacyMacosTables = true; }));
      invalidImports = builtins.tryEval (key (smalluuid // { legacyMacosImports = true; }));
      invalidMixed = builtins.tryEval (key (arm64small // { legacyMacosImports = true; }));
      invalidArm64 = builtins.tryEval (key (smalluuid // { smallArm64Uuid = true; }));
      invalidMacos = builtins.tryEval (key (reserved // { legacyMacos = true; }));
      invalidUuid = builtins.tryEval (key (aligned // { smallContentUuid = true; }));
      invalid = builtins.tryEval (key (tool // { modernHeaderReservation = true; }));
    in key tool == "llvm22-layout" && key binder == "llvm22-binder"
      && key aligned == "llvm22-align2" && key reserved == "llvm22-reserve"
      && key smalluuid == "llvm22-smalluuid" && key macos == "llvm22-legacymacos"
      && key arm64small == "llvm22-arm64smalluuid" && !invalidArm64.success
      && key macosimports == "llvm22-macosimports" && !invalidImports.success && !invalidMixed.success
      && key macostables == "llvm22-macostables" && !invalidTables.success
      && !invalidMacos.success && !invalidUuid.success && !invalid.success
  );
  sdk-capability-selection = check "sdk-capability-selection" (let p = import ./sdk-capability-plan.nix { family = "research"; requiredStages = [ "link" ]; }; selected = builtins.filter (r: r.selected) p.lanes; in selected != [] && builtins.all (r: r.family == "research" && builtins.elem "link" r.stages) selected);
  reprotest-variation-matrix = check "reprotest-variation-matrix" (let rows = (import ./reprotest-plan.nix).matrix.include; in builtins.length rows == 3 && unique (map (r: r.variation) rows));
  capability-execution-scope = check "capability-execution-scope" (let p = import ./assembly-plan.nix { family = "research"; scope = "stage-link"; allowSharding = true; }; q = import ./sdk-capability-plan.nix { family = "research"; requiredStages = [ "link" ]; }; key = r: r.sdk + "--" + r.target; ids = xs: builtins.attrNames (builtins.listToAttrs (map (r: { name = key r; value = true; }) xs)); in ids p.matrix.include == ids (builtins.filter (r: r.selected) q.lanes));
  experiment-presets = check "experiment-presets" (let presets = import ./experiment-presets.nix; in builtins.all (name: let p = presets.${name}; plan = import ./execution-profiles.nix { profile = "focused"; preset = name; }; direct = import ./execution-profiles.nix { inherit (p) profile family scope; }; in plan.selected == direct.selected && p.replicas == 2 && !p.qualification) (builtins.attrNames presets));
  bounded-fresh-recovery = check "bounded-fresh-recovery" (let
    p = import ./execution-profiles.nix { changedPaths = [ "ci/fresh-recovery-pilot.nix" ]; };
    ordinary = import ./execution-profiles.nix { changedPaths = [ "ci/sdk-adapters.nix" ]; };
    research = import ./assembly-plan.nix { family = "research"; scope = "remaining-compile"; };
    minimal = import ./assembly-plan.nix { family = "minimal"; scope = "isim-device"; };
    retry = import ./assembly-plan.nix { family = "research"; scope = "component-header-retry"; };
    finalPair = import ./assembly-plan.nix { family = "research"; scope = "component-header-final-pair"; };
    dispatch = import ./assembly-plan.nix { family = "research"; scope = "dispatch-header-retry"; };
    allowed = [ [ { family = "research"; scope = "remaining-compile"; jobs = 14; } { family = "minimal"; scope = "isim-device"; jobs = 2; } ] [ { family = "research"; scope = "component-header-retry"; jobs = 6; } ] [ { family = "research"; scope = "component-header-final-pair"; jobs = 4; } ] [ { family = "research"; scope = "dispatch-header-retry"; jobs = 2; } ] [ { family = "linker"; scope = "modern-reservation"; jobs = 4; } ] ];
  in builtins.elem p.automatic allowed
    && research.count == 14 && minimal.count == 2 && retry.count == 6 && finalPair.count == 4 && dispatch.count == 2
    && builtins.all (r: r.scope != "isim-device" && r.scope != "remaining-compile") ordinary.automatic
    && !p.qualification);
  macho-differential-matrix = check "macho-differential-matrix" (let p = import ./macho-differential-plan.nix; in builtins.length p.matrix.include == 6 && !p.qualification && builtins.all (g: builtins.sort builtins.lessThan (map (r: r.replica) g) == [1 2]) (builtins.attrValues (builtins.groupBy (r: r.id) p.matrix.include)));
  comparison-contracts = check "comparison-contracts" (let p = import ./comparison-contracts.nix; in p.contracts.native-linker-reference.required == [ "profile.json" "source-hash.txt" "xcode.txt" "sdk.txt" "compiler.txt" "linker.txt" "main.o" "default/payload.tar" ] && p.contracts.clean-reference.optional == [ "native-provenance.sha256" "linker.sha256" "switches.txt" ] && builtins.length (builtins.attrNames p.contracts) == 23);
  durable-report-sources = check "durable-report-sources" (let rows = builtins.fromJSON (builtins.readFile ./durable-report-sources.json); in builtins.length rows == 3 && unique (map (r: r.id) rows) && builtins.all (r: r.file == "report.tsv" && builtins.match "[0-9a-f]{40}" r.commit != null && builtins.match "[0-9]+" r.run != null) rows);
  stage-matrix-parity = check "stage-matrix-parity" (let
    p = import ./stage-plan.nix { family = "linker"; scope = "focused"; focus = ["llvm23-sim-headerpad-20--x86_64-apple-ios17.0-simulator" "llvm23-sim-headerpad-30--x86_64-apple-ios17.0-simulator"]; };
    rows = p.linking.include;
    grouped = builtins.concatLists (map (g: g.cases) p.groupedLinking.include);
    clean = import ./stage-plan.nix { family = "clean-link"; scope = "both"; };
    key = r: r.tool.id + "--" + r.target + "--" + toString r.replica;
  in builtins.length rows == 4 && builtins.length p.groupedLinking.include == 2 && builtins.sort builtins.lessThan (map key grouped) == builtins.sort builtins.lessThan (map key rows) && builtins.all (g: builtins.all (r: r.target == g.target && r.replica == g.replica) g.cases) p.groupedLinking.include && builtins.length clean.sdkPreparation.include == 3 && builtins.length clean.linking.include == 8);
  expanded-grouped-linker = check "expanded-grouped-linker" (let
    p = import ./stage-plan.nix { family = "linker"; scope = "focused"; focus = ["llvm23-sim-headerpad-20--x86_64-apple-ios17.0-simulator" "llvm23-sim-headerpad-30--x86_64-apple-ios17.0-simulator" "llvm23-sim-headerpad-40--x86_64-apple-ios17.0-simulator" "llvm23-sim-headerpad-50--x86_64-apple-ios17.0-simulator" "llvm23-sim-headerpad-60--x86_64-apple-ios17.0-simulator"]; };
    rows = p.linking.include;
    grouped = builtins.concatLists (map (g: g.cases) p.groupedLinking.include);
    key = r: r.tool.id + "--" + r.target + "--" + toString r.replica;
  in builtins.length rows == 10 && builtins.length p.groupedLinking.include == 2 && builtins.all (g: builtins.length g.cases == 5) p.groupedLinking.include && builtins.sort builtins.lessThan (map key grouped) == builtins.sort builtins.lessThan (map key rows));
  dependency-consumer-roots = check "dependency-consumer-roots" (let inventory = import ./derivation-inventory.nix; rows = import ./dependency-consumers.nix; in builtins.all (r: let parts = pkgs.lib.splitString "." r.root; in builtins.hasAttr (builtins.elemAt parts 1) inventory.${builtins.head parts}) rows);
  relink-route-parity = check "relink-route-parity" (let p = import ./relink-routes.nix {}; q = import ./relink-routes.nix { scope = "all"; }; in builtins.length p.matrix.include == 8 && builtins.length q.matrix.include == 14 && builtins.length p.compare.include == 2 && builtins.length (builtins.head q.compare.include).baselines == 3 && builtins.length (builtins.head p.compare.include).baselines == 1 && !p.qualification && builtins.all (g: builtins.sort builtins.lessThan (map (r: r.replica) g) == [1 2]) (builtins.attrValues (builtins.groupBy (r: r.route + "--" + r.sdk + "--" + r.target) q.matrix.include)));
  shared-probe-matrix = check "shared-probe-matrix" (let
    r = import ../sdks.nix;
    p = import ./probe-plan.nix {};
    strip = row: builtins.removeAttrs row [ "family" "artifact" ];
    sdk = map (row: builtins.removeAttrs (strip row) ["scope"]) (builtins.filter (row: row.family == "sdk") p.matrix.include);
    additional = map strip (builtins.filter (row: row.family == "additional") p.matrix.include);
  in sdk == r.probeMatrix.include && additional == r.additionalMatrix.include && builtins.length p.compare.include == 2 && !p.qualification);
  retired-probe-scopes = check "retired-probe-scopes" (let
    registry = import ../sdks.nix;
    p = family: additionalScope: import ./probe-plan.nix { inherit family additionalScope; };
    strip = r: builtins.removeAttrs r [ "family" "artifact" ];
    sdk = map (r: builtins.removeAttrs (strip r) ["scope"]) (p "sdk" "all").matrix.include;
    additional = map strip (p "additional" "all").matrix.include;
    unresolved = map strip (p "additional" "unresolved").matrix.include;
  in sdk == registry.probeMatrix.include && additional == registry.additionalMatrix.include
    && unresolved == builtins.filter (r: r.sdk == "osxcross-open") registry.additionalMatrix.include
    && builtins.length unresolved == 2);
  resource-probe-matrix = check "resource-probe-matrix" (let
    old = (import ../tool-probes.nix).resourceMatrix.include;
    current = (import ./probe-plan.nix {}).resourceMatrix.include;
  in map (r: builtins.removeAttrs r ["family" "artifact"]) current == old && builtins.length current == 8);
  prepared-sdk-identity = check "prepared-sdk-identity" (let
    release = sdk: let p = import ./prepared-sdk.nix { inherit sdk; }; old = import ./release-sdk.nix { inherit sdk; }; in p.original.drvPath == old.original.drvPath && p.archive.drvPath == old.archive.drvPath && p.metadata.sha256 == old.definition.sha256;
    mini = arch: let p = import ./prepared-sdk.nix { sdk = "minidarwin"; inherit arch; }; old = import ./minidarwin-sdk.nix { inherit arch; }; in p.original.drvPath == old.original.drvPath && p.retargeted.drvPath == old.retargeted.drvPath && p.archive.drvPath == old.archive.drvPath;
  in builtins.all release ["ravynos" "isim" "touchhle"] && builtins.all mini ["arm64" "x86_64"]);
  capability-gate = check "capability-gate" (!( (import ./capability-plan.nix {}).eligible ));
} // import ./offline-checks.nix { inherit pkgs; }
