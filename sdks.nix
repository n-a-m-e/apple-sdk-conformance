{
  nixpkgs = "github:NixOS/nixpkgs/300bae71132bafa9129482de1f63f66e7dd22543";
  candidates = {
    apple = { kind = "installed"; scope = "smoke"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "macos"; targets = [ "device" "simulator" ]; stage = "original"; };
    minidarwin = {
      kind = "release"; scope = "smoke"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" "llvm-version-sweep" ]; host = "linux"; targets = [ "device" "simulator" ]; stage = "retargeted";
      repo = "microlift/minidarwin"; tag = "v21.0.0"; layout = "find-unistd";
      assets = {
        device = { name = "minidarwin-sdk-aarch64-r21.tar.gz"; sha256 = "a01922e617075558f5f0f609e6a4fba68a334fd8eef442256cbe8c3c80d6d30f"; };
        simulator = { name = "minidarwin-sdk-x86_64-r21.tar.gz"; sha256 = "0e43735673b3dfaecea82bda1627d9bff89ba6c00f930620760b3ac081331745"; };
      };
    };
    isim = {
      kind = "release"; scope = "full"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "linux"; targets = [ "simulator" ]; stage = "original";
      repo = "kolabs-dev/isim"; tag = "v0.36.0"; layout = "isim-0.36.0-linux-x86_64/sdk";
      assets.simulator = { name = "isim-0.36.0-linux-x86_64.tar.gz"; sha256 = "d8c53a24daa9eddbad0bc8e51efe93d3854c9f2d868f3d7f452102aa34746520"; };
    };
    ravynos = {
      kind = "release"; scope = "full"; capabilities = [ "entry-point" "system-calls" "stack-protector" "bundle" ]; host = "linux"; targets = [ "simulator" ]; stage = "retargeted";
      repo = "ravynsoft/ravynos"; tag = "SDK_0.7.0.1"; layout = "find-unistd";
      assets.simulator = { name = "SDK_0.7.0.1.tar.xz"; sha256 = "9d6cd47b156c5cda0e2333814d0b267703ec5980fcbd700607747d3c08fbb7d8"; };
    };
  };
}
