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
    inherit pkgs name assembly source;
  };
  asset = def.asset or def.assets.${target};
  fetchAsset = sources.releaseAsset pkgs def;
  archive = fetchAsset asset;
  upstream = inputs.${a.sourceKey};
  # Source identity is independent of whether a tree or selected paths are staged.
  treeSource =
    if a ? package then
      if a ? nixpkgs || a ? sourceKey then sources.packageFrom pkgs inputs a
      else distributionPackages.${a.package}
    else upstream.outPath;
  # Assemble the original inputs first. All selected SDK modifications use
  # the same native patch phase on the resulting tree.
  original =
    if a.kind == "archive" then
      # Verified releases use the same native unpack phase, with the pinned
      # upstream verifier as its mandatory unpack command.
      assert (asset ? spec) == (a ? verifier) && (asset ? manifest) == (a ? verifier);
      assemble (a // pkgs.lib.optionalAttrs (a ? verifier) {
        nativeBuildInputs = [ pkgs.python3 ];
        dontMakeSourcesWritable = false;
        unpackCmd = ''
          python3 ${upstream.outPath}/${a.verifier} verify \
            --spec ${fetchAsset asset.spec} --manifest ${fetchAsset asset.manifest} \
            --artifact "$curSrc" --extract-to ${pkgs.lib.escapeShellArg a.root} || exit 1
        '';
      }) archive
    else if a.kind == "scalino" then
      assemble { kind = "tree"; root = a.triples.${target}; }
        (upstream.lib.${pkgs.system}.mkScalinoSysroot { triple = a.triples.${target}; })
    else if builtins.elem a.kind [ "tree" "layout" ] then assemble a treeSource
    else if a.kind == "padmint" then
      let
        # The upstream manifest is the single source of archive URLs, hashes and roots.
        tools = (builtins.fromJSON (builtins.readFile (upstream.outPath + "/padmint/tools.lock.json"))).tools;
        # The SDK-only experiment uses the upstream header companions, not
        # PadMint's compiler; the selected compiler is an independent input.
        sdkTools = pkgs.lib.remove "llvm" ([ "libcxx" ] ++ tools.libcxx.hosts.linux-x86_64."with");
        sdkInputs = builtins.listToAttrs (map (key:
          let
            tool = tools.${key};
            asset = tool.hosts.linux-x86_64;
            env = asset.env or tool.env;
            variable = builtins.head (builtins.attrNames env);
          in assert builtins.length (builtins.attrNames env) == 1;
          {
            name = variable;
            value = import ./sdk-assembly.nix {
              inherit pkgs;
              name = "padmint-" + key;
              assembly = { kind = "archive"; root = env.${variable}; };
              source = pkgs.fetchurl { inherit (asset) url sha256; };
            };
          }) sdkTools);
      in pkgs.runCommand name (sdkInputs // {
        nativeBuildInputs = [ pkgs.python3 ];
        PYTHONPATH = upstream.outPath;
      }) ''
        python3 -c 'from pathlib import Path; from padmint.ios_module import assemble, source_roots; assemble(Path("sdk"), source_roots())'
        mv sdk "$out"
      ''
    else if a.kind == "make" then
      assemble {
        kind = "make";
        inherit (a.builds.${target}) layout buildFlags;
        inherit (a) makeFlags;
        nativeBuildInputs = map (package:
          sources.packageFrom pkgs inputs { nixpkgs = "nixpkgs"; inherit package; }) a.tools;
      } upstream.outPath
    else throw ("unknown SDK source adapter " + a.kind);
  patches = import ./patches.nix { inherit pkgs; definition = def; };
in assert def.host == "linux" && builtins.elem target def.targets;
if patches == [] then original else pkgs.applyPatches {
  name = sdk + "-patched";
  src = original;
  inherit patches;
  allowSubstitutes = true;
  preferLocalBuild = false;
}
