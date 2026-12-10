# Partition by SDK + target, preserving each independent replica in its cohort.
{ rows, maxJobs ? 64, groupKey ? (r: r.sdk + "--" + r.target), weights ? {} }:
let
  keys = builtins.attrNames (builtins.listToAttrs (map (r: { name = groupKey r; value = true; }) rows));
  groups = map (k: builtins.filter (r: groupKey r == k) rows) keys;
  pack = acc: group:
    let current = acc.current; in
    if builtins.length current + builtins.length group <= maxJobs then acc // { current = current ++ group; }
    else { done = acc.done ++ [ current ]; current = group; };
  result = builtins.foldl' pack { done = []; current = []; } groups;
  sequential = result.done ++ (if result.current == [] then [] else [ result.current ]);
  # Largest estimated duration first, place into least-loaded eligible shard.
  # Keep complete replica groups; unknown timing gets a conservative default.
  cost = g: builtins.length g * (weights.${groupKey (builtins.head g)} or 300);
  sorted = builtins.sort (a: b: if cost a == cost b then groupKey (builtins.head a) < groupKey (builtins.head b) else cost a > cost b) groups;
  empty = builtins.genList (_: { rows = []; seconds = 0; }) (builtins.length sequential);
  put = bins: g:
    let
      indexes = builtins.genList (i: i) (builtins.length bins);
      eligible = builtins.filter (i: builtins.length (builtins.elemAt bins i).rows + builtins.length g <= maxJobs) indexes;
      byLoad = builtins.sort (a: b: let x = (builtins.elemAt bins a).seconds; y = (builtins.elemAt bins b).seconds; in if x == y then a < b else x < y) eligible;
      chosen = if byLoad == [] then null else builtins.head byLoad;
    in if chosen == null then bins ++ [{ rows = g; seconds = cost g; }]
       else builtins.genList (i: let b = builtins.elemAt bins i; in if i == chosen then { rows = b.rows ++ g; seconds = b.seconds + cost g; } else b) (builtins.length bins);
  balanced = map (b: b.rows) (builtins.filter (b: b.rows != []) (builtins.foldl' put empty sorted));
  cohorts = if weights == {} then sequential else balanced;
  plans = builtins.genList (i: { shard = i; matrix.include = builtins.elemAt cohorts i; count = builtins.length (builtins.elemAt cohorts i); }) (builtins.length cohorts);
in
assert builtins.all (v: builtins.isInt v && v > 0) (builtins.attrValues weights);
assert maxJobs >= 2 && maxJobs <= 256;
assert builtins.all (g: builtins.length g <= maxJobs) groups;
assert builtins.length (builtins.concatLists cohorts) == builtins.length rows;
assert builtins.length plans <= 256;
plans
