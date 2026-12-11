#!/usr/bin/env bash
# Diagnostic relinks only. SDK preparation and packaging reuse existing
# upstream adapters and canonical profiles; no proprietary SDK on Linux.
source scripts/handmade-toolchain-common.sh
out=results; mkdir -p "$out"
printf '%s\n' "$profile" > "$out/profile.json"
printf '%s\n' "$sourcehash" > "$out/source-hash.txt"
printf '%s\n' "$TOOL_JSON" > "$out/tool.json"
tool=$(jq -er .id <<< "$TOOL_JSON"); kind=$(jq -er .kind <<< "$TOOL_JSON"); pin=$(jq -er .source <<< "$TOOL_JSON")
echo setup-started > "$out/setup-status.txt"
printf 'sdk\tclassification\tvariant\tstatus\tobject-vs-native\n' > "$out/report.tsv"
cmp "$out/profile.json" native/profile.json
test "$sourcehash" = "$(cat native/source-hash.txt)"
(cd native && sha256sum -c object.sha256)
(cd native/default && sha256sum -c SHA256SUMS)
cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_23.clang-unwrapped")/bin/clang"
inspect="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")"
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
"$cc" --version > "$out/compiler.txt"
mkdir -p "$RUNNER_TEMP/linker-bin"
bin="$RUNNER_TEMP/linker-bin"
linker=; command_prefix=()
setup() {
  case "$kind" in
    cargo|cmake|zig-standalone)
      nix flake prefetch --json "$pin" > "$out/linker-source.json" || return 1
      src="$RUNNER_TEMP/linker-src"; mkdir -p "$src"
      cp -a "$(jq -er .storePath "$out/linker-source.json")/." "$src/" || return 1
      chmod -R u+w "$src"
      if [ "${APPLE_METADATA_COMPAT:-0}" = 1 ]; then
        python3 scripts/patch-apple-metadata-compat.py "$src" "$tool" "$out" || return 1
      fi
      if [ "$kind" = cargo ]; then
        pkg=mold; features=macho-arm64,macho-x86_64
        if [ "$tool" = mold-macho ]; then pkg=mold-macho-cli; fi
        if [ "$tool" = wild ]; then pkg=wild-linker; features=macho; fi
        rustenv=("$nixpkgs#rustc" "$nixpkgs#cargo" "$nixpkgs#gcc" "$nixpkgs#pkg-config" "$nixpkgs#cmake")
        if [ "$tool" = qld ]; then
          (cd "$src" && nix shell "${rustenv[@]}" -c bash -euc 'rustc -Vv; cargo -V; cargo build --locked --release --bin qld') || return 1
        else
          (cd "$src" && nix shell "${rustenv[@]}" -c bash -euc 'rustc -Vv; cargo -V; cargo build --locked --release -p "$1" --no-default-features --features "$2"' _ "$pkg" "$features") || return 1
        fi
        if [ "$tool" = qld ]; then
          ln -s "$src/target/release/qld" "$bin/ld64.qld"; linker="$bin/ld64.qld"
        elif [ "$tool" = wild ]; then
          ln -s "$src/target/release/wild" "$bin/ld64.wild"
          linker="$bin/ld64.wild"
        else
          ln -s "$src/target/release/mold" "$bin/ld64.mold"
          linker="$bin/ld64.mold"
        fi
      elif [ "$kind" = cmake ]; then
        ssl_dev=$(nix build --no-link --print-out-paths "$nixpkgs#openssl.dev") || return 1
        ssl_lib=$(nix build --no-link --print-out-paths "$nixpkgs#openssl.out") || return 1
        zlib_dev=$(nix build --no-link --print-out-paths "$nixpkgs#zlib.dev") || return 1
        zlib_lib=$(nix build --no-link --print-out-paths "$nixpkgs#zlib.out") || return 1
        nix shell "$nixpkgs#cmake" "$nixpkgs#ninja" "$nixpkgs#gcc" "$nixpkgs#pkg-config" "$nixpkgs#openssl.dev" "$nixpkgs#openssl.out" "$nixpkgs#zlib.dev" "$nixpkgs#zlib.out" "$nixpkgs#zstd" "$nixpkgs#tbb" -c bash -euc 'cmake -S "$1" -B "$1/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DMOLD_LTO=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DOPENSSL_INCLUDE_DIR="$2/include" -DOPENSSL_CRYPTO_LIBRARY="$3/lib/libcrypto.so" -DOPENSSL_SSL_LIBRARY="$3/lib/libssl.so" -DZLIB_INCLUDE_DIR="$4/include" -DZLIB_LIBRARY="$5/lib/libz.so"; cmake --build "$1/build" -j2' _ "$src" "$ssl_dev" "$ssl_lib" "$zlib_dev" "$zlib_lib" || return 1
        # Sold's Mach-O mode is selected by argv[0].
        built=$(find "$src/build" -maxdepth 2 -type f \( -name mold -o -name sold \) -perm -111 -print -quit)
        test -n "$built" || return 1
        if [ "$tool" = mold-cpp-historical ]; then
          # The historic C++ mold dispatches only ld64/ld64.mold to Mach-O.
          ln -s "$built" "$bin/ld64.mold"; linker="$bin/ld64.mold"
        else
          ln -s "$built" "$bin/ld64.sold"; linker="$bin/ld64.sold"
        fi
      else
        # Old Zig APIs vary by revision. Preserve real build errors; never
        # substitute LLVM for a failing standalone native linker.
        zp="$nixpkgs#zig_0_11"
        (cd "$src" && nix shell "$zp" -c zig build) || return 1
        linker="$src/zig-out/bin/ld64.zld"
      fi;;
    flake)
      pkg=$(nix build --no-link --print-out-paths --no-write-lock-file "$pin#bald") || return 1
      linker="$pkg/bin/bald-macho"
      export BALD_CACHE=0 BALD_INCREMENTAL=0;;
    zig)
      pkg=$(nix build --no-link --print-out-paths "$pin#zig") || return 1
      linker="$pkg/bin/zig";;
    go)
      export GOBIN="$bin" GOTOOLCHAIN=local
      nix shell "$nixpkgs#go" -c go install "$pin" || return 1
      linker="$bin/vcc";;
    lld)
      pkg=$(nix build --no-link --print-out-paths "$pin#llvmPackages_23.lld") || return 1
      linker="$pkg/bin/ld64.lld";;
    patched-lld)
      version=$(jq -er .version <<< "$TOOL_JSON") || return 1
      if [ "${REQUIRE_SHARED_LLVM:-0}" = 1 ]; then
        if [ -z "${SHARED_LLVM_PATH:-}" ]; then
          echo "Shared host linker package unavailable; not recompiling per runner."
          return 1
        fi
        pkg="$SHARED_LLVM_PATH"
        printf '%s\n' "$pkg" > "$out/shared-linker-store-path.txt"
      else
        pkg=$(nix build --impure --expr '(import ./ci/patched-llvm.nix { tool = builtins.fromJSON (builtins.getEnv "TOOL_JSON"); }).package' --no-link --print-out-paths -L) || return 1
      fi
      linker="$pkg/bin/ld64.lld"
      export CG_COMPACT_LAST_UNWIND=8 CG_PAGE_LINKEDIT=1 CG_STUBS_FIRST=1 CG_MODERN_COMMAND_ORDER=1 CG_SOURCE_VERSION=1 CG_LOCAL_SINGLETON_ENCODINGS=1 CG_ALIGN_UNWIND_PAGE=1 CG_SORT_SYMBOL_STRINGS=1 CG_CHAINED_EMPTY_STRING=1 CG_POSTORDER_TRIE=1 CG_BIND_ONLY_OFFSET_POINTERS=1 CG_MODERN_DYLIB_TIMESTAMP=1;;
    cctools)
      attr="$pin#pkgsCross.aarch64-darwin.buildPackages.darwin.cctools-port"
      nix derivation show --recursive "$attr" > "$out/derivation.json" || return 1
      if jq -r 'keys[]' "$out/derivation.json" | grep -Ei '/[^/]*-(apple-sdk|MacOSX[0-9]+[.][0-9]+[.]sdk)' > "$out/proprietary-block.txt"; then return 1; fi
      pkg=$(nix build --no-link --print-out-paths "$attr") || return 1
      linker=$(find -L "$pkg/bin" -maxdepth 1 \( -name ld -o -name '*-ld' \) -type f -print -quit);;
    xcode-required) return 2;;
    *) return 1;;
  esac
  test -x "$linker"
}
# Run setup in the current shell so the selected binary and switches persist.
# All failures are retained in the per-SDK rows, including blocked candidates.
if setup > "$out/setup.log" 2>&1; then
  echo ready > "$out/setup-status.txt"
  sha256sum "$(readlink -f "$linker")" | cut -d' ' -f1 > "$out/linker.sha256"
  { "$linker" --version || "$linker" -v || true; } > "$out/linker-version.txt" 2>&1
  env | grep -E '^(CG_|BALD_)' | sort > "$out/switches.txt" || true
