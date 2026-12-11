# One pinned source, upstream Cargo.lock and ordered, previously tested patches.
# Keep synthetic identity in a distinct derivation; never use it as official provenance.
{ profile ? "handmade", system ? builtins.currentSystem }:
let
  registry = import ../handmade-c-alternative-linkers.nix;
  tool = builtins.head (builtins.filter (t: t.id == "mold-macho") registry.tools);
  pin = builtins.match "github:([^/]+)/([^/]+)/([0-9a-f]+)" tool.source;
  source = builtins.fetchTree { type = "github"; owner = builtins.elemAt pin 0; repo = builtins.elemAt pin 1; rev = builtins.elemAt pin 2; };
  pkgs = (builtins.getFlake (import ../sdks.nix).nixpkgs).legacyPackages.${system};
  diagnostic = profile == "synthetic";
  patches = [
    "patch-mold-content-uuid.py"
    "patch-mold-arm64-small-layout.py"
    "patch-mold-modern-simulator-layout.py"
  ] ++ (if profile == "uuid" then [] else [
    "patch-mold-modern-stub-alignment.py"
    "patch-mold-modern-single-unwind.py"
  ]) ++ (if diagnostic then [ "patch-apple-metadata-compat.py" ] else []);
  ordinary = builtins.filter (p: p != "patch-apple-metadata-compat.py") patches;
  package = pkgs.rustPlatform.buildRustPackage {
    pname = "mold-macho-${profile}";
    version = builtins.substring 0 12 source.rev;
    src = source.outPath;
    cargoLock.lockFile = source.outPath + "/Cargo.lock";
    nativeBuildInputs = [ pkgs.python3 pkgs.pkg-config pkgs.cmake ];
    cargoBuildFlags = [ "-p" "mold-macho-cli" ];
    buildNoDefaultFeatures = true;
    buildFeatures = [ "macho-arm64" "macho-x86_64" ];
    # Qualification is the separately executed original-output regression matrix.
    doCheck = false;
    postPatch = ''
      mkdir -p package-evidence
      ${builtins.concatStringsSep "\n" (map (name: "python3 " + toString (builtins.path { path = ../scripts + "/${name}"; inherit name; }) + " .") ordinary)}
      ${pkgs.lib.optionalString diagnostic ''
        python3 ${../scripts/patch-apple-metadata-compat.py} . mold-completeuuid package-evidence ${../ci/apple-metadata-compatibility.json}
      ''}
    '';
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin" "$out/share/mold-evidence"
      binary=$(find target -type f -path '*/release/mold' -print -quit)
      test -n "$binary"
      install -m755 "$binary" "$out/bin/ld64.mold"
      cp Cargo.lock "$out/share/mold-evidence/Cargo.lock"
      cp -a package-evidence/. "$out/share/mold-evidence/"
      runHook postInstall
    '';
  };
in
assert builtins.elem profile [ "uuid" "handmade" "synthetic" ];
{ inherit package patches profile diagnostic; sourcePin = tool.source; sourceHash = source.narHash; }
