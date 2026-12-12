#!/usr/bin/env bash
# Upstream CMake build-only suite; shard.sh owns identity and evidence transport.
set -euo pipefail
source scripts/dependencies.sh
cfg=evidence/case.json
jq -e .source "$cfg" > evidence/source.json
nix flake prefetch --json "$(jq -er .uri "$cfg")" > evidence/upstream-source.json
jq -er .hash evidence/upstream-source.json > evidence/upstream-source.nar
nix flake prefetch --json "$(jq -er .lit "$cfg")" > evidence/lit-source.json
src=$(jq -er .storePath evidence/upstream-source.json)
lit=$(jq -er .storePath evidence/lit-source.json)
sdk_id=$(jq -er .sdk "$cfg")
target=$(jq -er .target "$cfg")
sdk=$(dependency_package suite-sdk "sdk-$sdk_id-$target-linked")
cc=$(dependency_package suite-clang "$(jq -er .compiler "$cfg")")
ld=$(dependency_package suite-lld "$(jq -er .linker "$cfg")")
llvm=$(dependency_package suite-llvm "lit-llvm-$(jq -er .inspectVersion "$cfg")")
toolchain=$(dependency_package suite-toolchain "$(jq -er .toolchain "$cfg")")
cp "$toolchain" evidence/toolchain.cmake
tools=$(dependency_package suite-tools compiler-suite-tools)
export PATH="$tools/bin:$llvm/bin:$PATH"
triple=$(jq -er .triple "$cfg")
nix hash path "$sdk" > evidence/sdk.nar
sha256sum "$cc/bin/clang" "$ld/bin/ld64.lld" "$llvm/bin/llvm-objdump" > evidence/tools.sha256
sha256sum "$ld/bin/ld64.lld" | cut -d' ' -f1 > evidence/linker.sha256
export LINKER_ID=$(jq -er .linker "$cfg")
source scripts/linker-environment.sh
registry_json linkers "$LINKER_ID" > evidence/linker.json
# Use the native CMake toolchain file from Nix; upstream owns target discovery.
build=$(mktemp -d "$RUNNER_TEMP/compiler-suite.XXXXXX")
trap 'rm -rf "$build"' EXIT
mkdir -p "$build/.cmake/api/v1/query"
touch "$build/.cmake/api/v1/query/codemodel-v2"
cmake -S "$src" -B "$build" -G Ninja --toolchain "$toolchain" \
  -DTARGET_OS=Darwin -DARCH="$(jq -er .architecture "$cfg")" -DENDIAN="$(jq -er .endian "$cfg")" \
  -DTEST_SUITE_SUBDIRS="$(jq -er .subdirectory "$cfg")" \
  -DTEST_SUITE_RUN_BENCHMARKS=OFF -DTEST_SUITE_COLLECT_COMPILE_TIME=OFF \
  -DTEST_SUITE_COLLECT_CODE_SIZE=OFF -DTEST_SUITE_DISABLE_PIE=OFF 2>&1 | tee evidence/configure.log
# Consume CMake's own codemodel, not a second build-target registry.
reply="$build/.cmake/api/v1/reply"
index=("$reply"/index-*.json)
test "${#index[@]}" = 1
model=$(jq -er '.reply["codemodel-v2"].jsonFile' "${index[0]}")
jq -er '.configurations | if length == 1 then .[0].targets[].jsonFile else error("expected one configuration") end' "$reply/$model" > "$build/target-files"
mapfile -t target_files < "$build/target-files"
subdir=$(jq -er .subdirectory "$cfg")
jq -es --arg subdir "$subdir" '
  [ .[] | select(.type == "EXECUTABLE" and (.paths.source == $subdir or (.paths.source | startswith($subdir + "/"))))
    | {name, path: (if (.artifacts | length) == 1 then .artifacts[0].path else error("expected one executable artifact") end)} ]
  | sort_by(.path)
  | if length > 0 and (map(.name) | unique | length) == length and (map(.path) | unique | length) == length
      and all(.[]; (.name | test("^[A-Za-z0-9_+.-]+$")) and (.path | startswith($subdir + "/"))
        and (.path | test("^([A-Za-z0-9_+.-]+/)*[A-Za-z0-9_+.-]+$"))
        and (.path | split("/") | all(. != "." and . != "..")))
    then . else error("invalid or empty artifact inventory") end
' "${target_files[@]/#/$reply/}" > evidence/artifacts.json
mapfile -t targets < <(jq -r '.[].name' evidence/artifacts.json)
cmake --build "$build" --target "${targets[@]}" --parallel 2 --verbose 2>&1 | tee evidence/build.log
while IFS= read -r path; do
  binary="$build/$path"
  test -s "$binary" && test ! -L "$binary"
  test "$(realpath "$binary")" = "$build/$path"
  "$llvm/bin/llvm-objdump" --macho --private-headers "$binary" > "$build/macho.txt"
  bash scripts/check-unsigned-macho.sh "$triple" "$build/macho.txt" arch
  mkdir -p "evidence/executables/$(dirname "$path")"
  cp "$binary" "evidence/executables/$path"
done < <(jq -r '.[].path' evidence/artifacts.json)
# Native lit collects build-only observations. Do not use its
# normalized benchmark hash as exact binary equality evidence.
python3 "$lit/llvm/utils/lit/lit.py" --show-tests "$build/$(jq -er .subdirectory "$cfg")" > evidence/discovered.txt
rc=0
python3 "$lit/llvm/utils/lit/lit.py" -v -j 2 --output evidence/lit-1.json --xunit-xml-output evidence/lit-1.xml "$build/$(jq -er .subdirectory "$cfg")" || rc=$?
printf '%s\n' "$rc" > evidence/lit-1.exit
printf '%s\n' "$((rc != 0))" > evidence/lit.exit
exit "$((rc != 0))"
