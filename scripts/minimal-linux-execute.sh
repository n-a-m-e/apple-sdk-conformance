#!/usr/bin/env bash
# Execute the existing upstream application plan against an independently prepared SDK.
set -euo pipefail
clang --version > "$EVIDENCE/compiler.txt"
ld64.lld --version >> "$EVIDENCE/compiler.txt"
if command -v zig >/dev/null; then zig version >> "$EVIDENCE/compiler.txt"; fi
if [ -n "${SYSROOT:-}" ]; then nix hash path "$SYSROOT" > "$EVIDENCE/sdk-hash.txt"; fi
if [[ "$TEST_SCOPE" = classic-clean || "$TEST_SCOPE" = isim-device ]] && [ -n "${SYSROOT:-}" ] && [ "$SCOPE" != compile-only ]; then
  for stub in "$SYSROOT/usr/lib/libSystem.tbd" "$SYSROOT/lib/libSystem.tbd"; do
    if [ -f "$stub" ]; then cp -L "$stub" "$EVIDENCE/classic-original.tbd"; break; fi
  done
fi
if [ "$TEST_SCOPE" = isim-device ] && [ -f "$EVIDENCE/classic-original.tbd" ]; then
  # No inferred ARM64 exports: retarget only existing plain ARM64
  # simulator entries in the original candidate's own stub.
  python3 - "$EVIDENCE" <<'PY'
import pathlib,re,sys
d=pathlib.Path(sys.argv[1])
p=d/'classic-original.tbd'
text=p.read_text()
print("Original iSim stub header:", "\n".join(text.splitlines()[:12]))
def replace(m):
    entries=[x.strip() for x in m.group(2).split(',') if x.strip()]
    if 'arm64-ios-simulator' not in entries: return m.group(0)
    entries=list(dict.fromkeys('arm64-ios' if x=='arm64-ios-simulator' else x for x in entries))
    return m.group(1)+'[ '+', '.join(entries)+' ]'
changed=re.sub(r'(?m)(\btargets:[ \t]*)\[([^\]]+)\]',replace,text)
if changed!=text:
    (d/'classic-retargeted.tbd').write_text(changed)
    print("Retargeted actual ARM64 simulator declarations only")
else:
    print("No ARM64 simulator declarations to retarget; preserve original stub")
PY
  if [ -f "$EVIDENCE/classic-retargeted.tbd" ]; then
    diff -u "$EVIDENCE/classic-original.tbd" "$EVIDENCE/classic-retargeted.tbd" > "$EVIDENCE/device-input.diff" || test "$?" = 1
  fi
