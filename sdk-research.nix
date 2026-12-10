# Research catalog derives from the SDK registry; non-repository leads remain separate.
let
  candidates = (import ./sdks.nix).candidates;
in {
  registered = builtins.filter (id: candidates.${id} ? research) (builtins.attrNames candidates);
  leads = {
    c2wasm = {
      documentation = "https://github.com/dominictarr/c2wasm/tree/2451ff1def64fdaf27e818a5eef735ab783a0ed8/darwin/sysroot/include";
      scope = "Musl-like WASM target headers distributed in a Darwin-host directory";
      blocker = "Darwin describes the host, not the target; not an iOS SDK. Component licence provenance unresolved; no CI download.";
    };
    orduuid7 = {
      documentation = "https://github.com/josephcopenhaver/orduuid7/blob/5f025a1efde34b6af5608a8094b588112011bfe0/src/libSystem.tbd";
      scope = "Three-symbol SDK-free libSystem stub";
      blocker = "No explicit repository licence found; record lead only, no CI download.";
    };
    machgate = {
      documentation = "https://github.com/kapabl/machgate/blob/b80f1b91b7baccc34cf488cf50383c4567a6a088/README.md";
      scope = "ARM64 Mach-O runtime and libSystem compatibility layer";
      blocker = "Upstream explicitly says licence not determined and all rights reserved. No source download or execution in CI.";
    };
    ipeddle = {
      documentation = "https://pypi.org/project/ipeddle/";
      scope = "Linux Swift iOS build orchestration";
      blocker = "Requires separately downloaded official Apple SDK. Not an independent SDK candidate.";
    };
    nixos-darwin-stubs = {
      documentation = "https://github.com/NixOS/darwin-stubs/blob/d3df483ed81e6bea42aff9dcd04a1bc2c440f805/README.md";
      scope = "Historical detached Darwin linker stubs";
      blocker = "Upstream generation starts from a macOS SDK. Do not execute or count as independent until original inputs are established.";
    };
    zan-lang = {
      documentation = "https://github.com/joyspinch/zan-lang";
      scope = "iOS toolchain libSystem stub";
      blocker = "Large Apple-style multi-document TBD with reexports; independent source lineage not established. No CI download.";
    };
    compis = {
      documentation = "https://github.com/rsms/compis/blob/6e9921abfd5eb2836e54689de0a0386a57689d64/lib/README.md";
      scope = "Bundled Darwin C headers and library stubs";
      blocker = "Upstream explicitly imports official Apple SDKs; not independent and excluded from open SDK jobs.";
    };
    llvmbox = {
      documentation = "https://github.com/rsms/llvmbox/blob/45b9a5a62f556bf8ec92899c18091109a14bbe2d/sysroots/README.md";
      scope = "Bundled Darwin sysroots";
      blocker = "Upstream explicitly copies TBDs from Apple SDKs; excluded from open SDK jobs.";
    };
    iphone-dev-historical = {
      documentation = "https://wikee.iphone-dev.com/howto:leopard_tool_chain_in_developer";
      scope = "Historical independent iPhone development headers";
      blocker = "Locate and pin archive with verified license; original toolchain depended on device or Apple SDK libraries, so header-only audit at most.";
    };
    cider = {
      documentation = "https://tangled.org/overby.me/cider";
      scope = "Darling fork with Nix SDK output and Buck2 assembly; same SDK family.";
      blocker = "Current upstream explicitly uses Nixpkgs official apple-sdk headers and stubs; exclude that build path. Pinned open runtime components may be studied separately.";
      evidence = "https://tangled.org/overby.me/cider/blob/51d2b3c1827c817f8b34fa09b40c2250d061a1f3/PLAN.md";
    };
    iron = {
      documentation = "https://www.ironlang.dev/docs/";
      scope = "Pre-existing freestanding runtime link stubs for Darwin.";
      blocker = "Verify source location, license and stub provenance; linker-only.";
    };
    buoy = {
      documentation = "https://www.stretchedout.com/buoy/releases/";
      scope = "Bundled Darwin libSystem stubs.";
      blocker = "Public source and redistribution rights not established; no download or execution.";
    };
    vertex = {
      documentation = "https://pkg.go.dev/github.com/vertex-language/vcc/sysroot";
      scope = "Darwin sysroot and Mach-O linker research.";
      blocker = "GitHub repository not accessible; no pinned inputs.";
    };
    unpins-tcc = {
      documentation = "https://github.com/unpins/tcc/blob/9eeb8dbe262395b93706a883e6d6481ea416afc2/multi.nix";
      scope = "Alternative compiler, NOT an independent SDK.";
      blocker = "Inspected Nix derivation embeds proprietary Nixpkgs apple-sdk headers and stubs. Excluded from open SDK testing.";
    };
    zynx = {
      documentation = "https://zynx-lang.org/tooling/sdk";
      scope = "Darwin headers and libSystem stubs, both architectures";
      blocker = "Locate immutable upstream sources/releases and confirm provenance; no execution yet.";
    };
  };
  stages = [ "assembly" "compile" "object" "link" "package" "apple-payload" "runtime" ];
}
