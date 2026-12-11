# Alternative Mach-O linkers: independent implementations and historical
# controls. SDK lanes come from the existing registry; no duplicate SDK list.
let
  registry = import ./handmade-c-toolchains.nix;
  current = (import ./sdks.nix).nixpkgs;
  upstream = id: source: kind: { inherit id source kind; };
  modern = map (t: { id = t.id + "-modern-layout"; source = t.nixpkgs; kind = "patched-lld"; inherit (t) version; }) (builtins.filter (t: t.kind == "lld") registry.toolchains);
  new = [
    (upstream "qld" "github:KarpelesLab/qld/5d3b6cb4a5cd34b42acece1c4557bffe17a8509b" "cargo")
    (upstream "mold-cpp-historical" "github:rui314/mold/bd584ac05eb58c518cbf0551cfae6ae9c4cd9565" "cmake")
    (upstream "zig-zld-rexicon" "github:Rexicon226/zld/135c59461846d108fe5d2721ec580d27a55f5cab" "zig-standalone")
    (upstream "zig-zld-luuk" "github:Luukdegram/zld/1e7260292a71d3e70b96b752b203e09f47e811c6" "zig-standalone")
  ];
  # Audit-only candidates: no misleading stand-in or unsupported output.
  research = [
    ((upstream "xold" "github:sabify/xold/432b4b618a30354acd1347fa5b25d6443801f6e4" "static-only") // { reason = "Mach-O dynamic output is explicitly unimplemented upstream."; })
    ((upstream "mink" "github:briar-systems/mink/fc70b45dc21cd845b70fa61f6f284b386beac5c9" "audit") // { reason = "Independent Mach-O writer; pinned compiler bootstrap and iOS target acceptance not yet verified."; })
    ((upstream "salam-native" "github:SalamLang/Salam/2780c89400856e9625ade1177442224899497785" "audit") // { reason = "Integrated native Mach-O linker documents macOS; standalone external-object invocation and unsigned iOS target not verified."; })
  ];
  binder = map (t: t // { id = "llvm" + t.version + "-modern-no-opportunistic-binder"; skipOpportunisticBinder = true; }) (builtins.filter (t: builtins.elem t.version [ "18" "23" ]) modern);
  # Simulator-only diagnostic routes; vary documented headerpad values
  # independently of the full SDK binder-suppression experiment.
  simulatorPadding = builtins.concatLists (map (t: map (pad: t // {
    id = "llvm" + t.version + "-sim-headerpad-" + pad;
    headerPad = pad;
    simulatorOnly = true;
  }) [ "20" "30" "40" "50" "60" ]) (builtins.filter (t: builtins.elem t.version [ "18" "23" ]) modern));
  # Combine two independently verified source/link-option changes.
  simulatorCombined = map (t: t // {
    id = "llvm" + t.version + "-sim-binder-pad50";
    headerPad = "50";
    simulatorOnly = true;
    combinedSimulator = true;
  }) binder;
  simulatorAligned = map (t: t // {
    id = "llvm" + t.version + "-sim-binder-pad50-align2";
    alignX86Stubs = true;
  }) simulatorCombined;
  # Diagnostic only: upstream headerpad regression is retained; no automatic rollout.
  reservation = map (t: t // {
    id = "llvm22-modern-reservation";
    skipOpportunisticBinder = true;
    alignX86Stubs = true;
    modernHeaderReservation = true;
  }) (builtins.filter (t: t.version == "22") modern);
  tools = [
    (upstream "mold-rust" "github:rui314/mold/84882dcf3a014be860bdbb0bacf01c02477f4825" "cargo")
    (upstream "mold-macho" "github:rui314/mold-macho/03ee61e0954d031cea5deab3159e328b37626a98" "cargo")
    (upstream "sold" "github:bluewhalesystems/sold/59577929295b33e80da9e901f09543b4c4446c11" "cmake")
    (upstream "forged" "github:danielchristiancazares/forged/b24edfd5ed030543a3a5f4ecfe779cf39402a277" "cmake")
    (upstream "wild" "github:wild-linker/wild/e28d932a5627ba0775ff841761fbc3c1c037bd5d" "cargo")
    (upstream "bald" "github:kevinheavey/bald/25b04fff5df061dfd91cfb33befba546f7f2c9ac" "flake")
    (upstream "zig-native" current "zig")
    (upstream "zig-zld" "github:moosichu/zld/ba6b98d15331ba6c2c884db956e4ce628c108986" "zig-standalone")
    (upstream "zelda" "github:ellacrity/zelda/087c50ef30c547c64f568d0e517e4f09f484bedc" "zig-standalone")
    (upstream "vertex" "github.com/vertex-language/vcc/cmd/vcc@v0.0.0-20260921225840-efd83d6cd1be" "go")
    # ZLD's documented build requires Xcode and can silently fall back to
    # Apple's linker. Register explicitly, but block that route on Linux.
    (upstream "apple-zld" "github:michaeleisel/zld/519197a3bf4dbe47ea5a3bbce609df166f6f976d" "xcode-required")
    (upstream "llvm23" current "lld")
    (upstream "cctools-port" "github:NixOS/nixpkgs/205fd4226592cc83fd4c0885a3e4c9c400efabb5" "cctools")
  ] ++ modern ++ new ++ binder ++ simulatorPadding ++ simulatorCombined ++ simulatorAligned ++ reservation;
in {
  inherit tools research;
  newIds = map (t: t.id) new;
  matrix.include = builtins.concatLists (map (tool: map (pair: pair // { inherit tool; }) (builtins.filter (pair: !(tool.simulatorOnly or false) || builtins.match ".*simulator" pair.target != null) registry.pairMatrix.include)) tools);
  comparisonMatrix.include = map (tool: { inherit tool; }) tools;
}
