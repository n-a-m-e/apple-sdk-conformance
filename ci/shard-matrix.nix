# Partition by SDK + target, preserving each independent replica in its cohort.
{ rows, maxJobs ? 64, groupKey ? (r: r.sdk + "--" + r.target) }:
let
  keys = builtins.attrNames (builtins.listToAttrs (map (r: { name = groupKey r; value = true; }) rows));
  groups = map (k: builtins.filter (r: groupKey r == k) rows) keys;
  pack = acc: group:
    let current = acc.current; in
    if builtins.length current + builtins.length group <= maxJobs then acc // { current = current ++ group; }
    else { done = acc.done ++ [ current ]; current = group; };
  result = builtins.foldl' pack { done = []; current = []; } groups;
  cohorts = result.done ++ (if result.current == [] then [] else [ result.current ]);
  plans = builtins.genList (i: { shard = i; matrix.include = builtins.elemAt cohorts i; count = builtins.length (builtins.elemAt cohorts i); }) (builtins.length cohorts);
in
assert maxJobs >= 2 && maxJobs <= 256;
assert builtins.all (g: builtins.length g <= maxJobs) groups;
assert builtins.length (builtins.concatLists cohorts) == builtins.length rows;
assert builtins.length plans <= 256;
plans