else
  rc=$?
  status=setup-failed
  if [ "$rc" = 2 ]; then status=blocked-xcode-required; fi
  echo "$status" > "$out/setup-status.txt"
  cat "$out/setup.log" | tail -n 60
  if [ "${APPLE_METADATA_COMPAT:-0}" = 1 ]; then exit 0; fi
  while IFS= read -r row; do
    printf '%s\t%s\t-\t%s\t-\n' "$(jq -er .sdk <<< "$row")" "$(jq -er .classification <<< "$row")" "$status" >> "$out/report.tsv"
  done < inputs/lanes.jsonl
  cat "$out/report.tsv"
  exit 0
fi
if [ "${APPLE_METADATA_COMPAT:-0}" = 1 ]; then
  # Separate diagnostic path: never invoke the normal qualification comparator.
  mkdir -p evidence
  cp "$out"/{tool.json,linker-source.json,linker.sha256,linker-version.txt,metadata-compatibility.json} evidence/
  bash scripts/run-handmade-mold-content-uuid.sh "$linker"
  exit
fi
current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' native/default/macho.txt)
compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' native/default/macho.txt)
while IFS= read -r row; do
  sdk=$(jq -er .sdk <<< "$row"); class=$(jq -er .classification <<< "$row")
  if [ -n "${SDK_FILTER:-}" ] && [ "$sdk" != "$SDK_FILTER" ]; then continue; fi
  src="inputs/$sdk"; d="$out/$sdk"; mkdir -p "$d"
  if [ ! -f "$src/status.txt" ] || [ "$(cat "$src/status.txt")" != ready ]; then
    printf '%s\t%s\t-\tinput-unavailable\t-\n' "$sdk" "$class" >> "$out/report.tsv"; continue
  fi
  (cd "$src" && sha256sum -c SHA256SUMS)
  cp "$src/main.o" "$d/main.o"; cp "$src/provenance.json" "$d/provenance.json"
  objmatch=$(same "$d/main.o" native/main.o)
  rootargs=()
  if [ -d "$src/sysroot" ]; then rootargs=(-syslibroot "$PWD/$src/sysroot"); nix hash path "$src/sysroot" > "$d/sysroot.hash"; else echo none > "$d/sysroot.hash"; fi
  variants=(prepared-stub metadata-aligned)
  if [ "$sdk" = minidarwin ]; then variants+=(binder-absent); fi
  if [ "$sdk" = tinygo-macos ]; then variants=(upstream-assembly-stub); fi
  for v in "${variants[@]}"; do
    dest="$d/$v"; mkdir -p "$dest/handmade-ios.app" "$dest/library"
    lib="$dest/library"; stub="$src/libSystem.tbd"
    if [ "$v" = binder-absent ]; then stub="$src/no-binder.tbd"; fi
    if [ "$v" = upstream-assembly-stub ]; then
      # Stub construction is an explicit mixed-toolchain diagnostic; no
      # claim is made that the tested linker built the SDK itself.
      stubld="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_23.lld")/bin/ld64.lld"
      # Use the previously verified two-step assembly/link path, with an
      # explicit platform version instead of Clang driver's dylib defaults.
      stubcc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.clang-unwrapped")/bin/clang"
      "$stubcc" --version > "$dest/stub-compiler.txt"
      "$stubld" --version > "$dest/stub-linker.txt"
      if ! "$stubcc" -target "$TARGET" -c "$src/libSystem.s" -o "$dest/stub.o" > "$dest/stub.log" 2>&1 ||
         ! "$stubld" -arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -dylib -install_name /usr/lib/libSystem.B.dylib -compatibility_version "$compat" -current_version "$current" -no_adhoc_codesign "$dest/stub.o" -o "$lib/libSystem.dylib" >> "$dest/stub.log" 2>&1; then
        cat "$dest/stub.log"
        printf '%s\t%s\t%s\tstub-build-failed\t%s\n' "$sdk" "$class" "$v" "$objmatch" >> "$out/report.tsv"; continue
      fi
      routeclass="$class-mixed-stub-linker"
    else
      routeclass="$class"
      if [ "$v" = prepared-stub ]; then cp "$stub" "$lib/libSystem.tbd"
      elif ! python3 scripts/align-libsystem-version.py "$stub" "$lib/libSystem.tbd" "$current" "$compat" > "$dest/metadata.log" 2>&1; then
        printf '%s\t%s\t%s\tmetadata-failed\t%s\n' "$sdk" "$class" "$v" "$objmatch" >> "$out/report.tsv"; continue
      fi
    fi
    cp "$app/handmade-ios.app/Info.plist" "$dest/handmade-ios.app/"
    (cd "$dest" && extra_inputs=(); if [ "$v" = upstream-assembly-stub ]; then extra_inputs=(stub.o stub-compiler.txt stub-linker.txt); fi; sha256sum ../main.o ../provenance.json ../sysroot.hash library/* "${extra_inputs[@]}" > inputs.sha256)
    exe="$dest/handmade-ios.app/handmade-ios"
    extra=()
    if [ "$kind" = patched-lld ] && [[ "$version" = 17 || "$version" = 18 ]]; then extra=(-fixup_chains); fi
    pad=$(jq -r '.headerPad // empty' <<< "$TOOL_JSON")
    if [ -n "$pad" ]; then extra+=(-headerpad "$pad"); fi
    args=(-arch "$arch" -platform_version "$platform" "$deployment" "$sdkversion" -no_adhoc_codesign "${extra[@]}" "${rootargs[@]}" -L "$lib" "$d/main.o" -lSystem -o "$exe")
    if [ "$kind" = zig ]; then
      # Explicit native linker selection; never use zig's default LLD path.
      ztarget=aarch64-ios; if [ "$lane" = simulator ]; then ztarget=x86_64-ios-simulator; fi
      cmd=("$linker" cc -fno-lld -target "$ztarget" -nostdlib "${unsigned[@]}" "-Wl,-platform_version,$platform,$deployment,$sdkversion" -L "$lib" "$d/main.o" -lSystem -o "$exe")
    elif [ "$kind" = go ]; then
      # The upstream CLI documents macOS, not iOS; probe the requested
      # target explicitly instead of substituting macOS and claiming success.
      vt=aarch64-ios; if [ "$lane" = simulator ]; then vt=x86_64-ios-simulator; fi
      cmd=("$linker" build -target "$vt" -L "$lib" "$d/main.o" -l System -o "$exe")
    else cmd=("$linker" "${args[@]}"); fi
    printf '%q ' "${cmd[@]}" > "$dest/command.txt"
    if ! "${cmd[@]}" > "$dest/link.log" 2>&1; then
      status=link-failed; head -n 8 "$dest/link.log"
    elif ! "$objdump" --macho --private-headers "$exe" > "$dest/macho.txt" || ! grep -Eq 'MH_EXECUTE|[[:space:]]EXECUTE[[:space:]]' "$dest/macho.txt" || ! package "$dest" || [ ! -s "$dest/payload.tar" ]; then status=invalid-target-or-signed-output
    else status=linked; diagnose "$dest"; fi
    if [ "$status" != linked ]; then rm -f "$dest/payload.tar" "$dest/SHA256SUMS"; fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$sdk" "$routeclass" "$v" "$status" "$objmatch" >> "$out/report.tsv"
  done
done < inputs/lanes.jsonl
cat "$out/report.tsv" | tee -a "$GITHUB_STEP_SUMMARY"