fi
status=0
while IFS= read -r app; do
  out="$EVIDENCE/$app"
  mkdir -p "$out"
  export APP="$app" OUT="$out"
  rc=0
  bash -euc '
    jq -e --arg app "$APP" ".refs[\$app]" "$PLAN" > "$OUT/reference.json"
    nix flake prefetch --json "$(jq -er .source "$OUT/reference.json")" > "$OUT/source-prefetch.json"
    jq -er .hash "$OUT/source-prefetch.json" > "$OUT/source-hash.txt"
    source=$(jq -er .storePath "$OUT/source-prefetch.json")
    executable=$(jq -er .executable "$OUT/reference.json")
    fixture=$(jq -er .file "$OUT/reference.json")
    plist=$(jq -er .plist "$OUT/reference.json")
    target="$TARGET"
    bundle="$RUNNER_TEMP/minimal-products/$APP/$executable.app"
    mkdir -p "$bundle"
    # Preserve the Handmade plist exactly. Bazel supplies a template:
    # resolve only its declared variables, with identical packaging on all hosts.
    if [ "$(jq -r .template "$OUT/reference.json")" = true ]; then
      sed -e "s/\$(PRODUCT_NAME)/$executable/g" -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/org.example.$executable/g" -e "s/\$(PRODUCT_BUNDLE_PACKAGE_TYPE)/AAPL/g" "$source/$plist" > "$bundle/Info.plist"
      python3 -c "import plistlib,sys; p=sys.argv[1]; d=plistlib.load(open(p,\"rb\")); d[\"CFBundleExecutable\"]=sys.argv[2]; plistlib.dump(d,open(p,\"wb\"))" "$bundle/Info.plist" "$executable"
    else
      cp "$source/$plist" "$bundle/Info.plist"
    fi
    chmod 644 "$bundle/Info.plist"
    flags=()
    while IFS= read -r flag; do flags+=("$flag"); done < <(jq -r ".flags[]" "$OUT/reference.json")
    cd "$source"
    # Compile separately to preserve diagnostic object evidence even when linking fails.
    profile=()
    profile_name=optimized
    if [ "$APP" = handmade-c ]; then profile_name=unoptimized-strong; fi
    while IFS= read -r flag; do profile+=("$flag"); done < <(nix eval --json --file "$GITHUB_WORKSPACE/minimal-build-profiles.nix" "$profile_name" | jq -r ".[]")
    metadata=()
    while IFS= read -r flag; do metadata+=("$flag"); done < <(jq -r ".metadataFlags[]" "$PROFILE_JSON")
    open_link=()
    while IFS= read -r flag; do open_link+=("$flag"); done < <(jq -r ".openLinkFlags[]" "$PROFILE_JSON")
    unsigned=()
    while IFS= read -r flag; do unsigned+=("$flag"); done < <(jq -r ".unsignedFlags[]" "$PROFILE_JSON")
    common=(-target "$target" "${profile[@]}")
    compile=()
    link=()
    driver=(clang)
    case "$ADAPTER" in
      isim|generated|padmint)
        common+=(-isysroot "$SYSROOT" -F "$SYSROOT/System/Library/Frameworks")
        link+=("${open_link[@]}" --ld-path="$(command -v ld64.lld)" "${unsigned[@]}")
        if [ "$ADAPTER" = isim ]; then link+=(-L "$SYSROOT/usr/lib/swift"); fi
        ;;
      graphics)
        # Use the same pinned Clang/LLD as iSim and apple-sdk-gen.
        # The old Zig driver rejects -no_adhoc_codesign.
        common+=(-isysroot "$SYSROOT" -isystem "$SYSROOT/include" -isystem "$DARWIN_INCLUDE" -F "$SYSROOT/Frameworks")
        link+=("${open_link[@]}" --ld-path="$(command -v ld64.lld)" "${unsigned[@]}" -L "$SYSROOT/lib")
        ;;
      zig)
        driver=(zig cc)
        if [[ "$target" == *simulator ]]; then ztarget=x86_64-ios.17.0-simulator; else ztarget=aarch64-ios.17.0; fi
        common=(-target "$ztarget" "${profile[@]}")
        link+=("${unsigned[@]}")
        ;;
      touchhle)
        common+=(-isysroot "$SYSROOT" -B"$SYSROOT/usr/bin" -Wno-incompatible-sysroot -mlinker-version=253 -mfpu=vfpv2)
        ;;
      omarchy-headers)
        driver=(bash "$SOURCE/sdk-free/cc.sh")
        export NOSDK_SYSROOT="$SYSROOT" SDKFREE_CLANG="$(command -v clang)" NOSDK_MIN=17.0
        common=("${profile[@]}")
        ;;
      gamepack-headers)
        common+=(-nostdinc -isystem "$(clang -print-resource-dir)/include" -isystem "$SYSROOT")
        ;;
      kuna-headers)
        common+=(-isysroot "$SYSROOT")
        ;;
    esac
    if [ "$APP" = handmade-c ]; then
      if [ "$ADAPTER" != zig ] && [ "$ADAPTER" != touchhle ]; then common+=("${metadata[@]}"); fi
      printf "%s\n" "${common[@]}" > "$OUT/actual-flags.txt"
    fi
    # Framework link options are excluded from the compile-only stage.
    for flag in "${flags[@]}"; do case "$flag" in -fobjc-*|-fblocks) compile+=("$flag");; esac; done
    "${driver[@]}" "${common[@]}" "${compile[@]}" -c "$fixture" -o "$OUT/main.o"
    echo 0 > "$OUT/compile.exit"
    bash "$GITHUB_WORKSPACE/scripts/record-compiled-object.sh" "$OUT"
    # Diagnostics only: explicitly align SDK metadata and stack protection
    # at compile time, without rewriting objects or changing the baseline.
    if [[ "$ADAPTER" = graphics || "$ADAPTER" = omarchy-headers ]]; then
      diag=(-Xclang -target-sdk-version=26.0 -fstack-protector-strong)
      printf "%s\n" "${diag[@]}" > "$OUT/aligned-flags.txt"
      llvm-objdump --macho --private-headers "$OUT/main.o" > "$OUT/object-headers.txt"
      llvm-objdump --macho --disassemble "$OUT/main.o" > "$OUT/object-disassembly.txt"
      diagnostic=0
      "${driver[@]}" "${common[@]}" "${compile[@]}" "${diag[@]}" -c "$fixture" -o "$OUT/aligned.o" > "$OUT/aligned.log" 2>&1 || diagnostic=$?
      echo "$diagnostic" > "$OUT/aligned.exit"
      if [ "$diagnostic" = 0 ]; then
        (cd "$OUT" && sha256sum aligned.o > aligned.sha256)
        llvm-objdump --macho --private-headers "$OUT/aligned.o" > "$OUT/aligned-headers.txt"
        llvm-objdump --macho --disassemble "$OUT/aligned.o" > "$OUT/aligned-disassembly.txt"
        llvm-nm -u "$OUT/aligned.o" > "$OUT/aligned-imports.txt"
      fi
      # Capture IR and preprocessed inputs to explain optimizer decisions.
      # Additional objects are diagnostics, never the qualification payload.
      if [ "$APP" = handmade-c ]; then
        "${driver[@]}" "${common[@]}" "${compile[@]}" "${diag[@]}" -E "$fixture" > "$OUT/preprocessed.i" 2> "$OUT/preprocess.log" || true
        "${driver[@]}" "${common[@]}" "${compile[@]}" "${diag[@]}" -S -emit-llvm "$fixture" -o "$OUT/optimized.ll" > "$OUT/ir.log" 2>&1 || true
        for profile in unoptimized-strong optimized-all unoptimized-all; do
          extra=()
          while IFS= read -r flag; do extra+=("$flag"); done < <(nix eval --json --file "$GITHUB_WORKSPACE/minimal-build-profiles.nix" "$profile" | jq -r ".[]")
          diagnostic=0
          "${driver[@]}" "${common[@]}" "${compile[@]}" "${diag[@]}" "${extra[@]}" -c "$fixture" -o "$OUT/$profile.o" > "$OUT/$profile.log" 2>&1 || diagnostic=$?
          echo "$diagnostic" > "$OUT/$profile.exit"
          if [ "$diagnostic" = 0 ]; then
            (cd "$OUT" && sha256sum "$profile.o" > "$profile.sha256")
            llvm-objdump --macho --disassemble "$OUT/$profile.o" > "$OUT/$profile-disassembly.txt"
            llvm-nm -u "$OUT/$profile.o" > "$OUT/$profile-imports.txt"
          fi
        done
      fi
    fi
    if [ "$SCOPE" = compile-only ]; then
      echo "No standalone link: upstream supplies headers/module controls only."
      exit 0
    fi
    if [ "$APP" = handmade-c ] && [[ "$ADAPTER" == isim || "$ADAPTER" == graphics || "$ADAPTER" == padmint || "$ADAPTER" == generated ]]; then
      lane=device; if [[ "$target" == *simulator ]]; then lane=simulator; fi
      test "$target" = "$(jq -er ".targets.$lane" "$PROFILE_JSON")"
      while IFS= read -r flag; do link+=("$flag"); done < <(jq -r ".platformFlags.$lane[]" "$PROFILE_JSON")
    fi
    # Link directly from source, matching the existing cross-host baseline.
    # iSim device diagnostics: retain actual import list, declared stub targets
    # and driver command without inventing device exports or changing inputs.
    if [ "$TEST_SCOPE" = isim-device ] && [ "$APP" = handmade-c ]; then
      llvm-nm -u "$OUT/main.o" > "$OUT/device-object-imports.txt"
      if [ -f "$EVIDENCE/classic-original.tbd" ]; then
        grep -E "^[[:space:]]*(-[[:space:]]*)?targets:" "$EVIDENCE/classic-original.tbd" > "$OUT/device-stub-targets.txt" || true
        if grep -Eq "(^|[^[:alnum:]_-])arm64-ios([^[:alnum:]_-]|$)" "$OUT/device-stub-targets.txt"; then
          echo declared-device-target > "$OUT/device-stub-status.txt"
        else
          echo no-declared-arm64-device-target > "$OUT/device-stub-status.txt"
        fi
      else
        echo missing-original-stub > "$OUT/device-stub-status.txt"
      fi
      "${driver[@]}" "${common[@]}" "${link[@]}" "$fixture" "${flags[@]}" -### -o "$bundle/$executable" > "$OUT/device-link-command.txt" 2>&1 || true
      cat "$OUT/device-stub-status.txt"
    fi
    link_rc=0
    "${driver[@]}" "${common[@]}" "${link[@]}" "$fixture" "${flags[@]}" -o "$bundle/$executable" || link_rc=$?
    echo "$link_rc" > "$OUT/link.exit"
    test "$link_rc" = 0
    test -s "$bundle/$executable"
    echo 0 > "$OUT/link.exit"
    chmod 755 "$bundle/$executable"
    llvm-objdump --macho --private-headers "$bundle/$executable" > "$OUT/macho.txt"
    llvm-objdump --macho --dylibs-used "$bundle/$executable" > "$OUT/dependencies.txt"
    bash "$GITHUB_WORKSPACE/scripts/check-unsigned-macho.sh" "$target" "$OUT/macho.txt" arch
    (cd "$bundle" && sha256sum "$executable" Info.plist) > "$OUT/files.sha256"
    bash "$GITHUB_WORKSPACE/scripts/package-canonical-app.sh" "$PROFILE_JSON" "$bundle" "$OUT"
    echo 0 > "$OUT/package.exit"
  ' > "$out/build.log" 2>&1 || rc=$?
  cat "$out/build.log"
  echo "$rc" > "$out/build.exit"
  if [ "$rc" != 0 ]; then status=1; fi
done < <(jq -r '.order[]' "$PLAN")
exit "$status"
