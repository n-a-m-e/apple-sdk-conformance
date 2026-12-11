#!/usr/bin/env bash
# Original workflow commands; preserve independent step environment and exit status.
set -e
case "${1:?adapter step required}" in
upstream-lit)
bash -n scripts/run-upstream-macho-lit.sh
python3 -m py_compile tests/upstream-macho/lit.cfg.py
jq -e '(.commit|test("^[a-f0-9]{40}$")) and (.tests|length)==4' ci/upstream-macho-tests.json
;;
derivation-syntax)
bash -n scripts/compare-derivation-inventory.sh
nix-instantiate --parse ci/derivation-inventory.nix >/dev/null
;;
retry-contract)
set -euo pipefail
nix eval --impure --json --expr 'let select = scope: (import ./ci/selected-case-manifest.nix { selections = [{ family = "minimal"; inherit scope; laneKeys = ["isim--x86_64-apple-ios17.0-simulator"]; }]; }).cases; in { narrow = select "handmade-c"; full = select "all"; }' > plans/scope-contract.json
jq -e '(.narrow|length)==2 and (.full|length)==2 and all(.narrow[]; .scope=="handmade-c" and .applicationOrder==["handmade-c"]) and (.narrow[0].id==.full[0].id) and (.narrow[0].executionSha256!=.full[0].executionSha256)' plans/scope-contract.json
;;
catalogue)
set -euo pipefail
nix eval --impure --json --file ci/case-manifest.nix > plans/case-manifest.json
jq -e '.total==(.cases|length) and .total==([.counts[].jobs]|add) and ([.cases[].id]|unique|length)==.total and all(.cases[]; .definitionSha256|test("^[0-9a-f]{64}$")) and ([.cases[]|select(.scope=="isim-device")]|length)==2' plans/case-manifest.json
jq '{total,cohorts,counts}' plans/case-manifest.json
;;
dashboard)
set -euo pipefail
nix eval --json --file ci/dashboard-sources.nix sources > plans/dashboard-sources.json
nix eval --impure --json --expr '(import ./ci/capability-plan.nix) {}' > plans/capability-plan.json
jq -e '.eligible==false and .next==null and .counts.blocked==.counts.required and .counts.required>0' plans/capability-plan.json
jq -e 'length>0 and ((map(.id)|unique|length)==length) and all(.[]; (.id|test("^[a-z0-9-]+$")) and (.run|test("^[0-9]+$")) and (.artifact|length>0) and (.schema|length>0))' plans/dashboard-sources.json
nix eval --json --file application-matrix.nix rows > plans/application-coverage.json
jq -e 'length>0 and all(.[]; (.status|type)=="string" and (.reason|type)=="string")' plans/application-coverage.json
;;
linker-retries)
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/alternative-plan.nix { scope = "focused"; focus = [ "llvm23-modern-layout--arm64-apple-ios17.0" ]; }' > plans/focused-linker.json
jq -e '.counts.builds==2 and .packageCount==1 and .compare.include[0].targets=="arm64-apple-ios17.0"' plans/focused-linker.json
python3 -m py_compile scripts/plan-historical-retries.py
;;
retry-hold)
nix eval --json --file ci/retry-holds.nix > plans/retry-holds.json
jq -e 'length==1 and .[0].active and (.[0].jobs|length)==2' plans/retry-holds.json
python3 -m py_compile scripts/plan-assembly-retries.py scripts/assemble-padmint-sdk.py
;;
release-sdk)
bash -n scripts/resolve-release-sdk.sh
set -euo pipefail
nix eval --json --file ci/release-sdk-sources.nix > plans/release-sdk-sources.json
jq -e 'length>0 and all(to_entries[]; (.key|test("^[a-z0-9-]+$")) and (.value.sha256|test("^[a-f0-9]{64}$")) and (.value.repo|length>0) and (.value.tag|length>0) and (.value.name|length>0) and (.value.layout|length>0))' plans/release-sdk-sources.json
while IFS= read -r sdk; do
  SDK="$sdk" nix eval --impure --raw --expr '(import ./ci/release-sdk.nix { sdk = builtins.getEnv "SDK"; }).original.drvPath' > "plans/release-$sdk.drv"
done < <(jq -r 'keys[]' plans/release-sdk-sources.json)
;;
sdk-preparation)
bash -n scripts/retarget-sdk-stubs.sh
bash -n scripts/resolve-minidarwin-sdk.sh
bash -n scripts/fetch-pinned-release.sh
bash -n scripts/handmade-toolchain-prepare.sh
bash -n scripts/handmade-modern-llvm23.sh
for arch in arm64 x86_64; do
  ARCH="$arch" nix eval --impure --json --expr 'let p = import ./ci/minidarwin-sdk.nix { arch = builtins.getEnv "ARCH"; }; in { inherit (p) name sha256; original=p.original.drvPath; retargeted=p.retargeted.drvPath; }' > "plans/sdk-$arch.json"
