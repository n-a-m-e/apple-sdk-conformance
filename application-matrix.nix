# Complete Cartesian product: this is a test plan, never a table of claimed results.
let
  apps = import ./references.nix;
  registry = import ./sdks.nix;
  sdks = registry.candidates // {
    apple = {
      target = "Official iOS device and simulator SDK";
      application = {
        scope = "application";
        targets = [ "device-arm64" "simulator-x86_64" ];
        adapter = "apple";
      };
    };
  };
  targets = [ "device-arm64" "simulator-x86_64" ];
  classify = app: sdk: target:
    let
      a = apps.${app};
      c = sdks.${sdk}.application;
      adapter = c.adapter or "";
      result = status: reason: { inherit status reason; route = null; };
      runnable = route: reason: { status = "planned"; inherit route reason; };
    in
      if c.scope == "policy-blocked" then
        result "policy-blocked" (c.reason or (sdks.${sdk}.blocker or "Policy-blocked; upstream provenance or permitted SDK route not established."))
      else if !(builtins.elem target c.targets) then
        result "unsupported-target" ("Declared SDK target: " + sdks.${sdk}.target)
      else if c.scope == "native-module" then
        result "component-only" "Upstream supplies native modules or minimal headers, not a complete app build route."
      else if adapter == "apple" && target == "device-arm64" then
        runnable "official-device" (if (a.officialRoute or "") == "mixed" then "Mixed-toolchain Xcode final-link experiment, not official SDK qualification." else "Official unsigned reference.")
      else if adapter == "apple" && a.buildSystem == "native-objc" then
        runnable "apple-simulator" "Official simulator reference, same upstream fixture."
      else if adapter == "isim-simulator" && a.buildSystem == "native-objc" then
        runnable "isim-simulator" "Existing upstream isim cc application route."
      else if adapter == "graphics-gd" && a.buildSystem == "graphics-gd" then
        runnable "graphics-native" "Upstream gd build uses its pinned sample module SDK, not the separate registry header revision."
      else if adapter == "graphics-gd" && a.buildSystem == "native-objc" then
        runnable "graphics-objc" "Compile and link unchanged native Objective-C app using upstream bundled SDK."
      else if adapter == "generated-headers" && a.buildSystem == "native-objc" then
        runnable "generated-objc" "Attempt complete compile/link against generated SDK; live docs are not locked."
      else
        result "adapter-required" "No full-application route implemented for this build system and SDK. Not a measured failure.";
  rows = builtins.concatLists (map (app:
    builtins.concatLists (map (sdk:
      map (target:
        let c = classify app sdk target; in c // {
          inherit app sdk target;
          id = app + "--" + sdk + "--" + target;
          appName = apps.${app}.name;
          sourceRevision = apps.${app}.source.rev;
          sourceNarHash = apps.${app}.source.narHash or null;
          cohort = apps.${app}.cohort or "original";
          fixture = apps.${app}.fixture or null;
          fixtureModuleRevision = apps.${app}.fixtureModuleRevision or null;
          sdkSource = sdks.${sdk}.source or null;
          sdkReleaseSha256 = sdks.${sdk}.releaseSha256 or null;
          declaredSDKTarget = sdks.${sdk}.target;
          officialMixed = sdk == "apple" && target == "device-arm64" && (apps.${app}.officialRoute or "") == "mixed";
          inputLockComplete = false;
        }
      ) targets
    ) (builtins.attrNames sdks))
  ) (builtins.attrNames apps));
  active = builtins.filter (r: r.status == "planned") rows;
  linux = builtins.filter (r: builtins.elem r.route [ "graphics-native" "graphics-objc" "generated-objc" ]) active;
  official = builtins.filter (r: r.route == "official-device") active;
in {
  inherit rows targets apps sdks;
  counts = {
    applications = builtins.length (builtins.attrNames apps);
    sdkCandidates = builtins.length (builtins.attrNames sdks) - 1;
    toolchains = builtins.length (builtins.attrNames sdks);
    combinations = builtins.length rows;
    executableCombinations = builtins.length active;
  };
  officialReferences = map (r: r.app) official;
  runSimulator = builtins.any (r: r.route == "isim-simulator") active;
  linuxPairs = { include = map (r: { inherit (r) id app sdk route target; }) linux; };
  linuxBuilds = { include = builtins.concatLists (map (r:
    map (replica: { inherit (r) id app sdk route target; inherit replica; }) [ 1 2 ]
  ) linux); };
}
