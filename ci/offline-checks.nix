# Offline synthetic checks using the same source files as CI, no GitHub token.
{ pkgs }:
let
  src = pkgs.lib.fileset.toSource {
    root = ../.;
    fileset = pkgs.lib.fileset.unions [
      ../scripts/evidence-common.sh
      ../scripts/verify-report-archive.py
      ../tests/configuration/test-report-archive.py
      ../scripts/package-canonical-app.sh
      ../tests/configuration/test-package-canonical-app.sh
      ../scripts/resolve-source-manifest.sh
      ../scripts/historical-artifacts.py
      ../scripts/replica_junit.py
      ../scripts/report-derivation-dependencies.py
      ./comparison-contracts.json
      ../tests/configuration/test-evidence-common.sh
      ../tests/configuration/test-source-manifest.sh
      ../tests/configuration/test-comparison-contracts.sh
      ../tests/configuration/test-historical-artifacts.py
      ../tests/configuration/test-replica-junit.py
      ../tests/configuration/test-derivation-dependencies.py
    ];
  };
  run = name: commands: pkgs.runCommand name {
    nativeBuildInputs = with pkgs; [ bash coreutils diffutils jq python3 gnugrep gnused gnutar ];
    inherit src;
    tarProfile = builtins.toJSON { inherit ((import ../minimal-build-profiles.nix).handmade) tarFlags; };
  } ''
    cp -r "$src" work
    chmod -R u+w work
    cd work
    export PYTHONDONTWRITEBYTECODE=1
    ${commands}
    touch "$out"
  '';
in {
  evidence-verification = run "evidence-verification-tests" ''
    bash tests/configuration/test-comparison-contracts.sh
    bash tests/configuration/test-evidence-common.sh
    bash tests/configuration/test-source-manifest.sh
    python3 tests/configuration/test-historical-artifacts.py
    bash tests/configuration/test-package-canonical-app.sh
    python3 tests/configuration/test-report-archive.py
  '';
  report-verification = run "report-verification-tests" ''
    python3 tests/configuration/test-replica-junit.py
    python3 tests/configuration/test-derivation-dependencies.py
  '';
}
