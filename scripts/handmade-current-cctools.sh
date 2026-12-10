#!/usr/bin/env bash
source scripts/handmade-toolchain-common.sh
# Preserve the last failing command even for upstream scripts with silent errors.
trap 'rc=$?; printf "Failed at %s:%s (exit %s): %s\n" "${BASH_SOURCE[0]}" "$LINENO" "$rc" "$BASH_COMMAND" >&2' ERR
set -E
out=results; mkdir -p "$out" "$RUNNER_TEMP/port-source"
printf '%s\n' "$profile" > "$out/profile.json"
test "$sourcehash" = "$(cat native/source-hash.txt)"
for route in default classic; do (cd "native/$route" && sha256sum -c SHA256SUMS); done
cp native/default/payload.tar "$out/native-modern.tar"
cp native/classic/payload.tar "$out/native-classic.tar"
source_attr="${CCTOOLS_SOURCE_ATTR:-sources}"
case "$source_attr" in sources|classicSources) ;; *) exit 1;; esac
nix eval --json --file handmade-c-current-cctools.nix "$source_attr" > "$out/source-inputs.json"
if [ "${CCTOOLS_NIX:-0}" = 1 ]; then
  attr=current; if [ "$source_attr" = classicSources ]; then attr=classic; fi
  prefix=$(nix build --impure --file ci/cctools-packages.nix "$attr" --no-link --print-out-paths -L)
  printf '%s\n' "$prefix" > "$out/toolchain-store-path.txt"
  tapi=$(nix build --impure --file ci/cctools-packages.nix tapi --no-link --print-out-paths)
  printf '%s\n' "$tapi/bin/tapi" > "$out/tapi-path.txt"
  nix path-info -r "$prefix" > "$out/toolchain-closure.txt"
  linker=$(find -L "$prefix/bin" -maxdepth 1 -type f \( -name ld -o -name '*-ld' \) -print -quit)
  test -x "$linker"
  sha256sum "$linker" | cut -d' ' -f1 > "$out/linker.sha256"
else
for part in cctools tapi dispatch; do
  source=$(jq -er --arg p "$part" '.[$p]' "$out/source-inputs.json")
  nix flake prefetch --json "$source" > "$out/$part-source.json"
  cp -R "$(jq -er .storePath "$out/$part-source.json")" "$RUNNER_TEMP/port-source/$part"
  chmod -R u+w "$RUNNER_TEMP/port-source/$part"
done
prefix="$RUNNER_TEMP/current-cctools"; mkdir -p "$prefix"
export INSTALLPREFIX="$prefix" CC=clang CXX=clang++ JOBS=2 NINJA=1 CMAKE_POLICY_VERSION_MINIMUM=3.5
export LD_LIBRARY_PATH="$prefix/lib:$prefix/lib64:${LD_LIBRARY_PATH:-}"
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
( cd "$RUNNER_TEMP/port-source/tapi"; bash -x ./build.sh
  if [ "${CCTOOLS_BUILD_TAPI_TOOL:-0}" = 1 ]; then
    cmake --build build --target tapi --parallel "$JOBS"
  fi
  bash -x ./install.sh ) 2>&1 | tee "$out/tapi-build.log"
cmake -G Ninja -S "$RUNNER_TEMP/port-source/dispatch" -B "$RUNNER_TEMP/dispatch-build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" 2>&1 | tee "$out/dispatch-configure.log"
cmake --build "$RUNNER_TEMP/dispatch-build" --target install --parallel "$JOBS" 2>&1 | tee "$out/dispatch-build.log"
(
  cd "$RUNNER_TEMP/port-source/cctools/cctools"
  ./configure --prefix="$prefix" --with-libtapi="$prefix" --with-libdispatch="$prefix" --with-libblocksruntime="$prefix" --target=aarch64-apple-darwin14
  make -j"$JOBS"
  make install
) 2>&1 | tee "$out/cctools-build.log"
linker=$(find -L "$prefix/bin" -maxdepth 1 -type f \( -name ld -o -name '*-ld' \) -print -quit)
test -x "$linker"
fi
printf '%s\n' "$linker" > "$out/linker-path.txt"
"$linker" -v > "$out/linker-version.txt" 2>&1 || true
cat "$out/linker-version.txt"
if [ "${CCTOOLS_BUILD_ONLY:-0}" = 1 ]; then exit 0; fi
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' native/default/macho.txt)
compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' native/default/macho.txt)
# Prepare the same four candidate lanes as the direct-linker experiment;
# TinyGo's own assembly is compiled with Clang 21, then linked with this ld.
sdks=(apple-sdk-gen puredarwin minidarwin tinygo-macos)
if [ "${CCTOOLS_ALL_CANDIDATES:-0}" = 1 ]; then
  mapfile -t sdks < <(jq -r .sdk inputs/lanes.jsonl)
fi
printf '%s\n' "${sdks[@]}" > "$out/candidates.txt"
for sdk in "${sdks[@]}"; do
  src="inputs/$sdk"; d="$out/$sdk/library"; mkdir -p "$d"
  if [ "${CCTOOLS_ALL_CANDIDATES:-0}" = 1 ] && [ "$(cat "$src/status.txt")" != ready ]; then
    echo "$sdk input preparation incomplete"; continue
  fi
  (cd "$src" && sha256sum -c SHA256SUMS)
  if [ "$sdk" = tinygo-macos ]; then
    if ! clang -target "$TARGET" -c "$src/libSystem.s" -o "$d/stub.o" > "$d/stub-compile.log" 2>&1; then
      cat "$d/stub-compile.log"; continue
    fi
    "$linker" -arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -dylib -install_name /usr/lib/libSystem.B.dylib -compatibility_version "$compat" -current_version "$current" -no_adhoc_codesign "$d/stub.o" -o "$d/libSystem.dylib" > "$d/stub-link.log" 2>&1 || true
  else
    if ! python3 scripts/align-libsystem-version.py "$src/libSystem.tbd" "$d/libSystem.tbd" "$current" "$compat"; then
      if [ "${CCTOOLS_ALL_CANDIDATES:-0}" != 1 ]; then exit 1; fi
      echo "$sdk metadata alignment failed"
    fi
  fi
  if [ "$sdk" = minidarwin ]; then
    d="$out/$sdk/original-binder-absent/library"; mkdir -p "$d"
    python3 scripts/align-libsystem-version.py "$src/no-binder.tbd" "$d/libSystem.tbd" "$current" "$compat"
  fi
done
bash scripts/handmade-native-link-probe.sh
