# Routine scenarios declare only the combinations we actually intend to measure.
# Adding a registry entry never implicitly multiplies unrelated experiments.
let
  basic = [ "minimal" "handmade" ];
  both = [ "device" "simulator" ];
  sim = [ "simulator" ];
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
    (linux [ "minidarwin" ] both [ "llvm22" "cctools" ])
    (linux [ "isim" "ravynos" ] sim [ "mold" "llvm22" "cctools" ])
    (linux [ "scalino" "puredarwin" "zig-darwin-full" "tinygo-macos" ] both [ "llvm22" "cctools" ])
    (native [ "bazel-minimal" "handmade-uikit" ] sim [ "apple-modern" ])
  ];
  experimental = [
    (linux [ "minidarwin" ] both [ "llvm17" "llvm18" "llvm19" "llvm20" "llvm21" "llvm23" ])
    (native [ "raw-resource" "localized-fr" "localized-it" "settings-root" "settings-localized" ] sim [ "apple-modern" ])
  ];
}
