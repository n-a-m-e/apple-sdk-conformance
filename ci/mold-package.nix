# One pinned source, upstream Cargo.lock and ordered, previously tested patches.
{ pkgs, source }:
pkgs.rustPlatform.buildRustPackage {
    pname = "mold-macho";
    version = builtins.substring 0 12 source.rev;
    src = source.outPath;
    cargoLock.lockFile = source.outPath + "/Cargo.lock";
    nativeBuildInputs = [ pkgs.pkg-config pkgs.cmake ];
    cargoBuildFlags = [ "-p" (builtins.fromTOML (builtins.readFile (source.outPath + "/cli/Cargo.toml"))).package.name "--bin" "mold" ];
    buildNoDefaultFeatures = true;
    buildFeatures = [ "macho-arm64" "macho-x86_64" ];
    # Qualification is the separately executed original-output regression matrix.
    doCheck = false;
    # Native Cargo install hook installs the declared executable.
    postInstall = ''mv "$out/bin/mold" "$out/bin/ld64.mold"'';

  }
