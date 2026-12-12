# Routine scenarios declare only the combinations we actually intend to measure.
# Adding a registry entry never implicitly multiplies unrelated experiments.
let
  basic = [ "minimal" "handmade" ];
  both = [ "device" "simulator" ];
  sim = [ "simulator" ];
  versions = builtins.attrNames (import ./sources.nix).llvmReleases;
  otherVersions = builtins.filter (v: v != "22") versions;
  native = apps: targets: linkers: {
    inherit apps targets linkers; sdks = [ "apple" ]; compiler = "apple-clang";
  };
  linux = sdks: targets: linkers: {
    inherit sdks targets linkers; apps = basic; compiler = "llvm22-clang";
  };
in {
  smoke = [
    (native basic both [ "apple-modern" ])
    (linux [ "minidarwin" ] both [ "mold" ])
  ];
  full = [
    (native basic both [ "apple-classic" ])
    (linux [ "minidarwin" ] both [ "llvm22" "cctools" "llvm22-upstream" "llvm22-pristine" "mold-upstream" ])
    (linux [ "isim" "ravynos" ] sim [ "mold" "llvm22" "cctools" ])
    (linux [ "scalino" "puredarwin" "zig-darwin-full" "tinygo-macos" ] both [ "llvm22" "cctools" ])
    (linux [ "scalino-ios" ] (both ++ [ "simulator-arm64" ]) [ "llvm22" "llvm22-upstream" "cctools" ])
    ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // { apps = [ "bazel-minimal" "handmade-uikit" ]; })
  ];
  experimental = [
    ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // { apps = [ "isim-pods" "isim-pods-debug" ]; })
    (linux [ "minidarwin" ] both [ "llvm17" "llvm18" "llvm19" "llvm20" "llvm21" "llvm23" ])
    ((linux [ "isim" ] sim [ "llvm22-upstream" ]) // {
      apps = [ "raw-resource" "localized-fr" "localized-it" "settings-root" "settings-localized" ];
    })
    # Framework/header coverage probes; unsupported SDK contents are measured failures.
    ((linux [ "minidarwin" ] both [ "llvm22-upstream" ]) // {
      apps = [ "bazel-minimal" "handmade-uikit" ];
    })
    ((linux [ "scalino-ios" ] (both ++ [ "simulator-arm64" ]) [ "llvm22-upstream" ]) // {
      apps = [ "bazel-minimal" "handmade-uikit" ];
    })
    # Hold the SDK and linker constant to isolate compiler differences.
  ] ++ map (v: (linux [ "minidarwin" ] both [ "llvm22-upstream" ]) // { compiler = "llvm" + v + "-clang"; }) otherVersions
    # Hold the SDK and compiler constant for pristine and packaged controls.
    ++ [ (linux [ "minidarwin" ] both (map (v: "llvm" + v + "-pristine") otherVersions))
         (linux [ "minidarwin" ] both (map (v: "llvm" + v + "-upstream") (builtins.filter (v: v != "17") otherVersions))) ];
}
