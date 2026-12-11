# One pinned source, upstream Cargo.lock and ordered, previously tested patches.
# Keep synthetic identity in a distinct derivation; never use it as official provenance.
{ profile ? "handmade", system ? builtins.currentSystem }:
let
  sourcePin = (import ./sources.nix).mold;
  pin = builtins.match "github:([^/]+)/([^/]+)/([0-9a-f]+)" sourcePin;
  source = builtins.fetchTree { type = "github"; owner = builtins.elemAt pin 0; repo = builtins.elemAt pin 1; rev = builtins.elemAt pin 2; };
  pkgs = (builtins.getFlake (import ../sdks.nix).nixpkgs).legacyPackages.${system};
  diagnostic = profile == "synthetic";
  patches = [
    ../patches/mold-content-uuid.patch
    ../patches/mold-arm64-small-layout.patch
    ../patches/mold-modern-simulator-layout.patch
  ] ++ (if profile == "uuid" then [] else [
    ../patches/mold-modern-stub-alignment.patch
    ../patches/mold-modern-single-unwind.patch
  ]) ++ (if diagnostic then [ ../patches/mold-synthetic-metadata.patch ] else []);
  package = pkgs.rustPlatform.buildRustPackage {
    pname = "mold-macho-${profile}";
    version = builtins.substring 0 12 source.rev;
    src = source.outPath;
    cargoLock.lockFile = source.outPath + "/Cargo.lock";
    inherit patches;
    nativeBuildInputs = [ pkgs.pkg-config pkgs.cmake ];
    cargoBuildFlags = [ "-p" "mold-macho-cli" ];
    buildNoDefaultFeatures = true;
    buildFeatures = [ "macho-arm64" "macho-x86_64" ];
    # Qualification is the separately executed original-output regression matrix.
    doCheck = false;
    postPatch = ''
      mkdir -p package-evidence
      ${pkgs.lib.optionalString diagnostic ''
        cp ${./apple-metadata-compatibility.json} package-evidence/metadata-profile.json
        sha256sum macho/chunks/mod.rs > package-evidence/patched-writer.sha256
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
{ inherit package patches profile diagnostic; inherit sourcePin; sourceHash = source.narHash; }
