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
  tree = root: source: if root == "" then source
    else assemble { kind = "tree"; inherit root; } source;
  asset = def.asset or def.assets.${target};
  fetchAsset = sources.releaseAsset pkgs def;
  archive = fetchAsset asset;
  upstream = inputs.${a.sourceKey};
  # Source identity is independent of whether a tree or selected paths are staged.
  treeSource =
    if a ? nixpkgs then sources.packageFrom pkgs inputs a
    else if a ? sourceKey && a ? package then
      pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." a.package) upstream.legacyPackages.${pkgs.system}
    else if a ? sourceKey then upstream.outPath
    else distributionPackages.${a.package};
  # Assemble the original inputs first. All selected SDK modifications use
  # the same native patch phase on the resulting tree.
  original =
    if a.kind == "verified-minidarwin" then
      pkgs.applyPatches {
        inherit name;
        src = archive;
        sourceRoot = "sdk";
        allowSubstitutes = true;
        preferLocalBuild = false;
        nativeBuildInputs = [ pkgs.python3 ];
        # Never fall back to unverified native archive extraction.
        unpackCmd = ''
          python3 ${upstream.outPath}/scripts/mdrootfs.py verify \
            --spec ${fetchAsset asset.spec} --manifest ${fetchAsset asset.manifest} \
            --artifact "$curSrc" --extract-to sdk || exit 1
          test -f sdk/usr/include/unistd.h || exit 1
        '';
      }
    else if a.kind == "archive" then assemble a archive
    else if a.kind == "scalino" then tree a.triples.${target}
      (upstream.lib.x86_64-linux.mkScalinoSysroot { triple = a.triples.${target}; })
    else if a.kind == "tree" then tree a.root treeSource
    else if a.kind == "source-layout" then
      assemble { kind = "layout"; inherit (a) layout; } treeSource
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
