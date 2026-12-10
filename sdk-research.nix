# Research catalog derives from the SDK registry; non-repository leads remain separate.
let
  candidates = (import ./sdks.nix).candidates;
in {
  registered = builtins.filter (id: candidates.${id} ? research) (builtins.attrNames candidates);
  leads = {
    cider = {
      documentation = "https://tangled.org/overby.me/cider";
      scope = "Darling fork with Nix SDK output and Buck2 assembly; same SDK family.";
      blocker = "Pin upstream revision and audit SDK derivation; do not use proprietary apple-sdk inputs.";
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
