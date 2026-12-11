let sources = import ./ci/sources.nix; in {
  nixpkgs = sources.nixpkgs;
  candidates = {
    apple = { kind = "installed"; scope = "smoke"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "macos"; targets = [ "device" "simulator" ]; stage = "original"; };
    minidarwin = {
      kind = "release"; scope = "smoke"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" "llvm-version-sweep" ]; host = "linux"; targets = [ "device" "simulator" ]; stage = "retargeted";
      assembly = { kind = "archive"; root = "find-unistd"; };
    } // sources.sdkReleases.minidarwin;
    isim = {
      kind = "release"; scope = "full"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "linux"; targets = [ "simulator" ]; stage = "original";
      assembly = { kind = "archive"; root = "isim-0.36.0-linux-x86_64/sdk"; };
    } // sources.sdkReleases.isim;
    ravynos = {
      kind = "release"; scope = "full"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "linux"; targets = [ "simulator" ]; stage = "retargeted";
      assembly = { kind = "archive"; root = "find-unistd"; };
    } // sources.sdkReleases.ravynos;
  };
}
