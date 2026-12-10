# Alternative Mach-O linkers: independent implementations and historical
# controls. SDK lanes come from the existing registry; no duplicate SDK list.
let
  registry = import ./handmade-c-toolchains.nix;
  current = (import ./sdks.nix).nixpkgs;
  upstream = id: source: kind: { inherit id source kind; };
  modern = map (t: { id = t.id + "-modern-layout"; source = t.nixpkgs; kind = "patched-lld"; inherit (t) version; }) (builtins.filter (t: t.kind == "lld") registry.toolchains);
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
  ] ++ modern;
in {
  inherit tools;
  matrix.include = builtins.concatLists (map (tool: map (pair: pair // { inherit tool; }) registry.pairMatrix.include) tools);
  comparisonMatrix.include = map (tool: { inherit tool; }) tools;
}
