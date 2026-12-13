# SDK preparation: use upstream source assembly or a pinned release, then
# apply the explicitly selected local changes through native derivations.
{ sdk, target, def, inputs, isimDistribution, pkgs }:
let
  sources = import ./sources.nix;
  a = def.assembly;
  # Architecture-independent release archives share the extraction derivation.
  name = "${def.variantOf or sdk}" + (if def ? asset then "" else "-${target}") + "-original";
  assemble = assembly: source: import ./sdk-assembly.nix { inherit pkgs name assembly source; };
  tree = root: assemble { kind = "tree"; inherit root; };
  asset = def.asset or def.assets.${target};
  pinned = sources.sdkReleases.isim;
  fetchAsset = file: pkgs.fetchurl { url = "https://github.com/${def.repo}/releases/download/${def.tag}/${file.name}"; inherit (file) sha256; };
  archive = fetchAsset asset;
  arch = if target == "device" then "arm64" else "x86_64";
  clang = pkgs.llvmPackages_22.clang-unwrapped;
  lld = pkgs.llvmPackages_22.lld;
  scalinoTriple = a.triples.${target} or ((if target == "device" then "aarch64" else "x86_64") + "-apple-darwin");
  scalinoInput = assert a.source == sources.uri "scalino"; inputs.scalino;
  tinygoSource = assert a.source == sources.uri "tinygo"; inputs.tinygo.outPath;
  original =
    if def.kind == "release" then
      if a.kind == "verified-minidarwin" then
        assert a.source == sources.uri a.sourceKey;
        pkgs.runCommand name { nativeBuildInputs = [ pkgs.python3 ]; } ''
          python3 ${inputs.${a.sourceKey}.outPath}/scripts/mdrootfs.py verify \
            --spec ${fetchAsset asset.spec} --manifest ${fetchAsset asset.manifest} \
            --artifact ${archive} --extract-to "$out"
          test -f "$out/usr/include/unistd.h"
        ''
      else if isimDistribution != null && def.repo == pinned.repo && def.tag == pinned.tag
        && target == "simulator" && asset == pinned.assets.simulator
        && a == { kind = "archive"; root = "isim-0.36.0-linux-x86_64/sdk"; }
      then tree "sdk" isimDistribution
      else assemble a archive
    else if def.kind != "assembled" then throw ("unknown SDK kind " + def.kind)
    else if a.kind == "scalino" then tree scalinoTriple
      (scalinoInput.lib.x86_64-linux.mkScalinoSysroot { triple = scalinoTriple; })
    else if a.kind == "upstream-package" then
      let upstream = if a ? sourceKey then
        assert a.source == sources.uri a.sourceKey; inputs.${a.sourceKey}
        else builtins.getFlake a.source; # Isolated PureDarwin exception.
      in tree a.root (pkgs.lib.attrByPath (pkgs.lib.splitString "." a.package)
        (throw "missing upstream SDK package") upstream.legacyPackages.x86_64-linux)
    else if a.kind == "source-tree" then tree a.root inputs.${a.sourceKey}.outPath
    else if a.kind == "zig-darwin" then pkgs.runCommand name { nativeBuildInputs = [ pkgs.findutils pkgs.coreutils ]; } ''
      mapfile -t headers < <(find -L ${pkgs.${a.package}} -path '*/${a.headers}/unistd.h' -print | LC_ALL=C sort)
      mapfile -t stubs < <(find -L ${pkgs.${a.package}} -path '*/libc/darwin/libSystem.tbd' -print | LC_ALL=C sort)
      test "''${#headers[@]}" = 1
      test "''${#stubs[@]}" = 1
      mkdir -p "$out/usr/include" "$out/usr/lib"
      cp -a "$(dirname "''${headers[0]}")/." "$out/usr/include/"
      cp -L "''${stubs[0]}" "$out/usr/lib/libSystem.tbd"
    ''
    else if a.kind == "bitten" then pkgs.stdenv.mkDerivation {
      inherit name;
      src = assert a.source == sources.uri "bitten"; inputs.bitten.outPath;
      nativeBuildInputs = [ pkgs.llvmPackages_22.clang pkgs.gnumake ];
      dontConfigure = true;
      dontFixup = true;
      makeFlags = [ "CC=gcc" "CLANG=clang" ];
      buildFlags = [ "build/sdk/libSystem.tbd" ];
      enableParallelBuilding = true;
      installPhase = ''
        runHook preInstall
        mkdir -p "$out/usr/include" "$out/usr/lib"
        cp -a sdk/include/. "$out/usr/include/"
        test -s build/sdk/libSystem.tbd
        cp build/sdk/libSystem.tbd "$out/usr/lib/"
        runHook postInstall
      '';
    }
    else if a.kind == "tinygo" then pkgs.stdenvNoCC.mkDerivation {
      inherit name;
      src = tinygoSource;
      nativeBuildInputs = [ clang lld pkgs.gnumake pkgs.coreutils pkgs.findutils pkgs.gnused ];
      dontConfigure = true;
      dontFixup = true; # preserve upstream stub bytes
      makeFlags = [ "CLANG=${clang}/bin/clang" ];
      buildFlags = [ "sysroot-macos-${arch}" ];
      installPhase = ''
        runHook preInstall
        cp -a "sysroot-macos-${arch}" "$out"
        runHook postInstall
      '';
    }
    else throw ("unknown SDK source adapter " + a.kind);
  patches = import ./patches.nix { inherit pkgs; definition = def; };
  compiled = if patches == [] then original else pkgs.applyPatches {
    name = "${sdk}-${target}-patched";
    src = original;
    inherit patches;
    allowSubstitutes = true;
    preferLocalBuild = false;
    installPhase = ''mkdir -p "$out"; cp -a . "$out/"'';
  };
in assert def.host == "linux" && builtins.elem target def.targets;
assert builtins.elem def.stage [ "original" "retargeted" ];
if def.stage == "original" then compiled else import ./sdk-retarget.nix {
  inherit pkgs sdk target compiled; definition = def;
  source = if a.kind == "tinygo" then tinygoSource else null;
}
