# Pinned toolchain and historical evidence registry. SDK artifacts contain
# only open candidate inputs/outputs; Apple artifacts contain outputs only.
let
  p = (import ./minimal-build-profiles.nix).handmade;
  current = (import ./sdks.nix).nixpkgs;
  historical = "github:NixOS/nixpkgs/205fd4226592cc83fd4c0885a3e4c9c400efabb5";
  dev = p.targets.device;
  sim = p.targets.simulator;
  targets = [ dev sim ];
  replicas = [ 1 2 ];
  llvm = map (v: { id = "llvm${toString v}"; version = toString v; nixpkgs = if v == 17 then historical else current; kind = "lld"; }) [ 17 18 19 20 21 22 23 ];
  alternatives = [
    { id = "cctools-port"; version = "21"; nixpkgs = historical; kind = "cctools"; }
    { id = "darwin-tools-linux"; version = "21"; nixpkgs = current; kind = "darwin-tools"; }
  ];
  toolchains = llvm ++ alternatives;
  retarget = sdk: target: run: stage: {
    inherit sdk target run stage; artifact = "retarget-${sdk}--${target}";
    object = "main.o"; stub = if sdk == "tinygo-macos" then "" else if stage == "apple-aligned" then "apple-aligned.tbd" else "${stage}/libSystem.tbd";
    classification = "candidate-object";
  };
  gen = target: { sdk = "apple-sdk-gen"; inherit target; run = 48535369442; artifact = "generated-c-${target}"; stage = "apple-aligned"; object = "main.o"; stub = "apple-aligned/libSystem.tbd"; classification = "candidate-object"; };
  relink = sdk: target: run: { inherit sdk target run; artifact = "relink-${sdk}"; stage = "aligned"; object = "main.o"; stub = "aligned/libSystem.tbd"; classification = "candidate-object"; };
  control = sdk: target: stage: { inherit sdk target stage; run = 48545419975; artifact = "linker-recovery-${sdk}--${target}"; object = "shared-reference.o"; stub = "${stage}/libSystem.tbd"; classification = "shared-object-linker-control"; };
  lanes = (map gen targets)
    ++ (builtins.concatLists (map (sdk: map (target: retarget sdk target (if target == dev then 48535369426 else if sdk == "puredarwin" then 48523990058 else 48524816860) "apple-aligned") targets) [ "tinygo-macos" "puredarwin" "xenolith-open" "scalino" ]))
    ++ [ (retarget "osxcross-open" dev 48543146736 "corrected-executable-export") (relink "osxcross-open" sim 48536060923) ]
    ++ (map (t: retarget "minidarwin" t 48543146736 "runtime-binder-declared") targets)
    ++ [ (relink "graphics-gd" dev 48535768005) (relink "bitten-darwin" sim 48535768005) (relink "zig-darwin" sim 48543584998)
      { sdk = "isim"; target = sim; run = 48523197732; artifact = "isim-metadata"; stage = "apple-version"; object = "main.o"; stub = "apple-version/libSystem.tbd"; classification = "candidate-object"; }
      (control "pli-darwin" dev "binder-supplemented") (control "pli-darwin" sim "binder-supplemented") (control "zero-csharp-darwin" dev "binder-spelling-corrected")
    ];
  pairs = builtins.concatLists (map (target: map (replica: { inherit target replica; }) replicas) targets);
in {
  inherit lanes toolchains;
  pairMatrix.include = pairs;
  sweepMatrix.include = builtins.concatLists (map (tool: map (pair: pair // { inherit tool; }) pairs) toolchains);
}
