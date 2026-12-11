#!/usr/bin/env bash
# Diagnostic relinks: no LLVM compiler or linker execution, no object rewrites.
set -euo pipefail
source scripts/evidence-common.sh
mkdir -p evidence
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
tool=$(jq -er .id <<< "$TOOL_JSON")
printf '%s\n' "$TOOL_JSON" > evidence/tool.json
if [ -n "${MOLD_NIX_PROFILE:-}" ]; then
  test "$tool" = mold-completeuuid
  bash scripts/resolve-mold-package.sh "$MOLD_NIX_PROFILE"
  linker="$(cat evidence/package-path.txt)/bin/ld64.mold"
else
case "$tool" in
  cctools-classic|cctools-current)
    family=${tool#cctools-}
    download_pinned_artifact 48649629603 9cff58f43b66d5f39fbd0c7ebfcb48619c0850fe name cctools-nix-closure tool-cache
    download_pinned_artifact 48649629603 9cff58f43b66d5f39fbd0c7ebfcb48619c0850fe name cctools-nix-build-evidence tool-evidence
    expected=$(nix eval --impure --raw --file ci/cctools-packages.nix "$family.outPath")
    test "$expected" = "$(cat tool-evidence/$family.path)"
    nix copy --no-check-sigs --from "file://$PWD/tool-cache" "$expected" "$(cat tool-evidence/tapi.path)"
    sha256sum -c tool-evidence/$family.linker.sha256
    linker=$(find -L "$expected/bin" -maxdepth 1 -type f -name '*-ld' -print -quit)
    ;;
  mold-rust|mold-macho|mold-smalluuid|mold-legacylayout|mold-legacyimports|mold-legacyhelper|mold-legacymulti|mold-legacytriple|mold-arm64layout|mold-modernsimlayout|mold-arm64uuid|mold-modernuuid|mold-signeduuid|mold-kinduuid|mold-debuguuid|mold-completeuuid|qld)
    pin=$(jq -er .source <<< "$TOOL_JSON")
    nix flake prefetch --json "$pin" > evidence/source.json
    src="$RUNNER_TEMP/mold-src"; mkdir -p "$src"
    cp -a "$(jq -er .storePath evidence/source.json)/." "$src/"
    chmod -R u+w "$src"
    pkg=mold; if [ "$tool" != mold-rust ] && [ "$tool" != qld ]; then pkg=mold-macho-cli; fi
    if [ "$(jq -r '.completeContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
      old="$RUNNER_TEMP/uuid-incremental"; new="$RUNNER_TEMP/uuid-consolidated"
      mkdir -p "$old/macho" "$new/macho"
      cp "$src/macho/passes.rs" "$old/macho/"
      cp "$src/macho/passes.rs" "$new/macho/"
      for patch in small large signed kind debug; do
        python3 "scripts/patch-mold-$patch-uuid.py" "$old"
      done
      python3 scripts/patch-mold-content-uuid.py "$new" 1081520
      cmp "$old/macho/passes.rs" "$new/macho/passes.rs"
      sha256sum "$old/macho/passes.rs" "$new/macho/passes.rs" > evidence/uuid-source-parity.sha256
      python3 scripts/patch-mold-content-uuid.py "$src"
      sha256sum scripts/patch-mold-content-uuid.py > evidence/patch.sha256
    else
      if [ "$(jq -r '.smallContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        python3 scripts/patch-mold-small-uuid.py "$src"
        sha256sum scripts/patch-mold-small-uuid.py > evidence/patch.sha256
      fi
      if [ "$(jq -r '.largeContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        python3 scripts/patch-mold-large-uuid.py "$src"
        sha256sum scripts/patch-mold-large-uuid.py >> evidence/patch.sha256
      fi
      if [ "$(jq -r '.signedContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        python3 scripts/patch-mold-signed-uuid.py "$src"
        sha256sum scripts/patch-mold-signed-uuid.py >> evidence/patch.sha256
      fi
      if [ "$(jq -r '.kindContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        python3 scripts/patch-mold-kind-uuid.py "$src"
        sha256sum scripts/patch-mold-kind-uuid.py >> evidence/patch.sha256
      fi
      if [ "$(jq -r '.debugContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        python3 scripts/patch-mold-debug-uuid.py "$src"
        sha256sum scripts/patch-mold-debug-uuid.py >> evidence/patch.sha256
      fi
    fi
    if [ "$(jq -r '.legacyLayout // false' <<< "$TOOL_JSON")" = true ]; then
      python3 scripts/patch-mold-legacy-layout.py "$src"
      sha256sum scripts/patch-mold-legacy-layout.py >> evidence/patch.sha256
    fi
    if [ "$(jq -r '.legacyImports // false' <<< "$TOOL_JSON")" = true ]; then
      python3 scripts/patch-mold-legacy-imports.py "$src"
      sha256sum scripts/patch-mold-legacy-imports.py >> evidence/patch.sha256
    fi
    if [ "$(jq -r '.arm64Layout // false' <<< "$TOOL_JSON")" = true ]; then
      python3 scripts/patch-mold-arm64-small-layout.py "$src"
      sha256sum scripts/patch-mold-arm64-small-layout.py >> evidence/patch.sha256
    fi
    if [ "$(jq -r '.modernSimLayout // false' <<< "$TOOL_JSON")" = true ]; then
      python3 scripts/patch-mold-modern-simulator-layout.py "$src"
      sha256sum scripts/patch-mold-modern-simulator-layout.py >> evidence/patch.sha256
    fi
    if [ "$(jq -r '.legacyHelper // false' <<< "$TOOL_JSON")" = true ]; then
      python3 scripts/patch-mold-legacy-helper.py "$src"
      sha256sum scripts/patch-mold-legacy-helper.py >> evidence/patch.sha256
    fi
    if [ "$(jq -r '.multiHelper // false' <<< "$TOOL_JSON")" = true ]; then
      python3 scripts/patch-mold-legacy-multi-helper.py "$src"
      sha256sum scripts/patch-mold-legacy-multi-helper.py >> evidence/patch.sha256
    fi
    if [ "$(jq -r '.tripleHelper // false' <<< "$TOOL_JSON")" = true ]; then
      python3 scripts/patch-mold-legacy-triple-helper.py "$src"
      sha256sum scripts/patch-mold-legacy-triple-helper.py >> evidence/patch.sha256
    fi
    if [ "${UUID_HANDMADE_STUB_ALIGN:-0}" = 1 ]; then
      python3 scripts/patch-mold-modern-stub-alignment.py "$src"
      sha256sum scripts/patch-mold-modern-stub-alignment.py >> evidence/patch.sha256
    fi
    if [ "${UUID_HANDMADE_UNWIND:-0}" = 1 ]; then
      python3 scripts/patch-mold-modern-single-unwind.py "$src"
      sha256sum scripts/patch-mold-modern-single-unwind.py >> evidence/patch.sha256
    fi
    if [ "${APPLE_METADATA_COMPAT:-0}" = 1 ]; then
      python3 scripts/patch-apple-metadata-compat.py "$src" "$tool" evidence
      sha256sum scripts/patch-apple-metadata-compat.py ci/apple-metadata-compatibility.json >> evidence/patch.sha256
    fi
    rustenv=("$nixpkgs#rustc" "$nixpkgs#cargo" "$nixpkgs#pkg-config" "$nixpkgs#cmake")
    if [ "$(uname -s)" = Linux ]; then rustenv+=("$nixpkgs#gcc"); fi
    mkdir -p "$RUNNER_TEMP/linker-bin"
    if [ "$tool" = qld ]; then
      (cd "$src" && nix shell "${rustenv[@]}" -c cargo build --locked --release --bin qld)
      linker="$RUNNER_TEMP/linker-bin/ld64.qld"
      ln -s "$src/target/release/qld" "$linker"
    else
      (cd "$src" && nix shell "${rustenv[@]}" -c cargo build --locked --release -p "$pkg" --no-default-features --features macho-arm64,macho-x86_64)
      linker="$RUNNER_TEMP/linker-bin/ld64.mold"
      ln -s "$src/target/release/mold" "$linker"
    fi
    ;;
  zig-native)
    zig=$(nix build --no-link --print-out-paths "$nixpkgs#zig")
    linker="$zig/bin/zig"
    "$linker" version > evidence/zig-version.txt
    "$linker" build-exe --help > evidence/zig-build-exe-help.txt
    grep -F -- "-fno-lld" evidence/zig-build-exe-help.txt
    ;;
  *) exit 2;;
esac
fi
test -x "$linker"
sha256sum "$(readlink -f "$linker")" > evidence/linker.sha256
{ "$linker" --version || "$linker" -v || true; } > evidence/linker-version.txt 2>&1
if [ "${HANDMADE_FRESH_MOLD:-0}" = 1 ]; then
  for target in arm64-apple-ios17.0 x86_64-apple-ios17.0-simulator; do
    TARGET="$target" bash scripts/run-handmade-fresh-mold.sh "$linker"
  done
  exit
fi
if [ -n "${HANDMADE_METADATA_ROUTE:-}" ]; then
  bash scripts/run-handmade-metadata-route.sh "$linker"
  exit
fi
if [ "${UUID_HANDMADE_RELINK:-0}" = 1 ]; then
  bash scripts/run-handmade-mold-content-uuid.sh "$linker"
  exit
fi
# Shared independent assembler build for both C and assembly controls.
build_rsasm() {
  local objdir=$1 rsasmSrc
  nix flake prefetch --json github:KarpelesLab/rsasm/19bdabcc946f716dfc35465e8b6d586b6d9b45e6 > "$objdir/assembler-source.json"
  rsasmSrc="$RUNNER_TEMP/rsasm-src"
  if [ ! -x "$rsasmSrc/target/release/rsasm" ]; then
    mkdir -p "$rsasmSrc"
    cp -a "$(jq -er .storePath "$objdir/assembler-source.json")/." "$rsasmSrc/"
    chmod -R u+w "$rsasmSrc"
    (cd "$rsasmSrc" && nix shell "$nixpkgs#rustc" "$nixpkgs#cargo" "$nixpkgs#gcc" -c sh -c 'if [ ! -f Cargo.lock ]; then cargo generate-lockfile; fi; cargo build --locked --release --no-default-features --features x86,aarch64')
  fi
  assembler="$rsasmSrc/target/release/rsasm"
  cp "$rsasmSrc/Cargo.lock" "$objdir/assembler.Cargo.lock"
  sha256sum "$objdir/assembler.Cargo.lock" | cut -d' ' -f1 > "$objdir/assembler-lock.sha256"
}
while IFS= read -r profile; do
  id=$(jq -er .id <<< "$profile"); leaf=$(jq -er .leaf <<< "$profile")
  d="evidence/$id"; mkdir -p "$d"
  printf '%s\n' "$profile" > "$d/profile.json"
  for mode in native linux; do
    run=$(jq -er ".${mode}Run" <<< "$profile")
    commit=$(jq -er ".${mode}Commit" <<< "$profile")
    prefix="minimal-macho-$mode"
    if [ "$mode" = native ]; then prefix=$(jq -r '.nativeArtifactPrefix // "minimal-macho-native"' <<< "$profile"); fi
    download_pinned_artifact "$run" "$commit" name "$prefix-$REPLICA" "inputs/$id/$mode"
  done
  while IFS= read -r arch; do
    n="inputs/$id/native/$arch"; l="inputs/$id/linux/$arch"
    cmp "$n/profile.txt" "$l/profile.txt"
    (cd "$l" && sha256sum -c stub.sha256)
    sdk=$(sed -n '2p' "$n/profile.txt")
    platform=$(jq -r '.platform // "macos"' <<< "$profile"); minimum=$(jq -r '.minimum // "10.13"' <<< "$profile")
    if [ "$id" = modern ]; then
      platform=ios; minimum=17.0
      if [ "$arch" = x86_64 ]; then platform=ios-simulator; fi
    fi
    # Recover exactly the public SDK root used to prepare the archived stub.
    # The classic linker resolves reexported companion libraries via syslibroot.
    mkdir -p "$d/$arch"
    bash scripts/resolve-prepared-sdk.sh minidarwin "$arch" "$d/$arch/release.json"
    key=$(jq -r '.sdkKey // "original"' <<< "$profile"); if [ "$id" = modern ]; then key=retargeted; fi
    root=$(jq -er ".$key" "$d/$arch/release.json.sdk.json")
    test "$(jq -er ".${key}Hash" "$d/$arch/release.json.sdk.json")" = "$(jq -er ".${key}Hash" "$l/release.json.sdk.json")"
    for kind in $(jq -r '(.sources // ["asm","c"])[]' <<< "$profile"); do
      (cd "$n/$kind" && sha256sum -c object.sha256)
      mkdir -p "$d/$arch/$kind"
      object="$l/$kind/main.o"; origin=independently-compiled-linux
      if [ "$(jq -r '.freshNasm // false' <<< "$profile")" = true ]; then
        test "$arch:$kind" = x86_64:asm
        nasm="$(nix build --no-link --print-out-paths "$nixpkgs#nasm")/bin/nasm"
        objdir="$d/$arch/$kind"
        "$nasm" -v > "$objdir/assembler.txt"
        sha256sum "$nasm" | cut -d' ' -f1 > "$objdir/assembler-digest.txt"
        {
          printf 'bits 64\nsection .text align=1\nglobal _main\n'
          case "$id" in
            macos) printf '_main:\n xor eax,eax\n ret\n';;
            macos-holdout) printf '_main:\n mov eax,37\n ret\n';;
            imported) printf 'extern _getpid\n_main:\n jmp _getpid\n';;
            macos-multi) printf 'extern _getpid, _getuid\n_main:\n push rbp\n mov rbp,rsp\n push rbx\n sub rsp,byte 8\n call _getpid\n mov ebx,eax\n call _getuid\n add eax,ebx\n add rsp,byte 8\n pop rbx\n pop rbp\n ret\n';;
            macos-triple) printf 'extern _getpid, _getuid, _getgid\n_main:\n push rbp\n mov rbp,rsp\n push rbx\n sub rsp,byte 8\n call _getpid\n mov ebx,eax\n call _getuid\n add ebx,eax\n call _getgid\n add eax,ebx\n add rsp,byte 8\n pop rbx\n pop rbp\n ret\n';;
            *) exit 2;;
          esac
        } > "$objdir/main.asm"
        object="$objdir/fresh.o"; origin=fresh-nasm
        "$nasm" -f macho64 "$objdir/main.asm" -o "$object"
        (cd "$objdir" && sha256sum main.asm fresh.o > fresh-inputs.sha256)
      elif [ "$(jq -r '.freshRsasm // false' <<< "$profile")" = true ]; then
        test "$kind" = asm
        case "$arch" in arm64|x86_64) ;; *) exit 2;; esac
        objdir="$d/$arch/$kind"
        build_rsasm "$objdir"
        cp "inputs/$id/native/$arch.s" "$objdir/main.s"
        object="$objdir/fresh.o"; origin=fresh-rsasm
        sha256sum "$assembler" | cut -d' ' -f1 > "$objdir/assembler-digest.txt"
        "$assembler" -a "$(head -n1 "$n/profile.txt")" -f macho -o "$object" "$objdir/main.s" > "$objdir/assembler.log" 2>&1 || { cat "$objdir/assembler.log"; exit 1; }
        test "$(od -An -tx1 -N4 "$object" | tr -d ' \n')" = cffaedfe
        (cd "$objdir" && sha256sum main.s fresh.o > fresh-inputs.sha256)
      elif [ "$(jq -r '.freshCproc // false' <<< "$profile")" = true ]; then
        test "$kind" = c
        case "$arch" in x86_64) frontendTarget=x86_64-sysv; backendTarget=amd64_apple;; arm64) frontendTarget=aarch64; backendTarget=arm64_apple;; *) exit 2;; esac
        objdir="$d/$arch/$kind"
        cprocPin=$(jq -er .cprocSource <<< "$profile")
        nix flake prefetch --json "$cprocPin" > "$objdir/cproc-source.json"
        cprocSrc="$RUNNER_TEMP/cproc-src"
        if [ ! -x "$cprocSrc/cproc-qbe" ]; then
          mkdir -p "$cprocSrc"
          cp -a "$(jq -er .storePath "$objdir/cproc-source.json")/." "$cprocSrc/"
          chmod -R u+w "$cprocSrc"
          (cd "$cprocSrc" && nix shell "$nixpkgs#gcc" "$nixpkgs#gnumake" -c make cproc-qbe CC=gcc CFLAGS=-O2)
        fi
        if [ "$(jq -r '.qbeGo // false' <<< "$profile")" = true ]; then
          nix flake prefetch --json github:ugurkorkmaz/qbe-go/8f49bfd8adcefb817e670c7c584447e4e1db088c > "$objdir/qbe-source.json"
          goSrc="$RUNNER_TEMP/qbe-go-src"
          qbe="$RUNNER_TEMP/qbe-go"
          if [ ! -x "$qbe" ]; then
            mkdir -p "$goSrc"
            cp -a "$(jq -er .storePath "$objdir/qbe-source.json")/." "$goSrc/"
            chmod -R u+w "$goSrc"
            (cd "$goSrc" && GOTOOLCHAIN=local GOPROXY=off CGO_ENABLED=0 nix shell "$nixpkgs#go" -c go build -trimpath -buildvcs=false -o "$qbe" ./cmd/qbe-go)
          fi
        elif [ "$(jq -r '.qbeRelease // "1.2"' <<< "$profile")" = 1.3 ]; then
          qbe="$(nix build --impure --no-link --print-out-paths --file ci/non-llvm-qbe.nix)/bin/qbe"
        else
          qbe="$(nix build --no-link --print-out-paths "$nixpkgs#qbe")/bin/qbe"
        fi
        assemblerKind=$(jq -r '.assembler // "yasm"' <<< "$profile")
        if [ "$assemblerKind" = rsasm ]; then
          build_rsasm "$objdir"
        else
          assembler="$(nix build --no-link --print-out-paths "$nixpkgs#yasm")/bin/yasm"
        fi
        sha256sum "$cprocSrc/cproc-qbe" "$qbe" "$assembler" | cut -d' ' -f1 > "$objdir/compiler-tools.sha256"
        cp "inputs/$id/native/$(jq -r '.cSource // "multi.c"' <<< "$profile")" "$objdir/main.c"
        # Header-free original C fixture; no Apple SDK or LLVM preprocessing.
        "$cprocSrc/cproc-qbe" -t "$frontendTarget" -o "$objdir/main.qbe" "$objdir/main.c"
        "$qbe" -t "$backendTarget" -o "$objdir/main.s" "$objdir/main.qbe" > "$objdir/qbe.log" 2>&1 || { cat "$objdir/qbe.log"; exit 1; }
        object="$objdir/fresh.o"; origin="fresh-cproc-qbe-$assemblerKind"
        if [ "$(jq -r '.qbeGo // false' <<< "$profile")" = true ]; then origin=fresh-cproc-qbego-rsasm; fi
        if [ "$assemblerKind" = rsasm ]; then
          "$assembler" -a "$(head -n1 "$n/profile.txt")" -f macho -o "$object" "$objdir/main.s" > "$objdir/assembler.log" 2>&1 || { cat "$objdir/assembler.log"; exit 1; }
        else
          "$assembler" -p gas -f macho64 -m amd64 -o "$object" "$objdir/main.s" > "$objdir/assembler.log" 2>&1 || { cat "$objdir/assembler.log"; exit 1; }
        fi
        test "$(od -An -tx1 -N4 "$object" | tr -d ' \n')" = cffaedfe
        (cd "$objdir" && sha256sum main.c main.qbe main.s fresh.o > fresh-inputs.sha256)
      elif [ "$(jq -r '.nativeObjectInput // false' <<< "$profile")" = true ]; then
        object="$n/$kind/main.o"; origin=archived-native-object
      else
        (cd "$l/$kind" && sha256sum -c object.sha256)
        cmp "$n/$kind/main.o" "$l/$kind/main.o"
      fi
      printf '%s\n' "$origin" > "$d/$arch/$kind/object-origin.txt"
      sha256sum "$object" | cut -d' ' -f1 > "$d/$arch/$kind/object-digest.txt"
      for variant in executable executable-no-uuid; do
        o="$d/$arch/$kind/$variant"; mkdir -p "$o"
        cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdk" -no_adhoc_codesign -e _main -syslibroot "$root" -L "$PWD/$l/library" "$PWD/$object" -lSystem)
        if [ "$id" = modern ]; then cmd+=(-fixup_chains); else cmd+=(-u dyld_stub_binder); fi
        # The unsigned size control is an explicit fixture-only profile.
        if [ "$(jq -r '.noEncryption // false' <<< "$profile")" = true ]; then cmd+=(-no_encryption); fi
        if [ "$variant" = executable-no-uuid ]; then cmd+=(-no_uuid); fi
        if [ "$tool" = zig-native ]; then
          test "$arch:$platform" = arm64:ios
          # Explicit native Mach-O linker; never fall back to LLD.
          # build-exe, unlike the clang-compatible cc frontend, accepts -fno-lld.
          # Capture the supported native driver options; do not silently drop controls.
          cmd=("$linker" build-exe -fno-lld -target "aarch64-ios.$minimum" --sysroot "$root" -L "$PWD/$l/library" "$PWD/$object" -lSystem)
          if grep -Fq -- "-fno-adhoc-codesign" evidence/zig-build-exe-help.txt; then cmd+=(-fno-adhoc-codesign); fi
          if [ "$(jq -r '.noEncryption // false' <<< "$profile")" = true ]; then cmd+=(-no_encryption); fi
          if [ "$variant" = executable-no-uuid ]; then cmd+=(-no_uuid); fi
        fi
        if [ "$tool" = zig-native ]; then cmd+=("-femit-bin=$o/$leaf"); else cmd+=(-o "$o/$leaf"); fi
        printf '%q ' "${cmd[@]}" > "$o/command.txt"
        rc=0; "${cmd[@]}" > "$o/link.log" 2>&1 || rc=$?
        echo "$rc" > "$o/link.exit"
        if [ "$rc" = 0 ] && [ -s "$o/$leaf" ]; then
          (cd "$o" && sha256sum "$leaf" > SHA256SUMS)
        else head -n 5 "$o/link.log"; fi
      done
      if [ "$(jq -r '.completeContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        test "$id:$kind" = modern:asm
        if [ ! -d inputs/uuid-multimeg ]; then
          download_pinned_artifact 48785639962 ed0297fac419c4ed6941ab00ee467443449a79ab name "native-uuid-multimeg-$REPLICA" inputs/uuid-multimeg
        fi
        for size in 2097152 8388608 16777216; do
          original="$PWD/inputs/uuid-multimeg/$arch-$platform/size$size"
          (cd "$original" && sha256sum -c object.sha256)
          input="$PWD/$d/$arch/$kind/large-size$size"
          mkdir -p "$input"
          cp "$original/main.o" "$input/main.o"
          (cd "$input" && sha256sum main.o > object.sha256)
          for mode in unsigned signed; do
            o="$input/$mode"; mkdir -p "$o"
            signing=-no_adhoc_codesign
            if [ "$mode" = signed ]; then signing=-adhoc_codesign; fi
            cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdk" "$signing" -syslibroot "$root" -L "$PWD/$l/library" -fixup_chains -e _main "$input/main.o" -lSystem -o "$o/fixture")
            printf '%q ' "${cmd[@]}" > "$o/command.txt"
            rc=0; RC_UUID_SALT= "${cmd[@]}" > "$o/link.log" 2>&1 || rc=$?
            echo "$rc" > "$o/link.exit"
            if [ "$rc" = 0 ] && [ -s "$o/fixture" ]; then
              (cd "$o" && sha256sum fixture > SHA256SUMS)
            else cat "$o/link.log"; fi
          done
        done
      fi
      if [ "$(jq -r '.debugContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        test "$id:$kind" = modern:asm
        if [ ! -d inputs/debug-holdout ]; then
          download_pinned_artifact 48784049518 f80493f4e4daa7e0948fd9d97c2bb394a6ba6cd1 name "native-uuid-debug-holdout-$REPLICA" inputs/debug-holdout
        fi
        lane="$arch-$platform"
        for size in 0 49152; do
          original="$PWD/inputs/debug-holdout/$lane/size$size"
          (cd "$original" && sha256sum -c inputs.sha256)
          input="$PWD/$d/$arch/$kind/debug-size$size"
          mkdir -p "$input"
          cp "$original/debug.o" "$original/helper-debug.o" "$input/"
          touch -t 200001010000 "$input/debug.o"
          touch -t 201001010000 "$input/helper-debug.o"
          (cd "$input" && sha256sum debug.o helper-debug.o > inputs.sha256)
          for image in executable dylib bundle; do
            for mode in unsigned signed; do
              o="$input/$image-$mode"; mkdir -p "$o"
              signing=-no_adhoc_codesign
              if [ "$mode" = signed ]; then signing=-adhoc_codesign; fi
              cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdk" "$signing" -syslibroot "$root" -L "$PWD/$l/library" -fixup_chains -oso_prefix "$input/" "$input/debug.o" "$input/helper-debug.o" -lSystem)
              case "$image" in executable) cmd+=(-e _main);; dylib) cmd+=(-dylib -install_name /usr/lib/libuuid-fixture.dylib);; bundle) cmd+=(-bundle);; esac
              cmd+=(-o "$o/fixture")
              printf '%q ' "${cmd[@]}" > "$o/command.txt"
              rc=0; (unset ZERO_AR_DATE RC_UUID_SALT; "${cmd[@]}") > "$o/link.log" 2>&1 || rc=$?
              echo "$rc" > "$o/link.exit"
              if [ "$rc" = 0 ] && [ -s "$o/fixture" ]; then
                (cd "$o" && sha256sum fixture > SHA256SUMS)
              else cat "$o/link.log"; fi
            done
          done
        done
      fi
      if [ "$(jq -r '.kindContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        test "$id:$kind" = modern:asm
        for image in dylib bundle; do
          for mode in unsigned signed; do
            o="$d/$arch/$kind/$image-$mode"; mkdir -p "$o"
            signing=-no_adhoc_codesign
            if [ "$mode" = signed ]; then signing=-adhoc_codesign; fi
            cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdk" "$signing" -syslibroot "$root" -L "$PWD/$l/library" "$PWD/$object" -lSystem -fixup_chains)
            if [ "$image" = dylib ]; then cmd+=(-dylib -install_name /usr/lib/libuuid-fixture.dylib); else cmd+=(-bundle); fi
            cmd+=(-o "$o/$leaf")
            printf '%q ' "${cmd[@]}" > "$o/command.txt"
            rc=0; RC_UUID_SALT= "${cmd[@]}" > "$o/link.log" 2>&1 || rc=$?
            echo "$rc" > "$o/link.exit"
            if [ "$rc" = 0 ] && [ -s "$o/$leaf" ]; then
              (cd "$o" && sha256sum "$leaf" > SHA256SUMS)
            else cat "$o/link.log"; fi
          done
        done
      fi
      if [ "$(jq -r '.signedContentUuid // false' <<< "$TOOL_JSON")" = true ]; then
        test "$id:$kind" = modern:asm
        for mode in unsigned-salt signed signed-salt; do
          o="$d/$arch/$kind/$mode"; mkdir -p "$o"
          signing=-no_adhoc_codesign; salt=
          case "$mode" in signed*) signing=-adhoc_codesign;; esac
          case "$mode" in *salt) salt=uuid-control-A;; esac
          cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdk" "$signing" -e _main -syslibroot "$root" -L "$PWD/$l/library" "$PWD/$object" -lSystem -fixup_chains -o "$o/$leaf")
          printf '%s\n' "$salt" > "$o/salt.txt"
          printf '%q ' "${cmd[@]}" > "$o/command.txt"
          rc=0; RC_UUID_SALT="$salt" "${cmd[@]}" > "$o/link.log" 2>&1 || rc=$?
          echo "$rc" > "$o/link.exit"
          if [ "$rc" = 0 ] && [ -s "$o/$leaf" ]; then
            (cd "$o" && sha256sum "$leaf" > SHA256SUMS)
          else cat "$o/link.log"; fi
        done
      fi
    done
  done < <(jq -r '.archs[]' <<< "$profile")
done < <(nix eval --impure --json --file ci/non-llvm-minimal-plan.nix profiles | jq -c '.[]')
