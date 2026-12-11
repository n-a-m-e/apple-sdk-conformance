{ toolchains = map (v: { id = "llvm" + toString v; version = toString v; nixpkgs = (import ./sdks.nix).nixpkgs; kind = "lld"; }) [ 18 19 20 21 22 23 ]; }
