# SDK preparation: use upstream source assembly or a pinned release, then
# apply the explicitly selected local changes through native derivations.
{ sdk, target, def, inputs, distributionPackages, pkgs }:
let
  sources = import ./sources.nix;
  a = def.assembly;
  # Actual derivation inputs distinguish target-specific assemblies. Do not
  # manufacture different store paths for identical SDK inputs.
  name = sdk + "-original";
  assemble = assembly: source: import ./sdk-assembly.nix {
    inherit pkgs assembly source;
    name = if needsPatch then patchedName else name;
    patchArgs = pkgs.lib.optionalAttrs needsPatch patchArgs;
  };
  tree = root: source: if root == "" then finish source
    else assemble { kind = "tree"; inherit root; } source;
  asset = def.asset or def.assets.${target};
  fetchAsset = sources.releaseAsset pkgs def;
  archive = fetchAsset asset;
  arch = builtins.head (pkgs.lib.splitString "-" triple);
  clang = pkgs.llvmPackages_22.clang-unwrapped;
  lld = pkgs.llvmPackages_22.lld;
  upstream = inputs.${a.sourceKey};
  inherit (def) retargetMethod;
  triple = (import ../minimal-build-profiles.nix).handmade.targets.${target};
  finish = original: if !needsPatch then original else pkgs.applyPatches (patchArgs // {
    src = original;
  });
  prepared =
    if a.kind == "verified-minidarwin" then
      pkgs.applyPatches (patchArgs // {
        src = archive;
        sourceRoot = "sdk";
        nativeBuildInputs = [ pkgs.python3 ];
        # Never fall back to unverified native archive extraction.
        unpackCmd = ''
          python3 ${upstream.outPath}/scripts/mdrootfs.py verify \
            --spec ${fetchAsset asset.spec} --manifest ${fetchAsset asset.manifest} \
            --artifact "$curSrc" --extract-to sdk || exit 1
          test -f sdk/usr/include/unistd.h || exit 1
        '';
      })
    else if a.kind == "archive" then assemble a archive
    else if a.kind == "package-tree" then tree a.root distributionPackages.${a.package}
    else if a.kind == "scalino" then tree a.triples.${target}
      (upstream.lib.x86_64-linux.mkScalinoSysroot { triple = a.triples.${target}; })
    else if a.kind == "upstream-package" then
      let package = pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." a.package) upstream.legacyPackages.x86_64-linux;
      in tree a.root package
    else if a.kind == "source-tree" then tree a.root upstream.outPath
    else if a.kind == "source-layout" then
      assert !needsPatch;
      pkgs.linkFarm name (builtins.mapAttrs (_: path: "${upstream.outPath}/${path}") a.layout)
    else if a.kind == "zig-darwin" then
      let package = inputs.${a.nixpkgs}.legacyPackages.${pkgs.system}.${a.package}; libc = "${package}/lib/zig/libc";
      in assert package.version == a.release;
      pkgs.applyPatches (patchArgs // {
        src = package;
        sourceRoot = "sdk";
        unpackCmd = ''
          test -f ${libc}/include/${a.headers}/unistd.h &&
          mkdir -p sdk/usr/include sdk/usr/lib &&
          cp -a ${libc}/include/${a.headers}/. sdk/usr/include/ &&
          cp -L ${libc}/darwin/libSystem.tbd sdk/usr/lib/libSystem.tbd || exit 1
        '';
      })
    else if a.kind == "padmint" then
      let
        # The upstream manifest is the single source of archive URLs, hashes and roots.
        tools = (builtins.fromJSON (builtins.readFile (upstream.outPath + "/padmint/tools.lock.json"))).tools;
        sdkTools = [ "libcxx" "apple-libc" "apple-xnu" "apple-libpthread"
          "apple-libmalloc" "apple-libplatform" "apple-availability" ];
        sdkInputs = builtins.listToAttrs (map (key:
          let
            tool = tools.${key};
            asset = tool.hosts.linux-x86_64;
            variable = builtins.head (builtins.attrNames tool.env);
          in assert builtins.length (builtins.attrNames tool.env) == 1;
          {
            name = variable;
            value = import ./sdk-assembly.nix {
              inherit pkgs;
              name = "padmint-" + key;
              assembly = { kind = "archive"; root = tool.env.${variable}; };
              source = pkgs.fetchurl { inherit (asset) url sha256; };
            };
          }) sdkTools);
      in assert !needsPatch;
      pkgs.runCommand name (sdkInputs // {
        nativeBuildInputs = [ pkgs.python3 ];
        PYTHONPATH = upstream.outPath;
      }) ''
        python3 -c 'from pathlib import Path; from padmint.ios_module import assemble, source_roots; assemble(Path("sdk"), source_roots())'
        mv sdk "$out"
      ''
    else if a.kind == "bitten" then pkgs.stdenv.mkDerivation (generatedArgs // {
      nativeBuildInputs = patchArgs.nativeBuildInputs ++ [ pkgs.llvmPackages_22.clang pkgs.gnumake ];
      makeFlags = [ "CC=gcc" "CLANG=clang" ];
      # Both targets are defined in the original Makefile.
      buildFlags = [ "build/MacOSX.sdk/.stamp" "build/sdk/libSystem.tbd" ];
      enableParallelBuilding = true;
      installPhase = ''
        runHook preInstall
        test -f build/MacOSX.sdk/.stamp
        test -s build/sdk/libSystem.tbd
        mkdir -p "$out/usr/lib"
        cp -a build/MacOSX.sdk/usr/include "$out/usr/"
        cp build/sdk/libSystem.tbd "$out/usr/lib/"
        runHook postInstall
      '';
    })
    else if a.kind == "tinygo" then pkgs.stdenvNoCC.mkDerivation (generatedArgs // {
      nativeBuildInputs = patchArgs.nativeBuildInputs ++ [ clang lld pkgs.gnumake ];
      # Keep the upstream recipe, version file and symlink creation; change only target/linker flags.
      preBuild = pkgs.lib.optionalString (retargetMethod == "build") ''
        substituteInPlace Makefile \
          --replace-fail "--target=${a.triples.${target}}" "--target=${triple}" \
          --replace-fail "-fuse-ld=lld" "--ld-path=${lld}/bin/ld64.lld -Wl,-no_adhoc_codesign"
      '';
      makeFlags = [ "CLANG=${clang}/bin/clang" ];
      buildFlags = [ "sysroot-macos-${arch}" ];
      installPhase = ''
        runHook preInstall
        cp -a "sysroot-macos-${arch}" "$out"
        runHook postInstall
      '';
    })
    else throw ("unknown SDK source adapter " + a.kind);
  patches = import ./patches.nix { inherit pkgs; definition = def; };
  retargetStubs = retargetMethod == "stubs";
  needsPatch = patches != [] || retargetStubs;
  patchedName = sdk + "-" + (if retargetMethod == "none" then "patched" else "retargeted");
  patchArgs = {
    name = if needsPatch || retargetMethod == "build" then patchedName else name;
    dontMakeSourcesWritable = !needsPatch;
    inherit patches;
    allowSubstitutes = true;
    preferLocalBuild = false;
    nativeBuildInputs = pkgs.lib.optional retargetStubs pkgs.python3;
    postPatch = pkgs.lib.optionalString retargetStubs ''
      python3 ${../scripts/retarget_sdk_stubs.py} usr/lib
    '';
  };
  # Generated SDKs have no tree to patch until their upstream build completes.
  # Apply SDK patches to the installed tree, never to the generator sources.
  generatedArgs = patchArgs // {
    src = upstream.outPath;
    dontMakeSourcesWritable = false;
    dontConfigure = true;
    dontPatch = true;
    dontFixup = true;
    postInstall = pkgs.lib.optionalString needsPatch ''
      (
        cd "$out"
        chmod -R u+w .
        patchPhase
      )
    '';
  };
in assert def.host == "linux" && builtins.elem target def.targets;
assert builtins.elem retargetMethod [ "none" "stubs" "build" ];
prepared