done
;;
qualification-runs)
nix eval --json --file ci/qualification-runs.nix > plans/qualification-runs.json
jq -e 'length>0 and ((map(.id)|unique|length)==length) and all(.[]; (.id|test("^[a-z0-9-]+$")) and (.run|test("^[0-9]+$")) and (.purpose|length>0))' plans/qualification-runs.json
;;
capability-gates)
set -euo pipefail
nix eval --impure --json --expr 'let p = import ./ci/capability-plan.nix; ids = map (r: r.id) (p {}).required; in { blocked = p { completedReferences = [ "handmade-c" "localized-it" ]; }; base = p { qualified = ids; fullSuiteQualified = true; }; packaging = p { qualified = ids; fullSuiteQualified = true; completedReferences = [ "bazel-minimal" "localized-it" ]; }; localized = p { qualified = ids; fullSuiteQualified = true; completedReferences = [ "bazel-minimal" "localized-fr" ]; }; }' > plans/capability-gate-tests.json
jq -e '.blocked.next==null and .blocked.accepted==[] and .base.next=="bazel-minimal" and .packaging.next=="handmade-uikit" and (.packaging.ready|index("localized-it")|not) and (.packaging.ignoredCompletions|index("localized-it")!=null) and (.localized.ready|index("localized-it")!=null)' plans/capability-gate-tests.json
;;
research-shards)
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/shard-matrix.nix { rows = (import ./ci/assembly-plan.nix { family = "research"; scope = "all"; }).matrix.include; maxJobs = 64; }' > plans/research-shards.json
jq -e 'length>1 and all(.[]; .count<=64)' plans/research-shards.json
jq -S '[.[].matrix.include[]] | sort_by(.sdk,.target,.replica)' plans/research-shards.json > shards-flat.json
jq -S '.matrix.include | sort_by(.sdk,.target,.replica)' plans/assembly-research-all.json > original-flat.json
cmp shards-flat.json original-flat.json
bash -n scripts/select-official-xcode.sh
bash -n scripts/build-canonical-apple-reference.sh
bash -n scripts/hestia-linker-evidence.sh
bash -n scripts/handmade-current-cctools.sh
bash -n scripts/handmade-tinygo-classic-compare.sh
bash -n scripts/handmade-classic-standard-compare.sh
;;
weighted-shards)
set -euo pipefail
nix eval --impure --json --expr 'let rows = builtins.concatLists (map (sdk: map (replica: { inherit sdk replica; target = "t"; }) [1 2]) ["a" "b" "c" "d"]); in import ./ci/shard-matrix.nix { inherit rows; maxJobs = 4; weights = { "a--t" = 100; "b--t" = 90; "c--t" = 20; "d--t" = 10; }; }' > plans/weighted-shards.json
jq -e 'length==2 and all(.[]; .count==4) and ([.[].matrix.include[]|[.sdk,.replica]]|unique|length)==8 and ([.[].matrix.include|map(.sdk)|unique|sort]|sort)==[["a","d"],["b","c"]]' plans/weighted-shards.json
python3 -m py_compile scripts/assembly-timing-weights.py scripts/compare-shard-timings.py
bash -n scripts/refresh-assembly-timings.sh
;;
retarget-shards)
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/shard-matrix.nix { rows = (import ./ci/assembly-plan.nix { family = "retarget"; scope = "all"; allowSharding = true; }).matrix.include; maxJobs = 8; }' > plans/retarget-shards.json
jq -e 'length>1 and all(.[]; .count<=8)' plans/retarget-shards.json
jq -S '[.[].matrix.include[]] | sort_by(.sdk,.target,.replica)' plans/retarget-shards.json > retarget-flat.json
jq -S '.matrix.include | sort_by(.sdk,.target,.replica)' plans/assembly-retarget-all.json > retarget-original.json
cmp retarget-flat.json retarget-original.json
nix eval --impure --json --expr 'import ./ci/assembly-plan.nix { family = "retarget"; scope = "all"; laneKeys = [ "ravynos--x86_64-apple-ios17.0-simulator" ]; }' > plans/focused-retry.json
jq -e '.count==2 and all(.matrix.include[]; .sdk=="ravynos" and .target=="x86_64-apple-ios17.0-simulator")' plans/focused-retry.json
bash -n scripts/build-official-xcode-project.sh
;;
*) echo "Unknown adapter step: $1" >&2; exit 2;;
esac
