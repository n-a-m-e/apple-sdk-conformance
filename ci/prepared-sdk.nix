# Uniform interface to the existing, independently verified public SDK
# preparation derivations. Never contains a reference object or app output.
{ sdk, arch ? "x86_64" }:
let
  registry = import ../sdks.nix;
  isMini = sdk == "minidarwin";
  candidate = registry.candidates.minidarwin;
  base = if isMini then import ./minidarwin-sdk.nix { inherit arch; }
    else import ./release-sdk.nix { inherit sdk; };
  metadata = if isMini then {
    repo = candidate.releaseRepository;
    tag = candidate.release;
    inherit (candidate.releaseAssets.${arch}) name sha256;
    parityRun = "48651788993";
  } else base.definition // { parityRun = "48653376059"; };
in
assert builtins.elem sdk [ "minidarwin" "ravynos" "isim" "touchhle" ];
assert if isMini then builtins.elem arch [ "arm64" "x86_64" ] else arch == "x86_64";
{ inherit (base) archive original; inherit metadata; } //
  (if isMini then { inherit (base) retargeted; } else {})
