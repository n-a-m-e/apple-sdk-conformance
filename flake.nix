{
  description = "Declarative Apple SDK conformance dependencies and structural checks";
  inputs = {
    nixpkgs17.url = "github:NixOS/nixpkgs/205fd4226592cc83fd4c0885a3e4c9c400efabb5";
    nixpkgs = { url = "github:NixOS/nixpkgs/300bae71132bafa9129482de1f63f66e7dd22543";  };
    mold = { url = "github:rui314/mold-macho/03ee61e0954d031cea5deab3159e328b37626a98"; flake = false;  };
    cctools = { url = "github:tpoechtrager/cctools-port/c6fff8497ce090bd74dd1fdf71d59c02593223c9"; flake = false;  };
    tapi = { url = "github:tpoechtrager/apple-libtapi/2a5705470a92691520fa2ff589482ea6c4039740"; flake = false;  };
    dispatch = { url = "github:tpoechtrager/apple-libdispatch/75d416fbffb9ef05e94559d193917ffb007c6f0d"; flake = false;  };
    handmade = { url = "github:tommylau-exe/handmade-ios/b2d74e0841616519748ac29b13c789d5aaa94e10"; flake = false;  };
  };
  outputs = inputs@{ self, nixpkgs, ... }:
    let
      registry = import ./ci/registry.nix {};
      systems = [ "x86_64-linux" "aarch64-darwin" "x86_64-darwin" ];
      eachSystem = nixpkgs.lib.genAttrs systems;
      linux = system: system == "x86_64-linux";
      select = pred: attrs: nixpkgs.lib.filterAttrs pred attrs;
      lock = (import ./ci/sources.nix).lock;
      pinsMatch = builtins.all (n: inputs.${n}.rev == lock.git.${n}.rev) [ "nixpkgs" "nixpkgs17" "mold" "cctools" "tapi" "dispatch" "handmade" ];
    in assert pinsMatch; {
      lib = (import ./default.nix) // {
        dependencySnapshot = import ./ci/dependency-snapshot.nix { inherit inputs; packages = self.packages.x86_64-linux; };
        affected = import ./ci/affected.nix;
      };
      packages = eachSystem (system:
        let pkgs = nixpkgs.legacyPackages.${system}; in
        if !linux system then {} else
        (builtins.mapAttrs (id: _: import ./ci/compiler-package.nix { inherit id system pkgs inputs; })
          (select (_: d: d.kind == "nix") registry.compilers))
        // (builtins.mapAttrs (id: _: import ./ci/linker-package.nix { inherit id system pkgs inputs; })
          (select (_: d: builtins.elem "linux" d.hosts && d.kind != "native") registry.linkers))
        // builtins.listToAttrs (builtins.concatMap (sdk:
          map (target: { name = "sdk-" + sdk + "-" + target; value = (import ./ci/sdk.nix { inherit sdk target pkgs; }).linked; })
            registry.sdks.${sdk}.targets) (builtins.attrNames (select (_: d: d.host == "linux") registry.sdks))));
      # Populated only in a resolved-plan runner. No measured application outputs.
      dependencyJobs.x86_64-linux = if builtins.pathExists ./plan.json then
        let
          roots = import ./ci/dependency-roots.nix {
            plan = builtins.fromJSON (builtins.readFile ./plan.json);
            pkgs = nixpkgs.legacyPackages.x86_64-linux;
            inherit inputs;
          };
          derivations = builtins.concatLists (builtins.attrValues roots);
        in builtins.listToAttrs (map (d: {
          name = builtins.substring 0 32 (builtins.unsafeDiscardStringContext (builtins.baseNameOf d.drvPath)) + "-" + d.outputName;
          value = d;
        }) derivations)
      else {};
      checks = eachSystem (system:
        let pkgs = nixpkgs.legacyPackages.${system}; in {
          structure = pkgs.writeText "conformance-structure.json" (builtins.toJSON (import ./ci/check-plan.nix));
        });
      devShells = eachSystem (system: let pkgs = nixpkgs.legacyPackages.${system}; in {
        default = pkgs.mkShell { packages = with pkgs; [ jq python3 coreutils gnutar ]; };
      });
    };
}
