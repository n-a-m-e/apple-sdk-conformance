# SDK preparation: use upstream source assembly or a pinned release, then
# apply the explicitly selected local changes through native derivations.
{ sdk, target, def, inputs, distributionPackages, pkgs }:
let
  sources = import ./sources.nix;
  a = def.assembly;
  # Actual derivation inputs distinguish target-specific assemblies. Do not
  # manufacture different store paths for identical SDK inputs.
  name = (def.stubPreparation.base or sdk) + "-original";
  assemble = assembly: source: import ./sdk-assembly.nix {
    inherit pkgs name assembly source;
  };
  asset = def.asset or def.assets.${target};
  fetchAsset = sources.releaseAsset pkgs def;
  archive = fetchAsset asset;
  upstream = inputs.${a.sourceKey};
  # Source identity is independent of whether a tree or selected paths are staged.
  treeSource =
    if a ? distribution then distributionPackages.${a.distribution}
    else if a ? package then sources.packageFrom pkgs inputs a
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
    else if a.kind == "padmint" then
      let
        # The upstream manifest is the single source of archive URLs, hashes and roots.
        tools = (builtins.fromJSON (builtins.readFile (upstream.outPath + "/padmint/tools.lock.json"))).tools;
        # The SDK-only experiment uses the upstream header companions, not
        # PadMint's compiler; the selected compiler is an independent input.
        sdkTools = pkgs.lib.remove "llvm" ([ "libcxx" ] ++ tools.libcxx.hosts.linux-x86_64."with");
        sdkInputs = pkgs.lib.mergeAttrsList (map (key:
          let
            tool = tools.${key};
            asset = tool.hosts.linux-x86_64;
          in builtins.mapAttrs (_: root: import ./sdk-assembly.nix {
            inherit pkgs;
            name = "padmint-" + key;
            # Use the original installer's member selection and checks,
            # while Nix owns fetching, digest verification and the output.
            assembly = assert builtins.elem asset.archive [ "tar.gz" "tar.xz" ]; {
              kind = "archive"; inherit root;
              nativeBuildInputs = [ pkgs.python3 ];
              unpackCmd = ''
                PYTHONPATH=${upstream.outPath} python3 -c 'import json, sys; from pathlib import Path; from padmint.tools import _extract_tar, _check_members; members = json.loads(sys.argv[2]); _extract_tar(sys.argv[1], Path("."), members); _check_members(Path("."), members)' "$curSrc" ${pkgs.lib.escapeShellArg (builtins.toJSON (asset.members or null))} || exit 1
              '';
            };
            source = pkgs.fetchurl { inherit (asset) url sha256; };
          }) (asset.env or (tool.env or {}))) sdkTools);
      in pkgs.runCommand name (sdkInputs // {
        nativeBuildInputs = [ pkgs.python3 ];
        PYTHONPATH = upstream.outPath;
      }) ''
        python3 -c 'from pathlib import Path; from padmint.ios_module import assemble, source_roots; assemble(Path("sdk"), source_roots())'
        mv sdk "$out"
      ''
    else if a.kind == "make" then
      assemble (a // a.builds.${target} // {
        nativeBuildInputs = map (sources.packageFrom pkgs inputs) a.tools;
      }) upstream.outPath
    else assemble a treeSource;
  patches = import ./patches.nix { inherit pkgs; definition = def; };
in assert def ? assembly && builtins.elem target def.targets;
if patches == [] && !(def ? stubPreparation) then original else pkgs.applyPatches ({
  name = sdk + "-patched";
  src = original;
  inherit patches;
  allowSubstitutes = true;
  preferLocalBuild = false;
} // pkgs.lib.optionalAttrs (def ? stubPreparation) {
  dontMakeSourcesWritable = false;
  nativeBuildInputs = [ pkgs.python3 ];
  postPatch = ''
    python3 ${../scripts/prepare-tbd.py} usr/lib ${pkgs.lib.escapeShellArgs (def.stubPreparation.versions or [])}
  '';
})
