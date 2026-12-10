# Conservative report-only eligibility gate. It cannot accept a diagnostic
# relink, an aligned stub, a shared object, a different target, or absent proof.
# The current clean cohort is a lower bound on the required work, not the
# entire SDK universe. Full progression requires a separate full-suite gate.
{ qualified ? [], fullSuiteQualified ? false, completedReferences ? [] }:
let
  assembly = import ./assembly-plan.nix;
  families = [
    { family = "retarget"; prefix = "retarget"; }
    { family = "research"; prefix = "research"; }
    { family = "minimal"; prefix = "linux-minimal"; }
  ];
  required = builtins.concatLists (map (f:
    map (r: { id = f.prefix + "-" + r.sdk + "--" + r.target; inherit (r) sdk target; family = f.family; })
      (builtins.filter (r: r.replica == 1 && r.target != "none") ((assembly { family = f.family; scope = "classic-clean"; }).matrix.include))
  ) families);
  blocked = builtins.filter (r: !(builtins.elem r.id qualified)) required;
  order = (import ../minimal-references.nix).order;
  remaining = builtins.filter (id: !(builtins.elem id completedReferences)) order;
  eligible = blocked == [] && fullSuiteQualified;
in {
  inherit required blocked eligible;
  counts = { required = builtins.length required; blocked = builtins.length blocked; };
  next = if eligible && remaining != [] then builtins.head remaining else null;
  status = if eligible then "eligible-for-review" else "handmade-c-gate-not-qualified";
  scope = "report-only; no application compilation scheduled; full-suite proof required";
}
