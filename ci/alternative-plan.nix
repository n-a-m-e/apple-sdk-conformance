# Declarative experiment selection. Keep SDK/target/linker definitions upstream
# in the existing registries; the workflow only executes the selected plan.
{ scope ? "simulator-alignment", focus ? [] }:
let
  registry = import ../handmade-c-alternative-linkers.nix;
  isBinder = t: t.skipOpportunisticBinder or false;
  isSimulator = t: t.simulatorOnly or false;
  isCombined = t: t.combinedSimulator or false;
  isAligned = t: t.alignX86Stubs or false;
  scopes = {
    all = { select = _: true; };
    focused = { select = _: true; };
    repair = { select = t: builtins.elem t.id [ "sold" "forged" ]; };
    modern-multi = { select = t: t.kind == "patched-lld" && !(isBinder t) && !(isSimulator t); };
    new = { select = t: builtins.elem t.id registry.newIds; };
    tinygo = { select = t: t.id == "llvm23-modern-layout"; sdkFilter = "tinygo-macos"; };
    binder = { select = t: isBinder t && !(isCombined t) && !(t.modernHeaderReservation or false); };
    simulator-padding = { select = t: isSimulator t && !(isCombined t); sdkFilter = "minidarwin"; };
    simulator-combined = { select = t: isCombined t && !(isAligned t); };
    simulator-alignment = { select = t: isAligned t && !(t.modernHeaderReservation or false); };
    modern-reservation = { select = t: t.modernHeaderReservation or false; };
  } // builtins.listToAttrs (map (version: {
    name = "llvm" + version + "-layout";
    value = { select = t: t.id == "llvm" + version + "-modern-layout"; };
  }) (import ./llvm-versions.nix {}));
  selected = scopes.${scope} or (throw "Unknown linker experiment scope: " + scope);
  lane = r: r.tool.id + "--" + r.target;
  matrix.include = builtins.filter (r: selected.select r.tool && (scope != "focused" || builtins.elem (lane r) focus)) registry.matrix.include;
  packageRows = map (r: { key = (import ./patched-llvm.nix { tool = r.tool; }).key; inherit (r) tool; }) (builtins.filter (r: r.tool.kind == "patched-lld") matrix.include);
  packages = builtins.attrValues (builtins.listToAttrs (map (r: { name = r.key; value = r; }) packageRows));
  # Keep an inexpensive sentinel for non-LLVM-only scopes (no empty matrix).
  packageMatrix.include = if packages == [] then [ { key = "none"; } ] else packages;
  compare.include = map (r: r // { targets = if scope == "focused" then builtins.concatStringsSep " " (builtins.attrNames (builtins.listToAttrs (map (b: { name = b.target; value = true; }) (builtins.filter (b: b.tool.id == r.tool.id) matrix.include)))) else ""; })
    (builtins.filter (r: selected.select r.tool && builtins.any (b: b.tool.id == r.tool.id) matrix.include) registry.comparisonMatrix.include);
  ids = map (r: r.tool.id) compare.include;
  jobKeys = map (r: r.tool.id + "--" + r.target + "--" + toString r.replica) matrix.include;
  unique = xs: builtins.length xs == builtins.length (builtins.attrNames (builtins.listToAttrs (map (x: { name = x; value = true; }) xs)));
in
assert (scope == "focused") == (focus != []);
assert builtins.all (k: builtins.any (r: lane r == k) matrix.include) focus;
assert matrix.include != [];
assert compare.include != [];
assert unique ids && unique jobKeys;
assert builtins.length matrix.include <= 256;
assert builtins.length compare.include <= 256;
assert builtins.all (r: builtins.elem r.tool.id ids) matrix.include;
assert builtins.all (r: builtins.length (builtins.filter (b: b.tool.id == r.tool.id && b.target == r.target) matrix.include) == 2) matrix.include;
{
  inherit scope matrix compare packageMatrix;
  packageCount = builtins.length packages;
  sdkFilter = selected.sdkFilter or "";
  scopes = builtins.filter (s: s != "focused") (builtins.attrNames scopes);
  counts = { builds = builtins.length matrix.include; comparisons = builtins.length compare.include; };
}
