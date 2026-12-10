# Research catalog derives from the SDK registry; non-repository leads remain separate.
let
  candidates = (import ./sdks.nix).candidates;
in {
  registered = builtins.filter (id: candidates.${id} ? research) (builtins.attrNames candidates);
  leads = {
    zynx = {
      documentation = "https://zynx-lang.org/tooling/sdk";
      scope = "Darwin headers and libSystem stubs, both architectures";
      blocker = "Locate immutable upstream sources/releases and confirm provenance; no execution yet.";
    };
  };
  stages = [ "assembly" "compile" "object" "link" "package" "apple-payload" "runtime" ];
}
