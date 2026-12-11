#!/usr/bin/env bash
# Evaluate previous/current definitions; never build a candidate application.
set -euo pipefail
before=$1
mkdir -p inventory/derivations
out="$PWD/inventory/derivations"
roots_dir=$(mktemp -d)
trap 'rm -rf "$roots_dir"' EXIT
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
evaluate() {
  local tree=$1 name=$2
  if [ ! -f "$tree/ci/derivation-inventory.nix" ]; then
    echo '[]' > "$out/$name.json"
    printf 'inventory-not-present\n' > "$out/$name.status"
    return
  fi
  mkdir -p "$roots_dir/$name"
  if (cd "$tree"; nix run "$nixpkgs#nix-eval-jobs" -- --impure --force-recurse --workers 2 --show-input-drvs --gc-roots-dir "$roots_dir/$name" ci/derivation-inventory.nix) > "$out/$name.jsonl" 2> "$out/$name.log"; then
    jq -s 'sort_by(.attr)' "$out/$name.jsonl" > "$out/$name.json"
    if jq -e 'length>0 and all(.[]; (.drvPath|type)=="string" and (.error==null))' "$out/$name.json" >/dev/null; then
      echo evaluated > "$out/$name.status"
      return
    fi
  fi
  echo evaluation-failed > "$out/$name.status"
  tail -n 20 "$out/$name.log" >&2
  jq -c 'select(.error!=null) | {attr,error}' "$out/$name.jsonl" >&2 || true
  test -f "$out/$name.json" || echo '[]' > "$out/$name.json"
}
evaluate "$PWD" current
if [[ "$before" =~ ^[0-9a-f]{40}$ ]] && git cat-file -e "$before^{commit}" 2>/dev/null; then
  tree=$(mktemp -d)
  git worktree add --detach "$tree" "$before"
  trap 'git worktree remove --force "$tree"; rm -rf "$roots_dir"' EXIT
  evaluate "$tree" previous
else
  echo '[]' > "$out/previous.json"
  echo no-baseline > "$out/previous.status"
fi
jq -n --slurpfile previous "$out/previous.json" --slurpfile current "$out/current.json" --rawfile ps "$out/previous.status" --rawfile cs "$out/current.status" '
  ($previous[0] | map({key:.attr,value:.drvPath}) | from_entries) as $p |
  ($current[0] | map({key:.attr,value:.drvPath}) | from_entries) as $c |
  {mode:"report-only", complete:($ps=="evaluated\n" and $cs=="evaluated\n"),
   changes: [ (($p+$c)|keys[]) as $k | {id:$k, previous:$p[$k], current:$c[$k],
     state:(if $ps!="evaluated\n" or $cs!="evaluated\n" then "unresolved" elif $p[$k]==null then "added" elif $c[$k]==null then "removed" elif $p[$k]==$c[$k] then "unchanged" else "changed" end)} ]}' > "$out/changes.json"
jq '{complete, counts:(.changes|group_by(.state)|map({key:.[0].state,value:length})|from_entries)}' "$out/changes.json"

COMPARISON="$out/changes.json" nix eval --impure --json --expr 'import ./ci/derivation-selection.nix { comparison = builtins.fromJSON (builtins.readFile (builtins.getEnv "COMPARISON")); }' > "$out/recommended-tests.json"
jq '{mode,complete,recommended,retainExistingSelection}' "$out/recommended-tests.json"

# Inspect the actual recursive derivation edges. No build or scheduling decision.
nix eval --json --file ci/dependency-consumers.nix > "$out/dependency-consumers.json"
for revision in previous current; do
  if [ "$(cat "$out/$revision.status")" = evaluated ]; then
    mapfile -t roots < <(jq -r --slurpfile consumers "$out/dependency-consumers.json" '.[] | select(.attr as $attr | any($consumers[0][]; .root==$attr)) | .drvPath' "$out/$revision.json")
    if [ "${#roots[@]}" -gt 0 ] && nix derivation show --recursive "${roots[@]}" > "$out/$revision-graph.raw.json" 2> "$out/$revision-graph.log"; then
      : # Raw graph is validated by the version-aware Python parser.
    fi
  fi
done
python3 scripts/report-derivation-dependencies.py "$out" > "$out/dependency-selection.json"
jq '{complete,reason,affected:[.consumers[]|select(.affected)]}' "$out/dependency-selection.json"

# Add graph-derived recommendations only when both inventories are complete.
# Retain the existing path-based selection and ordering in every case.
jq --slurpfile graph "$out/dependency-selection.json" '
  if .complete and $graph[0].complete then
    reduce ($graph[0].consumers[] | select(.affected) | {family,scope}) as $r
      (. ; if any(.recommended[]; .family==$r.family and .scope==$r.scope) then . else .recommended += [$r] end)
  else . end
' "$out/recommended-tests.json" > "$out/recommended-with-graph.json"
mv "$out/recommended-with-graph.json" "$out/recommended-tests.json"
