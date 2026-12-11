#!/usr/bin/env bash
# Callable pure configuration checks, independent of GitHub Actions.
set -euo pipefail
mkdir -p plans

printf '%s\n' "Verify common compiler version selector and focused relink syntax"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/llvm-versions.nix {}' | jq -e '.==["17","18","19","20","21","22","23"]'
nix eval --impure --json --expr 'import ./ci/llvm-versions.nix { scope = "23"; }' | jq -e '.==["23"]'
bash -n scripts/handmade-llvm-classic-relink.sh

printf '%s\n' "Validate shared LLVM version matrix and exact closure selection"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/minidarwin-linker-plan.nix {}' > plans/minidarwin-full.json
jq -e '.packageCount==7 and (.matrix.include|length)==14 and (.compare.include|length)==7 and all(.matrix.include[]; .sourceRun=="")' plans/minidarwin-full.json
nix eval --impure --json --expr 'import ./ci/minidarwin-linker-plan.nix { scope = "23"; reuseQualified = true; }' > plans/minidarwin-reuse.json
jq -e '.packageCount==0 and (.matrix.include|length)==2 and all(.matrix.include[]; .sourceRun=="48647878558" and .key=="llvm23-layout")' plans/minidarwin-reuse.json

printf '%s\n' "Check bounded automatic smoke routing"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/execution-profiles.nix { changedPaths = [ ".github/actions/publish-sdk-evidence/action.yml" ]; }' > plans/automatic-smoke.json
jq -e '(.automatic|map(.family))==["research","retarget","minimal"] and ([.automatic[].jobs]|add)<=16' plans/automatic-smoke.json
nix eval --impure --json --expr 'import ./ci/execution-profiles.nix { changedPaths = [ "sdks.nix" ".github/actions/publish-sdk-evidence/action.yml" ]; }' | jq -e '.automatic==[{family:"retarget",scope:"scalino-arm",jobs:2}]'
nix eval --impure --json --expr 'import ./ci/execution-profiles.nix { changedPaths = [ "handmade-c-research.nix" "minimal-build-profiles.nix" "minimal-linux-matrix.nix" ]; }' | jq -e '(.automatic|map({family,scope}))==[{family:"research",scope:"zig-history"},{family:"retarget",scope:"scalino-arm"},{family:"minimal",scope:"isim-device"}] and ([.automatic[].jobs]|add)<=16'
nix eval --impure --json --expr 'import ./ci/execution-profiles.nix { changedPaths = [ "minimal-linux-matrix.nix" ]; }' | jq -e '.automatic==[{family:"minimal",scope:"isim-device",jobs:2}]'
nix eval --impure --json --expr 'import ./ci/execution-profiles.nix { changedPaths = [ "ci/qualification-runs.nix" ]; }' | jq -e '.automatic==[]'

printf '%s\n' "Verify expanded qualified host transport registry"
set -euo pipefail
for version in 18 22; do
  SCOPE="$version" nix eval --impure --json --expr 'import ./ci/minidarwin-linker-plan.nix { scope = builtins.getEnv "SCOPE"; reuseQualified = true; }' | jq -e '.packageCount==0 and (.matrix.include|length)==2 and all(.matrix.include[]; .sourceRun=="48675276140")'
done
nix eval --json --file ci/qualified-host-closures.nix | jq -e '.["cctools-current"].cacheRun=="48675276140" and .["cctools-current"].diagnostic=="48666103085"'

printf '%s\n' "Verify expired LLVM package selects one exact rebuild and two replicas"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/minidarwin-linker-plan.nix { scope = "23"; reuseQualified = true; unavailableKeys = [ "llvm23-layout" ]; }' | jq -e '.packageCount==1 and (.matrix.include|length)==2 and all(.matrix.include[]; .sourceRun=="" and .key=="llvm23-layout")'

printf '%s\n' "Verify declarative classic adoption case list"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/classic-adoption.nix {}' | jq -e '(.matrix.include|length)==3 and ([.matrix.include[]|select(.mode=="exact")|.expected]|add)==10 and all(.matrix.include[]; .verifiedRun!=null)'
nix eval --impure --json --expr 'import ./ci/classic-adoption.nix { scope = "isim-device"; }' | jq -e '(.matrix.include|length)==1 and .matrix.include[0].verifiedRun==null and .matrix.include[0].mode=="all-rows"'

