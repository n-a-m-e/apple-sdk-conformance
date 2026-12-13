{
  description = "Declarative Apple SDK conformance dependencies and structural checks";
  inputs = {
    nixpkgs17.url = "github:NixOS/nixpkgs/205fd4226592cc83fd4c0885a3e4c9c400efabb5";
    nixpkgs = { url = "github:NixOS/nixpkgs/300bae71132bafa9129482de1f63f66e7dd22543";  };
    mold = { url = "github:rui314/mold-macho/03ee61e0954d031cea5deab3159e328b37626a98"; flake = false;  };
    mold-main = { url = "github:rui314/mold/84882dcf3a014be860bdbb0bacf01c02477f4825"; flake = false; };
    cctools = { url = "github:tpoechtrager/cctools-port/c6fff8497ce090bd74dd1fdf71d59c02593223c9"; flake = false;  };
    tapi = { url = "github:tpoechtrager/apple-libtapi/2a5705470a92691520fa2ff589482ea6c4039740"; flake = false;  };
    dispatch = { url = "github:tpoechtrager/apple-libdispatch/75d416fbffb9ef05e94559d193917ffb007c6f0d"; flake = false;  };
    handmade = { url = "github:tommylau-exe/handmade-ios/b2d74e0841616519748ac29b13c789d5aaa94e10"; flake = false;  };
    # Source-only inputs: Nix owns their revision and NAR lock.
    lit18 = { url = "github:llvm/llvm-project/3b5b5c1ec4a3095ab096dd780e84d7ab81f3d7ff"; flake = false; };
    minidarwin18 = { url = "github:microlift/minidarwin/2eefe5871f5937c2d1bd6d1f8b5db26207c684c3"; flake = false; };
    minidarwin20 = { url = "github:microlift/minidarwin/e6c82ff4e4c2ecf53cd2d1592f1cad70d8f0c1c9"; flake = false; };
    minidarwin21 = { url = "github:microlift/minidarwin/53f1e23cd4ab3a49d926e3dd9a06f7e66b4385af"; flake = false; };
    bitten = { url = "github:GhouI/bitten/62fe4bcfb8221e8ff9bb89931573b4ccd724fe3e"; flake = false; };
    tinygo = { url = "github:tinygo-org/macos-minimal-sdk/f692f37e1f8a665cabcf876fd069ec219b158586"; flake = false; };
    lit17 = { url = "github:llvm/llvm-project/6009708b4367171ccdbf4b5905cb6a803753fe18"; flake = false; };
    lit19 = { url = "github:llvm/llvm-project/cd708029e0b2869e80abe31ddb175f7c35361f90"; flake = false; };
    lit20 = { url = "github:llvm/llvm-project/87f0227cb60147a26a1eeb4fb06e3b505e9c7261"; flake = false; };
    lit21 = { url = "github:llvm/llvm-project/2078da43e25a4623cab2d0d60decddf709aaea28"; flake = false; };
    lit22 = { url = "github:llvm/llvm-project/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1"; flake = false; };
    lit23 = { url = "github:llvm/llvm-project/392dfff97d29b59d77e5cac6d4b6ef2585fe7117"; flake = false; };
    bazel = { url = "github:bazelbuild/rules_apple/22c1f07e15300a04d593d6d17ee9f2791c172dd9"; flake = false; };
    uikit = { url = "github:tommylau-exe/handmade-ios/7b086608f9aa0e2e953c7da7c341267e24fc662c"; flake = false; };
    ld64 = { url = "github:apple-oss-distributions/ld64/1a4389663d65d6630e4b3e31ace2a86b6183b452"; flake = false; };
    llvm-test-suite = { url = "github:llvm/llvm-test-suite/28d2f36a29e8bb5de329a828f07729de66df0a9c"; flake = false; };
    zig-fixtures = { url = "github:ziglang/zig/18ce961fca33704095d3d09ddbc34703164812d0"; flake = false; };
    isim = { url = "github:kolabs-dev/isim/a9d8a1b82ef570e925c3d950706c8e8447f59a91"; flake = false; };
    # Consume the original upstream flake and its transitive lock graph.
    scalino.url = "github:lolgab/scalino/a39c81b21c42ac3a8e14d50f835b989db36a90e2?dir=packaging/nix";
    darling.url = "github:nixie-dev/darling-nix/e72040940bf77b308782cb99bfc382ef920448de";
    puredarwin.url = "git+https://github.com/PureDarwin/PureDarwin.git?rev=bbecbe3375280cf6770da6c95cc261ab8a46bee3&submodules=1";
  };
  outputs = inputs@{ self, nixpkgs, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-darwin" "x86_64-darwin" ];
      eachSystem = nixpkgs.lib.genAttrs systems;
    in {
      lib.plan = args: import ./ci/plan.nix (args // { inherit (nixpkgs) lib; });
      lib.registry = import ./ci/registry.nix {};
      packages = eachSystem (system: import ./ci/packages.nix { inherit system inputs; });
      # Populated only in a resolved-plan runner. No measured application outputs.
      dependencyJobs.x86_64-linux = if builtins.pathExists ./plan.json then
        let
          plan = builtins.fromJSON (builtins.readFile ./plan.json);
        in nixpkgs.lib.genAttrs plan.dependencies (name: self.packages.x86_64-linux.${name})
      else {};
      checks = eachSystem (system:
        let pkgs = nixpkgs.legacyPackages.${system}; in {
          structure = pkgs.writeText "conformance-structure.json" (builtins.toJSON (import ./ci/check-plan.nix { pkgs = nixpkgs.legacyPackages.x86_64-linux; inherit inputs; }));
        });
      devShells = eachSystem (system: let pkgs = nixpkgs.legacyPackages.${system}; in {
        default = pkgs.mkShell { packages = [ self.packages.${system}.worker-tools ]; };
      });
    };
}
