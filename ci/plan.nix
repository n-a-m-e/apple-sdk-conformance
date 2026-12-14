{ lib, scope ? "smoke", experiment ? import ./experiment.nix }:
let
  inherit (import ./registry.nix { inherit experiment; }) sdks linkers compilers apps;
  sources = import ./sources.nix;
  focused = scope == "focused";
  profile = (import ../minimal-build-profiles.nix).handmade;
  inherit (profile) targets;
  levels = { smoke = 0; full = 1; experimental = 2; };
  runners = { linux = "ubuntu-24.04"; macos = "macos-26"; };
  toolchain = { sdk, target, compiler, linker, host }: {
    inherit sdk target compiler linker host;
    triple = targets.${target};
    sdkDefinition = sdks.${sdk};
    compilerDefinition = compilers.${compiler};
    linkerDefinition = linkers.${linker};
  };
  # All application fixtures share one named identity and toolchain dimensions.
  selection = c: { inherit (c) app target sdk compiler linker host; };
  caseId = c: builtins.concatStringsSep "-" [ c.app c.target c.sdk c.compiler c.linker c.host ];
  referenceFor = c: selection c // {
    host = "macos"; sdk = "apple"; compiler = "apple-clang";
    # Installed linkers are their own native controls. Only packaged/source
    # candidates select a comparison baseline.
    linker = if installedTool linkers.${c.linker} then c.linker
      else linkers.${c.linker}.baseline or "apple-modern";
  };
  hasLLVMTools = cc: cc ? llvmToolsVersion;
  installedTool = d: !(d ? package || d ? sourceKey);
  makeCase = request:
  let
    inherit (request) app target sdk compiler linker host;
    a = apps.${app};
    isSuite = a.kind == "compiler-suite";
    s = sdks.${sdk}; l = linkers.${linker}; cc = compilers.${compiler};
    arch = builtins.head (lib.splitString "-" targets.${target});
    reasons = lib.optional (!(builtins.elem target (a.targets or (builtins.attrNames targets)))) "unsupported-fixture-target"
      ++ lib.optional (cc ? architectures && builtins.hasAttr target targets
        && !(builtins.elem arch cc.architectures)) "unsupported-compiler-architecture"
      ++ lib.optional (a ? compilerExecutables && !(builtins.elem cc.executable a.compilerExecutables)) "unsupported-fixture-compiler"
      ++ lib.optional (a ? linkerExecutables && !(builtins.elem l.executable a.linkerExecutables)) "unsupported-fixture-linker"
      ++ lib.optional (isSuite && !installedTool cc && !(hasLLVMTools cc)) "missing-compiler-llvm-tools"
      ++ lib.optional ((isSuite || a.kind == "xcode-project")
        && !(builtins.elem (l.clangLinkInterface or null) [ "darwin" "driver" ]))
        "unsupported-compiler-driver-linker-interface"
      # The original project builders are iSim's Linux distribution and
      # installed Xcode. Do not silently substitute the latter's toolchain.
      ++ lib.optional (a.kind == "xcode-project" && host == "macos"
        && (s ? assembly || !installedTool cc || !installedTool l)) "unsupported-native-project-toolchain"
      ++ lib.optional (!(builtins.elem target s.targets)) "unsupported-target"
      ++ lib.optional (!(builtins.elem host s.hosts)) "unsupported-sdk-host"
      ++ lib.optional (!(builtins.elem host l.hosts)) "unsupported-linker-host"
      ++ lib.optional (!(builtins.elem host cc.hosts)) "unsupported-compiler-host";
    id = caseId request;
    ref = caseId (referenceFor request);
  in assert builtins.attrNames request == [ "app" "compiler" "host" "linker" "sdk" "target" ];
     if reasons != [] then request // { inherit id reasons; } else
     request // (toolchain { inherit sdk target compiler linker host; }) // {
       inherit id ref;
       source = lib.optionalAttrs (a ? sourceKey) { inherit (a) sourceKey; uri = sources.uri a.sourceKey; }
         // lib.optionalAttrs (isSuite && !installedTool cc) { inspectVersion = cc.llvmToolsVersion; };
     } // (if isSuite then {
       suite = "compiler-suite";
       inherit (a) directories flags;
     } else {
       appDefinition = builtins.removeAttrs a [
         "sourceKey" "metadataFlags" "targets" "compilerExecutables" "linkerExecutables"
       ] // lib.optionalAttrs (a ? file) {
         file = builtins.replaceStrings [ "{arch}" ] [ (builtins.head (lib.splitString "-" targets.${target})) ] a.file;
       };
       products = lib.optional (a.kind == "direct") "main.o" ++ [ "executable" ]
         ++ lib.optional (a.kind == "xcode-project" || a ? plist) "payload.tar";
     } // lib.optionalAttrs (a.kind == "direct") {
       profile = { inherit (profile) sdkVersion;
         metadataFlags = lib.optionals
           (builtins.elem "{metadataFlags}" (builtins.concatLists cc.compileSteps))
           (a.metadataFlags or []); };
     });
  byId = rows: builtins.listToAttrs (map (c: { name = c.id; value = c; }) rows);
  scenarios = import ./scenarios.nix;
  expand = s:
    let dimensions = {
      app = s.apps; target = s.targets; sdk = s.sdks; linker = s.linkers; compiler = s.compilers; host = s.hosts;
    }; in
    assert builtins.attrNames s == [ "apps" "compilers" "hosts" "linkers" "sdks" "targets" ];
    assert builtins.all (xs: builtins.isList xs && xs != [] && unique xs
      && builtins.all builtins.isString xs) (builtins.attrValues dimensions);
    lib.mapCartesianProduct (c: c) dimensions;
  selected = if focused then experiment.scenarios or []
    else builtins.filter (level: levels.${level} <= levels.${scope}) (lib.sort (a: b: levels.${a} < levels.${b}) (builtins.attrNames levels));
  select = key: builtins.concatMap (level: scenarios.${level}.${key} or []) selected
    ++ lib.optionals focused (experiment.${key} or []);
  uniqueRequests = rows: map builtins.head (builtins.attrValues (builtins.groupBy builtins.toJSON rows));
  # Share native Cartesian expansion between fresh-build requests and
  # comparisons. Preserve individual group boundaries for shared objects.
  applicationGroups = builtins.listToAttrs (map (key: {
    name = key; value = map expand (select key);
  }) [ "applications" "isolation" "sharedObjects" ]);
  applicationRequests = lib.concatLists (lib.concatLists (builtins.attrValues applicationGroups));
  requestedRows = map makeCase (uniqueRequests (applicationRequests
    ++ lib.optionals focused (experiment.cases or [])));
  # Keep structural exclusions, but never exclude a suspected build failure.
  # A candidate is executable only when its matching reference is also valid.
  # Running on macOS is not sufficient to be an official Apple reference.
  # Open-toolchain controls are candidates, never reference endpoints.
  makeReference = request:
    let c = makeCase request; in
    if c ? reasons then c
    else if !(installedTool c.linkerDefinition) || c.id != c.ref then
      request // { inherit (c) id; reasons = [ "non-native-linker" ]; }
    else c;
  references = map makeReference (uniqueRequests (map referenceFor
    (builtins.filter (c: !(c ? reasons)) requestedRows)));
  referencesById = byId references;
  paired = map (c: if c ? reasons then c else
    let ref = referencesById.${c.ref}; in
    if ref ? reasons then selection c // {
      inherit (c) id;
      reasons = map (r: "reference-" + r) ref.reasons;
    } else c) requestedRows;
  partitioned = builtins.partition (c: c ? reasons) paired;
  excluded = partitioned.right;
  eligible = partitioned.wrong;
  applicationRows = eligible ++ builtins.filter (c: !(c ? reasons)) references;
  applicationsById = byId applicationRows;
  applicationCases = builtins.attrValues applicationsById;
  # Controls use eligible requests and their actual resolved references.
  # An excluded request cannot pull unrelated references into a group.
  eligibleById = byId eligible;
  controlCases = groups:
    let requests = map caseId (lib.concatLists groups);
        rows = map (id: eligibleById.${id}) (builtins.filter (id: builtins.hasAttr id eligibleById) requests);
        keys = lib.uniqueStrings (builtins.concatMap (c: [ c.id c.ref ]) rows);
    in map (id: applicationsById.${id}) keys;
  controlDimensions = c: builtins.removeAttrs (selection c) [ "app" "target" ];
  isolationCases = controlCases applicationGroups.isolation;
  # Group by all dimensions that must stay fixed for each allowed contrast.
  # The independent exhaustive test oracle checks the same pair inventory.
  isolationPairs = builtins.sort (a: b: a.left < b.left
    || (a.left == b.left && a.right < b.right)) (builtins.concatMap (changed:
    let
      key = c: builtins.toJSON [ c.app c.target (c.profile or null)
        (builtins.removeAttrs (controlDimensions c) changed) ];
      groups = builtins.groupBy key isolationCases;
    in builtins.concatMap (rows: builtins.concatMap (left: lib.concatMap (right:
      lib.optional (left.id < right.id
        && builtins.all (dimension: left.${dimension} != right.${dimension}) changed)
        { inherit changed; left = left.id; right = right.id; }
    ) rows) rows) (builtins.attrValues groups)
  ) [ [ "compiler" ] [ "host" ] [ "linker" ] [ "sdk" ] [ "host" "sdk" ] ]);
  # Pair the direct builds explicitly selected together, including their
  # independent references. The group owns the scope, not a host or linker ID.
  relinkKey = c: builtins.toJSON [ c.app c.target c.source ];
  relinkPairs = uniqueRequests (builtins.concatMap (group:
    let rows = builtins.filter (c: (c.appDefinition.kind or null) == "direct")
          (controlCases [ group ]);
        compatible = builtins.groupBy relinkKey rows;
    in builtins.concatMap (left: lib.concatMap (right:
      lib.optional (left.id < right.id)
        { left = left.id; right = right.id; }
    ) compatible.${relinkKey left}) rows
  ) applicationGroups.sharedObjects);
  relinks = builtins.concatMap (pair: map (destination: let
    origin = if destination == pair.left then pair.right else pair.left;
  in { id = destination + "--from--" + origin; inherit destination origin; })
    [ pair.left pair.right ]) relinkPairs;
  suite = import ./lit-suite.nix;
  # lit owns test formats and discovery; only constrain paths to the source tree.
  safeTestPath = path: builtins.match "([A-Za-z0-9_+-][A-Za-z0-9_.+-]*/)*[A-Za-z0-9_+-][A-Za-z0-9_.+-]*" path != null;
  validTests = tests: tests != [] && unique tests && builtins.all safeTestPath tests;
  regressionRequests = uniqueRequests (select "regressions");
  classic = builtins.fromJSON (builtins.readFile ../tests/ld64-regressions.json);
  regressionGroups = builtins.partition (r: r ? llvm) regressionRequests;
  classicCases = map (r:
    let inherit (r) compiler linker; cc = compilers.${compiler}; in
    assert builtins.attrNames r == [ "compiler" "linker" ];
    # The upstream Makefiles accept a direct Darwin linker via LD.
    # Actual support for relocatable linking is measured by the tests.
    assert (linkers.${linker}.clangLinkInterface or null) == "darwin"
      && builtins.elem "linux" linkers.${linker}.hosts;
    assert cc.executable == "clang" && hasLLVMTools cc && builtins.elem "linux" cc.hosts;
    { id = "ld64-" + linker + "-" + compiler; inherit linker compiler;
      host = "linux"; suite = "classic-ld64";
      tests = classic.tests; target = classic.target;
      source = { sourceKey = classic.source; uri = sources.uri classic.source; inherit (classic) release;
        inspectVersion = cc.llvmToolsVersion; };
      linkerDefinition = linkers.${r.linker};
      compilerDefinition = compilers.${compiler}; }
  ) regressionGroups.wrong;
  # Every lit request names its upstream source release, project, directory and
  # selection. A null test list delegates discovery to lit itself.
  litRequests = map (r:
    let
      inherit (r) llvm project directory tests;
      clang = project == "clang";
      lld = project == "lld";
    in
    assert builtins.attrNames r == (lib.optional clang "compiler" ++ [ "directory" ]
      ++ lib.optional lld "linker" ++ [ "llvm" "project" "tests" ]);
    assert builtins.elem llvm suite.versions && builtins.elem project [ "llvm" "clang" "lld" ];
    # Upstream lit resolves the installed ld64.lld driver alias. The test
    # source is pinned independently; the candidate need not share its version scheme.
    assert !lld || (let ld = linkers.${r.linker}; in
      ld.executable == "ld64.lld" && builtins.elem "linux" ld.hosts);
    assert !clang || (let cc = compilers.${r.compiler}; in
      cc.executable == "clang" && cc ? release && builtins.elem "linux" cc.hosts);
    assert safeTestPath directory;
    assert tests == null || validTests tests;
    {
      id = "lit-" + project + "-" + llvm + "-" + builtins.replaceStrings [ "/" ] [ "-" ] directory
        + lib.optionalString lld ("-" + r.linker)
        + lib.optionalString clang ("-" + r.compiler);
      suite = "lit"; host = "linux";
      inherit project directory tests;
      source = suite.matching.${llvm};
    } // lib.optionalAttrs lld {
      inherit (r) linker;
      linkerDefinition = linkers.${r.linker};
    } // lib.optionalAttrs clang {
      inherit (r) compiler;
      compilerDefinition = compilers.${r.compiler};
    }
  ) regressionGroups.right;
  # One measurement per upstream directory and toolchain. Native discovery
  # covers explicit selections; otherwise take the union of requested files.
  litCases = lib.mapAttrsToList (_: rows: let
    first = builtins.head rows;
    identity = c: builtins.removeAttrs c [ "tests" ];
  in assert builtins.all (c: identity c == identity first) rows;
    first // {
      tests = if builtins.any (c: c.tests == null) rows then null
        else lib.uniqueStrings (builtins.concatMap (c: c.tests) rows);
    }) (builtins.groupBy (c: c.id) litRequests);
  cases = applicationCases ++ litCases ++ classicCases;
  casesById = byId cases;
  ids = cs: map (c: c.id) cs;
  unique = xs: builtins.length xs == builtins.length (lib.uniqueStrings xs);
  # Up to 128 shards per runner label, two jobs per shard. Matrices carry
  # only shard coordinates; workers read full definitions from the archived plan.
  shards = lib.concatLists (lib.mapAttrsToList (host: rows:
    let runner = runners.${host};
        # Keep cheap direct fixtures with the same dependency roots adjacent.
        # Heavy projects and native suites retain their existing relative order.
        groups = builtins.partition (c: (c.appDefinition.kind or null) == "direct") rows;
        direct = lib.concatLists (builtins.attrValues (builtins.groupBy
          (c: builtins.toJSON [ c.sdk c.target c.compiler c.linker ]) groups.right));
        ordered = direct ++ groups.wrong;
        n = builtins.length ordered;
        size = builtins.div (n + 127) 128;
    in builtins.genList (i: {
      id = runner + "-" + toString i;
      inherit runner;
      caseIds = ids (lib.sublist (i * size) size ordered);
    }) (builtins.div (n + size - 1) size)
  ) (builtins.groupBy (c: c.host) cases));
  linuxCases = builtins.filter (c: c.host == "linux") cases;
  linuxApps = builtins.catAttrs "appDefinition" linuxCases;
  dependencies = lib.uniqueStrings ([ "verify-tools" ] ++ lib.optional (linuxCases != []) "worker-tools"
    ++ builtins.catAttrs "compiler" linuxCases
    ++ builtins.catAttrs "linker" linuxCases
    ++ builtins.catAttrs "builderPackage" linuxApps
    ++ builtins.catAttrs "swiftPackage" linuxApps
    ++ builtins.concatMap (c:
      let
        inherit (c) source;
        version = source.inspectVersion or null;
      in lib.optional (source ? sourceKey) ("source-" + source.sourceKey)
        ++ lib.optional (c ? sdk) ("sdk-" + c.sdk + "-" + c.target)
        ++ lib.optional (version != null) ("lit-llvm-" + version)
        ++ lib.optional (c ? project) ("llvm-site-shell-" + version)
    ) linuxCases);
  matrix = runner: selectedShards: { include = builtins.concatMap (s: map (replica: { shard = s.id; inherit replica; inherit (s) runner; }) [ 1 2 ])
    (builtins.filter (s: s.runner == runner) selectedShards); };
  linux = matrix runners.linux shards;
  macos = matrix runners.macos shards;
  relinkDestinations = builtins.listToAttrs (map (r: {
    name = r.destination; value = true;
  }) relinks);
  relinkShards = builtins.filter (s: builtins.any
    (id: builtins.hasAttr id relinkDestinations) s.caseIds) shards;
  relinkLinux = matrix runners.linux relinkShards;
  relinkMacos = matrix runners.macos relinkShards;
