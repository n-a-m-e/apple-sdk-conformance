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
  minimal = import ../minimal-references.nix;
  incremental = import ../incremental-references.nix;
  # Only runnable declared variants, never unaudited research candidates.
  order = minimal.order ++ incremental.order;
  parents = {
    handmade-c = [];
    bazel-minimal = [ "handmade-c" ];
    handmade-uikit = [ "bazel-minimal" ];
  } // builtins.mapAttrs (_: v: [ v.parent ]) incremental.variants;
  eligible = blocked == [] && fullSuiteQualified;
  # A downstream completion is credited only when its parent is credited.
  # Fold in topological order; an asserted root is never sufficient by itself.
  accepted = builtins.foldl' (done: id:
    if (id == "handmade-c" && eligible) ||
       (id != "handmade-c" && builtins.elem id completedReferences && builtins.all (p: builtins.elem p done) parents.${id})
    then done ++ [ id ] else done
  ) [] order;
  candidates = builtins.filter (id: !(builtins.elem id accepted) && builtins.all (p: builtins.elem p accepted) parents.${id}) order;
  ready = if eligible then candidates else [];
  progression = map (id: {
    inherit id;
    parents = parents.${id};
    status = if builtins.elem id accepted then "qualified"
      else if builtins.elem id ready then "eligible-for-review"
      else if id == "handmade-c" then "qualification-required"
      else "parent-not-qualified";
  }) order;
  topology = builtins.foldl' (done: id:
    assert builtins.all (p: builtins.elem p done) parents.${id};
    done ++ [ id ]) [] order;

in
assert builtins.length topology == builtins.length order;
{
  inherit required blocked eligible progression ready accepted;
  ignoredCompletions = builtins.filter (id: !(builtins.elem id accepted)) completedReferences;
  counts = { required = builtins.length required; blocked = builtins.length blocked; };
  next = if ready != [] then builtins.head ready else null;
  status = if eligible then "eligible-for-review" else "handmade-c-gate-not-qualified";
  scope = "report-only; no application compilation scheduled; full-suite proof required";
}
