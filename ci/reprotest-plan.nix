# Reuse the ordinary resolved application case; variations are diagnostic only.
let
  plan = import ./plan.nix {
    scope = "focused";
    experiment = {
      schema = 1; name = "reprotest"; hypothesis = "Vary the ordinary build environment";
      cases = [{ app = "handmade"; sdk = "isim"; target = "simulator"; compiler = "llvm22-clang"; linker = "llvm22"; }];
    };
  };
  case = builtins.head (builtins.filter (c: !c.reference) plan.cases);
in {
  inherit case;
  matrix.include = map (variation: { inherit variation; }) [ "build_path" "timezone" "umask" ];
}
