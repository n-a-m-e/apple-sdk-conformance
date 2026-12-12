# One pinned source, upstream Cargo.lock and ordered, previously tested patches.
{ profile ? "handmade", system ? builtins.currentSystem, pkgs ? (builtins.getFlake (import ./sources.nix).nixpkgs).legacyPackages.${system}, source ? builtins.fetchTree (import ./sources.nix).mold }:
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
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin"
      binary=$(find target -type f -path '*/release/mold' -print -quit)
      test -n "$binary"
      install -m755 "$binary" "$out/bin/ld64.mold"
      runHook postInstall
    '';
  };
in
{ inherit package profile; inherit sourcePin; sourceHash = source.narHash; }
