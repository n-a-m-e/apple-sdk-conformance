# Central Git revision lock; release-archive content hashes live in sdks.nix.
{
  nixpkgs = "github:NixOS/nixpkgs/300bae71132bafa9129482de1f63f66e7dd22543";
  handmade = "github:tommylau-exe/handmade-ios/b2d74e0841616519748ac29b13c789d5aaa94e10";
  mold = "github:rui314/mold-macho/03ee61e0954d031cea5deab3159e328b37626a98";
  llvmReleases = { "18" = "18.1.8"; "19" = "19.1.7"; "20" = "20.1.8"; "21" = "21.1.8"; "22" = "22.1.8"; "23" = "23.1.5"; };
  cctools = {
    current = "github:tpoechtrager/cctools-port/ef969083aecf77dee1814d6961a06b88af23edef";
    classic = "github:tpoechtrager/cctools-port/c6fff8497ce090bd74dd1fdf71d59c02593223c9";
    tapi = "github:tpoechtrager/apple-libtapi/2a5705470a92691520fa2ff589482ea6c4039740";
    dispatch = "github:tpoechtrager/apple-libdispatch/75d416fbffb9ef05e94559d193917ffb007c6f0d";
  };
}
