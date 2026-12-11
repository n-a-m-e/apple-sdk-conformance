#!/usr/bin/env bash
# Independent minimal C/assembly compilation and original Mach-O linking.
# Preserve rejected library-free dylibs as controls. Relocatable linking
# needs no SDK libraries; dynamic executables use each platform's libSystem.
set -euo pipefail
umask 022
mkdir -p evidence
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
llvm=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.llvm")
objdump="$llvm/bin/llvm-objdump"
sdkversion=$(nix eval --raw --file minimal-build-profiles.nix handmade.sdkVersion)
if [ "$MODE" = native ]; then
  nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
  bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
  xcodebuild -version > evidence/xcode.txt
  linker=$(xcrun --find ld)
else
  test "$MODE" = linux
  linker="${SHARED_LLVM_PATH:?}/bin/ld64.lld"
  cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_22.clang-unwrapped")/bin/clang"
  source scripts/modern-layout-environment.sh
  env | grep '^CG_' | sort > evidence/layout-switches.txt
fi
{ "$linker" -v || "$linker" --version; } > evidence/linker.txt 2>&1
shasum -a 256 "$linker" > evidence/linker.sha256
printf 'int main(void) { return 0; }\n' > evidence/minimal.c
printf '.text\n.globl _main\n_main:\n mov w0, #0\n ret\n' > evidence/arm64.s
printf '.text\n.globl _main\n_main:\n xor %%eax, %%eax\n ret\n' > evidence/x86_64.s
rows=(arm64:ios:iphoneos x86_64:ios-simulator:iphonesimulator)
if [ "${MINIMAL_MACOS_LEGACY:-0}" = 1 ]; then rows=(x86_64:macos:macosx); fi
if [ "${MINIMAL_LEGACY_BINDER:-0}" = 1 ]; then
  test "$MODE" = linux && test "${MINIMAL_LEGACY:-0}" = 1
  if [ "${MINIMAL_MACOS_LEGACY:-0}" = 1 ]; then rows=(x86_64:macos:macosx); else rows=(arm64:ios:iphoneos); fi
fi
if [ "${MINIMAL_NO_ENCRYPTION_CONTROL:-0}" = 1 ]; then
  test "${MINIMAL_LEGACY:-0}" = 1
  test "${MINIMAL_MACOS_LEGACY:-0}" = 0
  rows=(arm64:ios:iphoneos)
fi
leaf=minimal
if [ "${MINIMAL_HOLDOUT:-0}" = 1 ]; then
  test "${MINIMAL_MACOS_LEGACY:-0}" = 1
  leaf=holdout
  printf 'int main(void) { return 37; }\n' > evidence/minimal.c
  printf '.text\n.globl _main\n_main:\n mov w0, #37\n ret\n' > evidence/arm64.s
  printf '.text\n.globl _main\n_main:\n mov $37, %%eax\n ret\n' > evidence/x86_64.s
fi
if [ "${MINIMAL_IMPORT_HOLDOUT:-0}" = 1 ]; then
  test "${MINIMAL_MACOS_LEGACY:-0}" = 1
  test "${MINIMAL_HOLDOUT:-0}" = 0
  leaf=imported
  printf 'extern int getpid(void);\nint main(void) { return getpid(); }\n' > evidence/minimal.c
  printf '.text\n.globl _main\n_main:\n jmp _getpid\n' > evidence/x86_64.s
