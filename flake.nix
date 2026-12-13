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
    gamepack-mini = { url = "github:HFYKratos/3ds2apple/f555c7ebfe76653b676e7eaf4757fc8fbfb12f97"; flake = false; };
    refract-ios = { url = "github:CelestialSayuki/refract/d3ae2dd035d5cc6b2279a14756fda306b6fe8ec2"; flake = false; };
    mine-darwin = { url = "github:gfyrgu/Mine/eceacd8d641843663b61b11add8381bb371c15b3"; flake = false; };
    scion-darwin = { url = "github:inigo99/scion/364787adb42c22da20ba3a2f76780ec1fa9b136d"; flake = false; };
    finch = { url = "github:calebtrueman/finch/2d9b1bb1af57e14462e4621d194929188a8845b0"; flake = false; };
    apple-oss-libc = { url = "github:apple-oss-distributions/Libc/71bbe350ab79eef58113991d817ccc6165061a64"; flake = false; };
    apple-oss-xnu = { url = "github:apple-oss-distributions/xnu/f6217f891ac0bb64f3d375211650a4c1ff8ca1ea"; flake = false; };
    darling-libc = { url = "github:darlinghq/darling-libc/3a67b1150c3c61dc1c9a121e022501020ca0a2ab"; flake = false; };
    apple-oss-libpthread = { url = "github:apple-oss-distributions/libpthread/42d026df5b07825070f60134b980a1ec2552dfee"; flake = false; };
    apple-oss-libmalloc = { url = "github:apple-oss-distributions/libmalloc/c49dafa25f1efe8607701ae6014a663ad2ee437f"; flake = false; };
    apple-oss-libplatform = { url = "github:apple-oss-distributions/libplatform/2512ffd8bb5c6caff3c8ea83331ab8a0adc820c3"; flake = false; };
    apple-oss-libdispatch = { url = "github:apple-oss-distributions/libdispatch/2361ffb78a76f7ee488cd052eb0bc5c767118bf9"; flake = false; };
    swift-corelibs-dispatch = { url = "github:swiftlang/swift-corelibs-libdispatch/20b4c8b2e168a20a661edf8ce9c2bcc6dc79793b"; flake = false; };
    pli-darwin = { url = "github:ross-shk/pli-llvm/bbcf0269a9b9521aa8b44f2a1b342634a5ccf610"; flake = false; };
    zero-csharp-darwin = { url = "github:OnurGumus/zero-csharp/ed420b6a109d6e2b3c996551ec8283ed3e0a5e52"; flake = false; };
    darwinator = { url = "github:pearOS-bsd/darwinator/540c26b6cac2b3592ee20218afb938ff39cf1806"; flake = false; };
    xnuwin = { url = "github:xnuwin/xnuwin/338a62d9fc5d6d0d139317a98d0e22c1fe617244"; flake = false; };
    rocosmo-darwin = { url = "github:pmarreck/rocosmo/a7e3eb5d1bc79114fc52702868e07bf80147c708"; flake = false; };
    wintosh-darwin = { url = "github:tarekwasfy01/Wintosh/eaeecf1f550a45cf88e936c02ca4501a64f21a9c"; flake = false; };
    dyn-ios = { url = "github:17robots/dyn/e18e7fbe85593031156d1c5852fbc7f4f1edae3b"; flake = false; };
    neverd-ios = { url = "github:NeverSight/NeverD/223fdd0ff1ceefbf9e78064277d04ced2a12eec4"; flake = false; };
    poopterm-tcc = { url = "github:poopware-laboratories/poopterm/b828165735586d3c001e1776923f77351aa26f1a"; flake = false; };
    morpheus = { url = "github:johndpope/morpheus/9915957bd64e0bae8aa44bdad7b3454c84e7b883"; flake = false; };
    gnustep-libobjc2 = { url = "github:gnustep/libobjc2/bc03621032b5515ed4181a1587014ea34e265342"; flake = false; };
    gnustep-base = { url = "github:gnustep/libs-base/079d06c3f997a613c24bfc3276855dda30b9d083"; flake = false; };
    qld = { url = "github:KarpelesLab/qld/5d3b6cb4a5cd34b42acece1c4557bffe17a8509b"; flake = false; };
    sold = { url = "github:bluewhalesystems/sold/59577929295b33e80da9e901f09543b4c4446c11"; flake = false; };
    forged = { url = "github:danielchristiancazares/forged/b24edfd5ed030543a3a5f4ecfe779cf39402a277"; flake = false; };
    cctools-current = { url = "github:tpoechtrager/cctools-port/ef969083aecf77dee1814d6961a06b88af23edef"; flake = false; };
    vinix-ios = { url = "github:vinixorg/vinix/7d9d29514c665f5b0a055d1eb6cf7963fd8808ba"; flake = false; };
    vphone-linux-sdk = { url = "github:YahiaAngelo/vphone-linux/5c4e0ec33c0189ee10d484d965848b3b9d37e39f"; flake = false; };
    librecompat = { url = "github:Torrekie/librecompat/75b7bccb5ded925cb636414e7d650b17b4c4892a"; flake = false; };
    darling-cocotron = { url = "github:darlinghq/darling-cocotron/f255831ac250d6ced32478514d70b93ee92404f7"; flake = false; };
    vibedarling = { url = "github:deepai-org/vibedarling-darling/accee8af7b35e4fd0af6736e5f2f27456d8071d0"; flake = false; };
    noai-darling = { url = "github:NoAiDarling/NoAiDarling/48ba117390330a0af518e0d57b5a6d276e14e84d"; flake = false; };
    rosemary = { url = "github:microlift/rosemary/3135216cf97d7d86a30c0e1ecaef03909677b298"; flake = false; };
    bald.url = "github:kevinheavey/bald/25b04fff5df061dfd91cfb33befba546f7f2c9ac";
    wild = { url = "github:wild-linker/wild/e28d932a5627ba0775ff841761fbc3c1c037bd5d"; flake = false; };
    mold-cpp-historical = { url = "github:rui314/mold/bd584ac05eb58c518cbf0551cfae6ae9c4cd9565"; flake = false; };
    padmint = { url = "github:chrissotraidis/padmint/2b97cc091e591e18c2c853534196490f9013ed2c"; flake = false; };
    nixpkgs2411.url = "github:NixOS/nixpkgs/50ab793786d9de88ee30ec4e4c24fb4236fc2674";
    zld-rexicon = { url = "github:Rexicon226/zld/135c59461846d108fe5d2721ec580d27a55f5cab"; flake = false; };
    zig-yaml-rexicon = { url = "github:kubkon/zig-yaml/beddd5da24de91d430ca7028b00986f7745b13e9"; flake = false; };
    zig-dis-rexicon = { url = "github:kubkon/zig-dis-x86_64/5203b9affc5045e000ae7963d988e155e98e396d"; flake = false; };
    zld-luuk = { url = "github:Luukdegram/zld/1e7260292a71d3e70b96b752b203e09f47e811c6"; flake = false; };
    zig-yaml-luuk = { url = "github:kubkon/zig-yaml/3d3c7ae400243a37c6b422b6cba7173656984897"; flake = false; };
    zig-dis-legacy = { url = "github:kubkon/zig-dis-x86_64/9a467d1b47299966d993d131dcc18d9970979ef2"; flake = false; };
    zelda = { url = "github:ellacrity/zelda/087c50ef30c547c64f568d0e517e4f09f484bedc"; flake = false; };
    zig-yaml-zelda = { url = "github:kubkon/zig-yaml/2b6de6354b7211abd1cf6c9d22d0b23402613e24"; flake = false; };
    zld-moosichu = { url = "git+https://github.com/moosichu/zld.git?rev=ba6b98d15331ba6c2c884db956e4ce628c108986&submodules=1"; flake = false; };
    cproc12 = { url = "github:michaelforney/cproc/6e8426cba04bb95952355e3967b749b47037c7c2"; flake = false; };
    cproc13 = { url = "github:michaelforney/cproc/d1c53ddf56571573a7025324c8dd5c6d547a4d1f"; flake = false; };
    qbe-go = { url = "github:ugurkorkmaz/qbe-go/8f49bfd8adcefb817e670c7c584447e4e1db088c"; flake = false; };
    omarchy = { url = "github:joshuaswarren/omarchy-apple-dev/acc1ece48ca05a67d2e185b0114cce2d060056f4"; flake = false; };
    objc4 = { url = "github:apple-oss-distributions/objc4/fb265098298302243cd7eeaa1f63f0ba7786dd9a"; flake = false; };
    graphics-gd = { url = "github:quaadgras/graphics.gd/ee47783dabebc22945f5586ef4901a92c3aca14e"; flake = false; };
    xenolith = { url = "github:XenolithEngine/xenolith-engine/16f88a394bc751a67557e4ed286169b8dbaf7d97"; flake = false; };
    anyfs = { url = "github:xdqi/anyfs/f54109f43ae42acd1baaa0725c66b72867bbb495"; flake = false; };
    apple-oss-libclosure = { url = "github:apple-oss-distributions/libclosure/b1a77ac277d4e266eaea1562cc34f1da63aeb82f"; flake = false; };
    apple-oss-commoncrypto = { url = "github:apple-oss-distributions/CommonCrypto/d053964973f472248bf908d4425a96908d05514b"; flake = false; };
    apple-oss-cctools-headers = { url = "github:apple-oss-distributions/cctools/7a5450708479bbff61527d5e0c32a3f7b7e4c1d0"; flake = false; };
    apple-oss-dyld-headers = { url = "github:apple-oss-distributions/dyld/d552c40cd1de105f0ec95008e0e0c0972de43456"; flake = false; };
    apple-oss-corefoundation = { url = "github:apple-oss-distributions/CF/dc54c6bb1c1e5e0b9486c1d26dd5bef110b20bf3"; flake = false; };
    swift-corelibs-foundation = { url = "github:swiftlang/swift-corelibs-foundation/edfa17dd3623877a38967ae3edd356942fe4f655"; flake = false; };
    apple-oss-iokituser = { url = "github:apple-oss-distributions/IOKitUser/7f351770710d3b93bcd894244d3824bcf2631afd"; flake = false; };
    xold = { url = "github:sabify/xold/432b4b618a30354acd1347fa5b25d6443801f6e4"; flake = false; };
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