in
assert builtins.hasAttr scope levels || (focused && experiment != null);
assert builtins.all (level: builtins.hasAttr level scenarios
  && builtins.all (key: builtins.elem key [ "applications" "regressions" "isolation" "sharedObjects" ])
    (builtins.attrNames scenarios.${level})) selected;
assert !focused || builtins.all (key: builtins.elem key
  [ "name" "hypothesis" "scenarios" "applications" "cases" "regressions" "components" "isolation" "sharedObjects" ])
  (builtins.attrNames experiment);
assert unique (ids requestedRows);
assert builtins.length references == builtins.length (builtins.attrNames referencesById);
# Shared candidate/reference IDs must denote identical resolved definitions.
assert builtins.all (c: applicationsById.${c.id} == c) applicationRows;
assert !focused || (requestedRows != [] || cases != []);
assert builtins.length cases == builtins.length (builtins.attrNames casesById);
assert builtins.all (c: !(c ? ref) || (let ref = casesById.${c.ref}; in
  builtins.hasAttr c.ref casesById && ref.host == "macos"
  && !(ref.sdkDefinition ? assembly) && installedTool ref.compilerDefinition
  && installedTool ref.linkerDefinition && ref.id == ref.ref)) cases;
assert builtins.all (m: builtins.length m.include <= 256) [ linux macos ];
assert builtins.sort builtins.lessThan (builtins.concatMap (s: s.caseIds) shards) == builtins.sort builtins.lessThan (ids cases);
{ inherit scope selected cases excluded shards dependencies isolationPairs relinkPairs relinks relinkLinux relinkMacos;
  experiment = if focused then { inherit (experiment) name hypothesis; } else null;
  inherit linux macos;
}