printf '%s\n' "Verify changed derivations map to bounded existing test scopes"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/derivation-selection.nix { comparison = { complete = true; changes = [{ id = "sdk.ravynos"; state = "changed"; } { id = "host.llvm23-layout"; state = "unchanged"; }]; }; }' | jq -e '.complete and .retainExistingSelection and .recommended==[{family:"retarget",scope:"ravynos-recovery"}]'
nix eval --impure --json --expr 'import ./ci/derivation-selection.nix { comparison = { complete = false; changes = [{ id = "sdk.ravynos"; state = "unresolved"; }]; }; }' | jq -e '(.complete|not) and .retainExistingSelection and .recommended==[]'

printf '%s\n' "Validate additive dependency-aware dispatch and conservative fallback"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/merge-affected-selection.nix { existing = [{ family = "research"; scope = "zig-history"; jobs = 8; }]; recommendation = { complete = true; recommended = [{ family = "retarget"; scope = "ravynos-recovery"; } { family = "minimal"; scope = "isim-device"; reviewOnly = true; }]; }; }' > plans/affected-dispatch.json
jq -e '(.selected|length)==2 and (.added|length)==1 and .selected[1].scope=="ravynos-recovery" and .selected[1].jobs==2 and .deferred[0].reason=="review-or-non-assembly" and .retainedExisting' plans/affected-dispatch.json
nix eval --impure --json --expr 'import ./ci/merge-affected-selection.nix { existing = [{ family = "research"; scope = "zig-history"; jobs = 8; }]; recommendation = { complete = false; recommended = [{ family = "retarget"; scope = "ravynos-recovery"; }]; }; }' | jq -e '(.selected|length)==1 and .added==[] and .retainedExisting'

printf '%s\n' "Validate research adapter dispatch and ordering"
set -euo pipefail
test "$(MODE=bitten-sdk bash scripts/research/run-adapter.sh --plan)" = "$(printf '%s\n' scripts/research/probe-headers.sh scripts/research/assemble-bitten.sh scripts/research/link-stubs.sh)"
test "$(MODE=zig-sdk bash scripts/research/run-adapter.sh --plan)" = "$(printf '%s\n' scripts/research/assemble-and-probe-headers.sh scripts/research/link-stubs.sh)"

# Dependency-selected linker scopes preserve both independent replicas and the job budget.
nix eval --impure --json --expr 'let recommend = import ./ci/derivation-selection.nix { comparison = { complete = true; changes = [{ id = "host.llvm22-layout"; state = "changed"; }]; }; }; in import ./ci/merge-affected-selection.nix { existing = [{ family = "research"; scope = "zig-history"; jobs = 8; }]; recommendation = recommend; }' | jq -e '.selected[1]=={family:"linker",scope:"llvm22-layout",jobs:4} and (.deferred|length)==0'
nix eval --impure --json --expr 'let p = import ./ci/alternative-plan.nix { scope = "llvm22-layout"; }; in { inherit (p) matrix packageCount; }' | jq -e '.packageCount==1 and (.matrix.include|length)==4 and all(.matrix.include[]; .tool.id=="llvm22-modern-layout")'
nix eval --impure --json --expr 'import ./ci/merge-affected-selection.nix { maxJobs = 10; existing = [{family="research";scope="zig-history";jobs=8;}]; recommendation = { complete=true; recommended=[{family="linker";scope="llvm22-layout";}]; }; }' | jq -e '(.selected|length)==1 and .deferred[0].reason=="job-budget"'

# Capability-selected execution must match the existing declarative report and preserve replicas.
nix eval --impure --json --expr 'let p = import ./ci/assembly-plan.nix { family = "research"; scope = "stage-link"; allowSharding = true; }; q = import ./ci/sdk-capability-plan.nix { family = "research"; requiredStages = [ "link" ]; }; in { rows = p.matrix.include; selected = builtins.filter (r: r.selected) q.lanes; }' | jq -e '(.rows|length)>0 and (([.rows[]|[.sdk,.target]]|unique|sort)==([.selected[]|[.sdk,.target]]|unique|sort)) and all(.rows[]; .target!="none") and ((.rows|length)==2*(.selected|length))'
nix eval --impure --json --expr 'import ./ci/assembly-plan.nix { family = "minimal"; scope = "stage-link"; }' | jq -e '.order==["handmade-c"] and all(.matrix.include[]; .scope!="compile-only" and .scope!="experimental-device-c-only")'
