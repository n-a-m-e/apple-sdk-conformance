# Versioned qualification contracts, not compatibility results.
let
  frozen = builtins.fromJSON (builtins.readFile ../tests/qualification/contracts.json);
  rows = builtins.fromJSON (builtins.readFile ../tests/qualification/required-rows.json);
  modern = import ./modern-variant-sources.nix;
  ids = map (r: r.group) rows;
  contracts = builtins.listToAttrs (map (r: {
    name = r.group;
    value = r.contract // { requiredRows = builtins.length r.requiredRows; };
  }) rows);
in
assert builtins.sort builtins.lessThan ids == builtins.attrNames frozen.groups;
assert builtins.all (r: r.contract == frozen.groups.${r.group} && builtins.length r.requiredRows == r.contract.count) rows;
{
  schemaVersion = 1;
  profiles = {
    classic-regression = { scope = "historical replay"; groups = builtins.filter (id: !(builtins.elem id [ "full-clean-classic" "focused-clean-classic" ])) ids; nativeModernQualification = false; };
    classic-fresh = { scope = "fresh candidate objects"; groups = [ "full-clean-classic" ]; nativeModernQualification = false; };
    modern-diagnostics = { scope = "historical diagnostic coverage"; sources = map (r: r.id) modern; nativeModernQualification = false; };
    modern-strict = { scope = "original SDK inputs, independent complete payloads, native reference"; required = (import ./capability-plan.nix {}).required; fullSuiteProofRequired = true; };
  };
  inherit contracts;
  qualification = false;
}
