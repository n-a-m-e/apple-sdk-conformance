# Existing probe rows, projected into one executor matrix.
{ family ? "all", additionalScope ? "all" }:
let
  r = import ../sdks.nix;
  sdk = map (row: row // { family = "sdk"; scope = "sdk-probe"; artifact = "sdk-probe-" + row.sdk + "-" + toString row.replica; }) r.probeMatrix.include;
  additional = map (row: row // { family = "additional"; artifact = "additional-" + row.sdk + "-" + toString row.replica; }) (builtins.filter (row: additionalScope == "all" || row.sdk == "osxcross-open") r.additionalMatrix.include);
  rows = (if family == "additional" then [] else sdk) ++ (if family == "sdk" then [] else additional);
  families = builtins.attrNames (builtins.groupBy (row: row.family) rows);
  resources = (import ../tool-probes.nix).resourceMatrix;
  resourceRows = map (row: row // { family = "resource"; artifact = "resources-" + row.tool + "-" + toString row.replica; }) resources.include;
in
assert builtins.elem family [ "all" "sdk" "additional" ];
assert builtins.elem additionalScope [ "all" "unresolved" ];
{ resourceMatrix.include = resourceRows; matrix.include = rows; compare.include = map (f: { family = f; pattern = if f == "sdk" then "sdk-probe-*" else "additional-*"; }) families; qualification = false; }
