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
llvm=$(dependency_package suite-llvm lit-llvm-22)
tools=$(dependency_package suite-tools compiler-suite-tools)
export PATH="$tools/bin:$llvm/bin:$PATH"
triple=$(jq -er .triple "$cfg")
nix hash path "$sdk" > evidence/sdk.nar
sha256sum "$cc/bin/clang" "$ld/bin/ld64.lld" "$llvm/bin/llvm-objdump" > evidence/tools.sha256
sha256sum "$ld/bin/ld64.lld" | cut -d' ' -f1 > evidence/linker.sha256
export LINKER_ID=$(jq -er .linker "$cfg")
source scripts/linker-environment.sh
registry_json linkers "$LINKER_ID" > evidence/linker.json
# Generic CMake platform avoids Apple's Xcode discovery on Linux.
# Explicit Clang target and public sysroot still generate iOS Mach-O.
# Use static-library configure probes: never execute target code.
build=$(mktemp -d "$RUNNER_TEMP/compiler-suite.XXXXXX")
trap 'rm -rf "$build"' EXIT
cmake -S "$src" -B "$build" -G Ninja \
  -DCMAKE_SYSTEM_NAME=Generic -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_C_COMPILER="$cc/bin/clang" -DCMAKE_CXX_COMPILER="$cc/bin/clang++" \
  -DCMAKE_C_COMPILER_TARGET="$triple" -DCMAKE_CXX_COMPILER_TARGET="$triple" \
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
  -DCMAKE_AR="$llvm/bin/llvm-ar" -DCMAKE_RANLIB="$llvm/bin/llvm-ranlib" \
  -DCMAKE_C_FLAGS="-isysroot $sdk" -DCMAKE_CXX_FLAGS="-isysroot $sdk" \
  -DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=$ld/bin/ld64.lld -nostdlib -Wl,-lSystem,-no_adhoc_codesign" \
  -DTARGET_OS=Darwin -DARCH=AArch64 -DENDIAN=little \
  -DTEST_SUITE_SUBDIRS="$(jq -er .subdirectory "$cfg")" \
  -DTEST_SUITE_RUN_BENCHMARKS=OFF -DTEST_SUITE_COLLECT_COMPILE_TIME=OFF \
  -DTEST_SUITE_COLLECT_CODE_SIZE=OFF -DTEST_SUITE_DISABLE_PIE=OFF \
  -DCMAKE_STRIP="$llvm/bin/llvm-strip" 2>&1 | tee evidence/configure.log
cmake --build "$build" --target "$(jq -er .buildTarget "$cfg")" --parallel 2 --verbose 2>&1 | tee evidence/build.log
binary="$build/$(jq -er .executable "$cfg")"
test -s "$binary"
"$llvm/bin/llvm-objdump" --macho --private-headers "$binary" > evidence/macho.txt
PATH="$llvm/bin:$PATH" bash scripts/check-unsigned-macho.sh "$triple" evidence/macho.txt arch
cp "$binary" evidence/executable
sha256sum evidence/executable | cut -d' ' -f1 > evidence/executable.sha256
# Native lit collects build-only observations. Do not use its
# normalized benchmark hash as exact binary equality evidence.
python3 "$lit/llvm/utils/lit/lit.py" --show-tests "$build/$(jq -er .subdirectory "$cfg")" > evidence/discovered.txt
rc=0
python3 "$lit/llvm/utils/lit/lit.py" -v -j 2 --output evidence/lit-1.json --xunit-xml-output evidence/lit-1.xml "$build/$(jq -er .subdirectory "$cfg")" || rc=$?
printf '%s\n' "$rc" > evidence/lit-1.exit
printf '%s\n' "$((rc != 0))" > evidence/lit.exit
exit "$((rc != 0))"
