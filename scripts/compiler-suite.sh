#!/usr/bin/env bash
# Upstream CMake build-only suite; shard.sh owns identity and evidence transport.
set -euo pipefail
source scripts/dependencies.sh
cfg=evidence/case.json
stage=setup
build=""
trap 'rc=$?; if [ "$rc" != 0 ]; then printf "%s\n" "$stage" > evidence/failure-stage.txt; fi; if [ -n "$build" ]; then rm -rf "$build"; fi' EXIT
src=$(dependency_source "$(jq -er .sourceKey "$cfg")" "$(jq -er .uri "$cfg")" evidence/source.json)
lit=$(dependency_source "$(jq -er .litSourceKey "$cfg")" "$(jq -er .lit "$cfg")" evidence/lit-source.json)
sdk_id=$(jq -er .sdk "$cfg")
target=$(jq -er .target "$cfg")
triple=$(jq -er .triple "$cfg")
arch=${triple%%-*}
deployment=${triple#*-apple-ios}
deployment=${deployment%-simulator}
sdkname=iphoneos
sdkdir=iPhoneOS.sdk
if [[ "$target" == simulator* ]]; then sdkname=iphonesimulator; sdkdir=iPhoneSimulator.sdk; fi
llvm=$(dependency_package suite-llvm "lit-llvm-$(jq -er .inspectVersion "$cfg")")
tools=$(dependency_package suite-tools compiler-suite-tools)
export PATH="$tools/bin:$llvm/bin:$PATH"
if [ "$sdk_id" = apple ]; then
  nix eval --json --file xcode-policy.nix > evidence/xcode-policy.json
  source scripts/select-official-xcode.sh evidence/xcode-policy.json "$sdkname"
  sdk=$(xcrun --sdk "$sdkname" --show-sdk-path)
  cc=$(xcrun --sdk "$sdkname" --find clang)
  cxx=$(xcrun --sdk "$sdkname" --find clang++)
  ld=$(xcrun --sdk "$sdkname" --find ld)
  { xcodebuild -version; xcrun --sdk "$sdkname" --show-sdk-build-version; } > evidence/apple-sdk.txt
  ar=$(xcrun --sdk "$sdkname" --find ar)
  ranlib=$(xcrun --sdk "$sdkname" --find ranlib)
  strip=$(xcrun --sdk "$sdkname" --find strip)
  linkflags="-Wl,-no_adhoc_codesign,-ld_new"
else
  sdk=$(dependency_package suite-sdk "sdk-$sdk_id-$target")
  compiler=$(dependency_package suite-clang "$(jq -er .compiler "$cfg")")
  cc="$compiler/bin/clang"
  cxx="$compiler/bin/clang++"
  ld="$(dependency_package suite-lld "$(jq -er .linker "$cfg")")/bin/ld64.lld"
  ar="$llvm/bin/llvm-ar"
  ranlib="$llvm/bin/llvm-ranlib"
  strip="$llvm/bin/llvm-strip"
  linkflags="--ld-path=$ld -Wl,-no_adhoc_codesign"
  nix hash path "$sdk" > evidence/sdk.nar
fi
# CMake's native iOS platform recognizes conventional SDK path names.
# On Linux the alias points only to the selected public dependency.
build=$(mktemp -d "$RUNNER_TEMP/compiler-suite.XXXXXX")
build=$(realpath "$build")
sysroot="$sdk"
if [ "$sdk_id" != apple ]; then
  ln -s "$sdk" "$build/$sdkdir"
  sysroot="$build/$sdkdir"
fi
test -d "$sysroot"
# Let Clang select its own runtime libraries; unavailable runtimes are failures.
cat > evidence/toolchain.cmake <<EOF
set(CMAKE_SYSTEM_NAME iOS)
set(CMAKE_OSX_SYSROOT "$sysroot")
set(CMAKE_OSX_ARCHITECTURES "$arch")
set(CMAKE_OSX_DEPLOYMENT_TARGET "$deployment")
set(CMAKE_SYSTEM_PROCESSOR "$(jq -er .processor "$cfg")")
set(CMAKE_C_COMPILER "$cc")
set(CMAKE_CXX_COMPILER "$cxx")
set(CMAKE_C_COMPILER_TARGET "$triple")
set(CMAKE_CXX_COMPILER_TARGET "$triple")
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
set(CMAKE_AR "$ar")
set(CMAKE_RANLIB "$ranlib")
set(CMAKE_STRIP "$strip")
set(CMAKE_EXE_LINKER_FLAGS_INIT "$linkflags")
set(CMAKE_FIND_ROOT_PATH "$sysroot")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF
toolchain="$PWD/evidence/toolchain.cmake"
sha256sum "$cc" "$cxx" "$ld" "$ar" "$ranlib" "$strip" "$llvm/bin/llvm-objdump" > evidence/tools.sha256
sha256sum "$ld" | cut -d' ' -f1 > evidence/linker.sha256
export LINKER_ID=$(jq -er .linker "$cfg")
source scripts/linker-environment.sh
# CMake owns target discovery; the toolchain is retained as measured input.
stage=configure
mkdir -p "$build/.cmake/api/v1/query"
touch "$build/.cmake/api/v1/query/codemodel-v2"
cmake -S "$src" -B "$build" -G Ninja --toolchain "$toolchain" \
  -DTARGET_OS=Darwin -DARCH="$(jq -er .architecture "$cfg")" -DENDIAN="$(jq -er .endian "$cfg")" \
  -DTEST_SUITE_SUBDIRS="$(jq -er '.directories | join(";")' "$cfg")" \
  -DTEST_SUITE_EXTRA_C_FLAGS="$(jq -r '.flags | join(" ")' "$cfg")" \
  -DTEST_SUITE_EXTRA_CXX_FLAGS="$(jq -r '.flags | join(" ")' "$cfg")" \
  -DTEST_SUITE_EXTRA_EXE_LINKER_FLAGS="$(jq -r '.flags | join(" ")' "$cfg")" \
  -DTEST_SUITE_RUN_BENCHMARKS=OFF -DTEST_SUITE_COLLECT_COMPILE_TIME=OFF \
  -DTEST_SUITE_COLLECT_CODE_SIZE=OFF -DTEST_SUITE_DISABLE_PIE=OFF 2>&1 | tee evidence/configure.log
stage=inventory
# Consume CMake's own codemodel, not a second build-target registry.
reply="$build/.cmake/api/v1/reply"
index=("$reply"/index-*.json)
test "${#index[@]}" = 1
model=$(jq -er '.reply["codemodel-v2"].jsonFile' "${index[0]}")
jq -er '.configurations | if length == 1 then .[0].targets[].jsonFile else error("expected one configuration") end' "$reply/$model" > "$build/target-files"
mapfile -t target_files < "$build/target-files"
jq -es --argjson dirs "$(jq -ce .directories "$cfg")" '
  def selected($p): any($dirs[]; . as $d | $p == $d or ($p | startswith($d + "/")));
  [ .[] | select(.type == "EXECUTABLE" and selected(.paths.source))
    | {name, path: (if (.artifacts | length) == 1 then .artifacts[0].path else error("expected one executable artifact") end)} ]
  | sort_by(.path)
  | if length > 0 and (map(.name) | unique | length) == length and (map(.path) | unique | length) == length
      and all(.[]; (.name | test("^[A-Za-z0-9_+.-]+$")) and selected(.path)
        and (.path | test("^([A-Za-z0-9_+.-]+/)*[A-Za-z0-9_+.-]+$"))
        and (.path | split("/") | all(. != "." and . != "..")))
    then . else error("invalid or empty artifact inventory") end
' "${target_files[@]/#/$reply/}" > evidence/artifacts.json
mapfile -t targets < <(jq -r '.[].name' evidence/artifacts.json)
# Ninja continues independent targets after failures and records completed edges.
stage=build
build_rc=0
cmake --build "$build" --target "${targets[@]}" --parallel 2 --verbose -- -k 0 2>&1 | tee evidence/build.log || build_rc=$?
printf '%s\n' "$build_rc" > evidence/build.exit
if [ -f "$build/.ninja_log" ]; then
  cp "$build/.ninja_log" evidence/ninja.log
  while IFS= read -r path; do
    # A file left by a failed link is not evidence of a completed target.
    awk -F '\t' -v p="$path" '$4 == p { found=1 } END { exit !found }' evidence/ninja.log || continue
    binary="$build/$path"
    test -s "$binary" && test ! -L "$binary" || continue
    test "$(realpath "$binary")" = "$build/$path"
    mkdir -p "evidence/executables/$(dirname "$path")"
    cp "$binary" "evidence/executables/$path"
  done < <(jq -r '.[].path' evidence/artifacts.json)
fi
stage=report
# Native lit collects build-only observations. Do not use its
# normalized benchmark hash as exact binary equality evidence.
mapfile -t dirs < <(jq -er '.directories[]' "$cfg")
python3 "$lit/llvm/utils/lit/lit.py" --show-tests "${dirs[@]/#/$build/}" > evidence/discovered.txt
rc=0
python3 "$lit/llvm/utils/lit/lit.py" -v -j 2 --time-tests --output evidence/lit.json "${dirs[@]/#/$build/}" || rc=$?
printf '%s\n' "$rc" > evidence/lit.exit
if [ "$build_rc" != 0 ]; then stage=build; exit "$build_rc"; fi
exit "$rc"
