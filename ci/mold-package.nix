# One pinned source, upstream Cargo.lock and ordered, previously tested patches.
# Keep synthetic identity in a distinct derivation; never use it as official provenance.
{ profile ? "handmade", diagnostic ? false, system ? builtins.currentSystem, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system}, source ? import ./fetch-source.nix (import ./sources.nix).mold }:
let
  sourcePin = (import ./sources.nix).mold;
  package = pkgs.rustPlatform.buildRustPackage {
    pname = "mold-macho-${profile}";
    version = builtins.substring 0 12 source.rev;
    src = source.outPath;
    cargoLock.lockFile = source.outPath + "/Cargo.lock";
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
{ inherit package profile diagnostic; inherit sourcePin; sourceHash = source.narHash; }
