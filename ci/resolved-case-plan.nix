# A complete resolved plan can be reproduced from the exact source revision.
{ selections, sourceCommit, selectionMode }:
let
  catalogue = import ./case-manifest.nix;
  selected = (import ./selected-case-manifest.nix { inherit selections; }).cases;
  byId = builtins.listToAttrs (map (c: { name = c.id; value = c; }) selected);
  holds = import ./retry-holds.nix;
  selectedFamilies = map (r: r.family) selections;
  caseFor = c:
    let
      chosen = builtins.hasAttr c.id byId;
      hold = builtins.filter (h: h.active && h.family == c.family && h.lane == c.subject + "--" + c.target) holds;
      chosenSelection = if chosen then builtins.head (builtins.filter (r: r.family == c.family) selections) else {};
      reason = if chosen && (chosenSelection.role or "") == "prerequisite" then "selected-clean-link-prerequisite"
        else if chosen then "selected-" + selectionMode
        else if selectionMode == "report-only" then "report-only"
        else if !(builtins.elem c.family selectedFamilies) then "family-not-selected"
        else "scope-or-lane-filter";
    in (if chosen then byId.${c.id} else c) // {
      selection = if chosen then "selected" else "excluded";
      selectionReason = reason;
      activeRetryHolds = hold;
    };
  contract = {
    schemaVersion = 1;
    inherit sourceCommit selectionMode selections;
    cases = map caseFor catalogue.cases;
    selectedCount = builtins.length selected;
    excludedCount = catalogue.total - builtins.length selected;
    qualification = false;
  };
in
assert builtins.elem selectionMode [ "report-only" "automatic" "explicit" ];
assert selectionMode != "report-only" || selections == [];
assert builtins.match "[0-9a-f]{40}" sourceCommit != null;
contract // { planSha256 = builtins.hashString "sha256" (builtins.toJSON contract); }
