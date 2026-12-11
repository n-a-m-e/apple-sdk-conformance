#!/usr/bin/env bash
# Callable configuration-only test suite; no candidate compilation.
set -euo pipefail

printf '%s\n' "Validate all experiment scopes without compiling anything"
set -euo pipefail
mkdir -p plans
nix eval --impure --json --expr '((import ./ci/alternative-plan.nix) {}).scopes' | jq -r '.[]' | while read -r scope; do
  SCOPE="$scope" nix eval --impure --json --expr '(import ./ci/alternative-plan.nix) { scope = builtins.getEnv "SCOPE"; }' > "plans/$scope.json"
  jq '{scope,counts,sdkFilter}' "plans/$scope.json"
done
test "$(jq -r '.sdkFilter' plans/tinygo.json)" = tinygo-macos
test "$(jq -r '.sdkFilter' plans/simulator-padding.json)" = minidarwin
test "$(jq -r '.counts.builds' plans/modern-multi.json)" = 28
test "$(jq -r '.counts.builds' plans/simulator-alignment.json)" = 4
jq -e 'all(.matrix.include[]; .target | endswith("simulator"))' plans/simulator-alignment.json
jq -s 'map({scope,counts,sdkFilter})' plans/*.json
nix eval --json --file ci/classic-recovery.nix > plans/classic-recovery.json
jq -e '(.ids | length)==4 and all(.experiments[]; (.adapter=="research" or .adapter=="retarget" or .adapter=="minimal") and (.target | startswith("arm64") or startswith("x86_64")))' plans/classic-recovery.json

printf '%s\n' "Verify consolidated clean link matrix"
set -euo pipefail
nix eval --impure --json --expr '(import ./ci/clean-link-plan.nix) {}' > plans/clean-both.json
jq -e '(.matrix.include|length)==8 and (.compare.include|length)==2 and ([.matrix.include[]|[.route,.target,.replica]]|unique|length)==8' plans/clean-both.json
for scope in classic modern; do
  SCOPE="$scope" nix eval --impure --json --expr '(import ./ci/clean-link-plan.nix) { scope = builtins.getEnv "SCOPE"; }' > "plans/clean-$scope.json"
  jq -e '(.matrix.include|length)==4 and (.compare.include|length)==1' "plans/clean-$scope.json"
done

printf '%s\n' "Validate patched linker package deduplication"
set -euo pipefail
for scope in modern-multi simulator-padding simulator-combined simulator-alignment repair; do
  SCOPE="$scope" nix eval --impure --json --expr '(import ./ci/alternative-plan.nix) { scope = builtins.getEnv "SCOPE"; }' > "plans/packages-$scope.json"
done
jq -e '.packageCount==7' plans/packages-modern-multi.json
jq -e '.packageCount==2 and .counts.builds==20' plans/packages-simulator-padding.json
jq -e '.packageCount==2' plans/packages-simulator-combined.json
jq -e '.packageCount==2' plans/packages-simulator-alignment.json
jq -e '.packageCount==0 and .packageMatrix.include==[{key:"none"}]' plans/packages-repair.json
bash -n scripts/handmade-alternative-linkers.sh

printf '%s\n' "Validate shared assembly plans"
set -euo pipefail
for spec in retarget:all retarget:scalino-arm retarget:ravynos-recovery research:all research:zig-history research:classic-clean minimal:all minimal:isim-device minimal:classic-clean minimal:handmade-c; do
  FAMILY="${spec%:*}" SCOPE="${spec#*:}" nix eval --impure --json --expr '(import ./ci/assembly-plan.nix) { family = builtins.getEnv "FAMILY"; scope = builtins.getEnv "SCOPE"; }' > "plans/assembly-${spec/:/-}.json"
done
jq -e '.count==2 and all(.matrix.include[]; .sdk=="scalino" and .target=="arm64-apple-ios17.0")' plans/assembly-retarget-scalino-arm.json
jq -e '.count==2 and all(.matrix.include[]; .sdk=="ravynos" and .target=="x86_64-apple-ios17.0-simulator")' plans/assembly-retarget-ravynos-recovery.json
jq -e '.count==2 and .order==["handmade-c"]' plans/assembly-minimal-isim-device.json
jq -s 'map({family,scope,count})' plans/assembly-*.json

printf '%s\n' "Verify central execution planner preserves existing matrices"
set -euo pipefail
for spec in research:zig-history retarget:scalino-arm minimal:isim-device minimal:all; do
  FAMILY="${spec%:*}" SCOPE="${spec#*:}" nix eval --impure --json --expr 'import ./ci/execution-plan.nix { family = builtins.getEnv "FAMILY"; scope = builtins.getEnv "SCOPE"; }' > plans/execution.json
  cmp plans/execution.json "plans/assembly-${spec/:/-}.json"
done
nix eval --impure --json --expr 'import ./ci/execution-plan.nix { family = "linker"; scope = "tinygo"; }' > plans/execution-linker.json
cmp plans/execution-linker.json plans/tinygo.json
nix eval --impure --json --expr 'import ./ci/execution-plan.nix { family = "clean-link"; scope = "both"; }' > plans/execution-clean.json
cmp plans/execution-clean.json plans/clean-both.json
nix eval --impure --json --expr 'import ./ci/execution-plan.nix { family = "research"; scope = "zig-history"; shard = 0; maxJobs = 4; }' > plans/execution-shard.json
jq -e '.count==4 and .shard==0' plans/execution-shard.json

printf '%s\n' "Validate execution profiles and conservative change selection"
set -euo pipefail
nix eval --impure --json --expr 'import ./ci/execution-profiles.nix { changedPaths = [ "handmade-c-retarget.nix" ]; }' > plans/impacted.json
jq -e '.affected==["clean-link","retarget"] and .selected==null and (.qualification|not)' plans/impacted.json
nix eval --impure --json --expr 'import ./ci/execution-profiles.nix { changedPaths = [ "sdks.nix" ]; profile = "smoke"; family = "linker"; }' > plans/profile-smoke.json
jq -e '(.affected|length)==5 and .selected.scope=="tinygo" and .selected.jobs==4' plans/profile-smoke.json