fi
for row in "${rows[@]}"; do
  IFS=: read -r arch platform sdk <<< "$row"
  minimum=17.0
  variants=(executable executable-no-uuid dylib dylib-no-uuid dylib-system dylib-system-no-uuid relocatable)
  if [ "${MINIMAL_LEGACY:-0}" = 1 ]; then
    minimum=11.0
    if [ "$platform" = ios-simulator ]; then minimum=12.0; fi
    variants=(executable executable-no-uuid)
  fi
  if [ "$platform" = macos ]; then minimum=10.13; variants=(executable executable-no-uuid); fi
  if [ "${MINIMAL_METADATA_SWEEP:-0}" = 1 ]; then
    test "$MODE" = native
    variants=(executable executable-no-uuid executable-reproducible executable-legacy-env executable-nolib executable-sdk-zero dylib dylib-system bundle bundle-system relocatable static static-version preload classic-executable classic-legacy-executable)
  fi
  target="$arch-apple-ios$minimum"
  if [ "$platform" = macos ]; then target="$arch-apple-macos$minimum"; fi
  if [ "$platform" = ios-simulator ]; then target="$target-simulator"; fi
  dir="evidence/$arch"; mkdir -p "$dir"
  if [ "$platform" = macos ]; then
    if [ "$MODE" = native ]; then sdkversion=$(xcrun --sdk "$sdk" --show-sdk-version); else sdkversion=$(sed -n '2p' "native/$arch/profile.txt"); fi
    [[ "$sdkversion" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]
  fi
  printf '%s\n' "$target" "$sdkversion" > "$dir/profile.txt"
  if [ "$MODE" = native ]; then
    root=$(xcrun --sdk "$sdk" --show-sdk-path)
    test "$(xcrun --sdk "$sdk" --show-sdk-version)" = "$sdkversion"
    cc=$(xcrun --sdk "$sdk" --find clang)
    xcrun --sdk "$sdk" --show-sdk-build-version > "$dir/sdk-build.txt"
  else
    bash scripts/resolve-prepared-sdk.sh minidarwin "$arch" "$dir/release.json"
    if [ "$platform" = macos ]; then root=$(jq -er .original "$dir/release.json.sdk.json"); else root=$(jq -er .retargeted "$dir/release.json.sdk.json"); fi
    # Own public stub; align only the library's declared versions as an
    # explicit experimental input. Never copy a reference object or UUID.
    stub="$root/usr/lib/libSystem.tbd"
    if ! grep -q 'tbd-version:' "$stub"; then stub="$root/usr/lib/libSystem.B.tbd"; fi
    test -f "$stub"
    mkdir -p "$dir/library"
    cp -L "$stub" "$dir/original.tbd"
    ref="native/$arch/asm/executable/macho.txt"
    current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "$ref")
    compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "$ref")
    python3 scripts/align-libsystem-version.py "$dir/original.tbd" "$dir/library/libSystem.tbd" "$current" "$compat"
    if [ "${MINIMAL_LEGACY_BINDER:-0}" = 1 ]; then
      # MiniDarwin documents dyld_stub_binder as runtime-provided. Use its
      # existing explicit diagnostic adapter, not a reference export list.
      if ! grep -qw dyld_stub_binder "$dir/library/libSystem.tbd"; then
        cp "$dir/library/libSystem.tbd" "$dir/library-before-binder.tbd"
        python3 scripts/declare-runtime-binder.py "$dir/library-before-binder.tbd" "$dir/library/libSystem.tbd" "$target"
        diff -u "$dir/library-before-binder.tbd" "$dir/library/libSystem.tbd" > "$dir/binder.diff" || test "$?" = 1
      fi
    fi
    (cd "$dir" && shasum -a 256 original.tbd library/libSystem.tbd > stub.sha256)
  fi
  "$cc" --version > "$dir/compiler.txt"
  kinds=(asm c)
  if [ "${MINIMAL_METADATA_SWEEP:-0}" = 1 ]; then kinds=(asm); fi
  for kind in "${kinds[@]}"; do
    d="$dir/$kind"; mkdir -p "$d"
    if [ "$kind" = asm ]; then
      "$cc" -target "$target" -c "evidence/$arch.s" -o "$d/main.o"
    else
      "$cc" -target "$target" -O2 -g0 -ffreestanding -fno-stack-protector -c evidence/minimal.c -o "$d/main.o"
    fi
    (cd "$d" && shasum -a 256 main.o > object.sha256)
    for variant in "${variants[@]}"; do
      o="$d/$variant"; mkdir -p "$o"
      cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdkversion" -no_adhoc_codesign "$d/main.o")
      if [ "${MINIMAL_LEGACY:-0}" = 0 ] && [ "${MINIMAL_MACOS_LEGACY:-0}" = 0 ]; then cmd+=(-fixup_chains); fi
      case "$variant" in
        executable-nolib) cmd+=(-e _main);;
        executable*) cmd+=(-syslibroot "$root" -e _main)
          if [ "$MODE" = linux ]; then cmd+=(-L "$dir/library"); fi
          cmd+=(-lSystem);;
        dylib-system*) cmd+=(-dylib -install_name @rpath/minimal.dylib -syslibroot "$root")
          if [ "$MODE" = linux ]; then cmd+=(-L "$dir/library"); fi
          cmd+=(-lSystem);;
        dylib*) cmd+=(-dylib -install_name @rpath/minimal.dylib);;
        relocatable) partial_min=17.0; if [ "${MINIMAL_METADATA_SWEEP:-0}" = 1 ]; then partial_min="$minimum"; fi; cmd=("$linker" -r -arch "$arch" -platform_version "$platform" "$partial_min" "$sdkversion" "$d/main.o");;
        bundle) cmd+=(-bundle);;
        bundle-system) cmd+=(-bundle -syslibroot "$root" -lSystem);;
        static|static-version|preload)
          cmd=("$linker" -arch "$arch" -platform_version "$platform" "$minimum" "$sdkversion" -no_adhoc_codesign -e _main "$d/main.o")
          if [ "$variant" = preload ]; then cmd+=(-preload); else cmd+=(-static); fi
          if [ "$variant" = static-version ]; then cmd+=(-version_load_command); fi;;
        classic-executable|classic-legacy-executable) cmd+=(-syslibroot "$root" -e _main -lSystem);;
      esac
      case "$variant" in *-no-uuid) cmd+=(-no_uuid);; esac
      legacy=0
      if [ "${MINIMAL_METADATA_SWEEP:-0}" = 1 ]; then
        case "$variant" in
          classic-*) cmd+=(-ld_classic);;
          *) cmd+=(-ld_new);;
        esac
        case "$variant" in
          executable-reproducible) cmd+=(-reproducible);;
          executable-legacy-env|classic-legacy-executable) legacy=1;;
          executable-sdk-zero) cmd[6]=0.0;;
        esac
      fi
      if [ "${MINIMAL_LEGACY_BINDER:-0}" = 1 ]; then cmd+=(-u dyld_stub_binder); fi
      # Unsigned synthetic control only; never used by an application build.
      if [ "${MINIMAL_NO_ENCRYPTION_CONTROL:-0}" = 1 ]; then cmd+=(-no_encryption); fi
      if [ "${MINIMAL_ARM64_PAD_CONTROL:-0}" = 1 ]; then
        test "$MODE" = linux && test "$arch:$platform:$minimum" = arm64:ios:11.0
        test "${MINIMAL_NO_ENCRYPTION_CONTROL:-0}" = 1
        cmd+=(-headerpad 30)
      fi
      cmd+=(-o "$o/$leaf")
      printf '%q ' "${cmd[@]}" > "$o/command.txt"
      rc=0
      if [ "${MINIMAL_METADATA_SWEEP:-0}" = 1 ]; then
        (unset LD_FORCE_LEGACY_VERSION_LOAD_CMDS RC_UUID_SALT; if [ "$legacy" = 1 ]; then export LD_FORCE_LEGACY_VERSION_LOAD_CMDS=1; fi; "${cmd[@]}") > "$o/link.log" 2>&1 || rc=$?
      else
        "${cmd[@]}" > "$o/link.log" 2>&1 || rc=$?
      fi
      echo "$rc" > "$o/link.exit"
      if [ "$rc" = 0 ]; then
        "$objdump" --macho --private-headers "$o/$leaf" > "$o/macho.txt"
        if [ "${MINIMAL_METADATA_SWEEP:-0}" != 1 ]; then ! grep -q LC_CODE_SIGNATURE "$o/macho.txt"; fi
        if [ "${MINIMAL_NO_ENCRYPTION_CONTROL:-0}" = 1 ]; then ! grep -q LC_ENCRYPTION_INFO "$o/macho.txt"; fi
        (cd "$o" && shasum -a 256 "$leaf" > SHA256SUMS)
      else
        cat "$o/link.log"
      fi
    done
  done
done
