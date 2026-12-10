#!/usr/bin/env bash
source scripts/handmade-toolchain-common.sh
mkdir -p evidence
src=inputs/minidarwin
(cd "$src" && sha256sum -c SHA256SUMS)
(cd native/default && sha256sum -c SHA256SUMS)
test "$sourcehash" = "$(cat native/source-hash.txt)"
cmp "$src/main.o" native/main.o
cp native/default/payload.tar evidence/native.tar
printf '%s\n' "$profile" > evidence/profile.json
printf '%s\n' "$sourcehash" > evidence/source-hash.txt
cp "$src/no-binder.tbd" evidence/original.tbd
cp "$src/main.o" evidence/main.o
nix hash path "$src/sysroot" > evidence/sysroot.hash
(cd evidence && sha256sum main.o original.tbd sysroot.hash > inputs.sha256)
cc="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.clang-unwrapped")/bin/clang"
inspect="$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")"
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
linker="$(tail -n 1 evidence/linker-store.txt)/bin/ld64.lld"
"$linker" --version > evidence/linker-version.txt
# Keep the old metadata-aligned, binder-absent input intact.
lib=baseline/minidarwin/original-binder-absent/library
test -f "$lib/libSystem.tbd"
cp "$lib/libSystem.tbd" evidence/linked-input.tbd
(cd evidence && sha256sum linked-input.tbd >> inputs.sha256)
mkdir -p evidence/native
tar -xf evidence/native.tar -C evidence/native
native_exe=evidence/native/handmade-ios.app/handmade-ios
printf 'variant\tstatus\tbyte-differences\tunwind-size\tload-commands-match\tlinkedit-vmsize\tindirect-table-match\n' > evidence/report.tsv
for variant in baseline unwind4 unwind8 unwind16 unwind32 page-linkedit stubs-first commands source-version combined4 combined8 combined16 combined32 local-encoding aligned-unwind sorted-symbols modern-unwind modern-unwind-symbols chained-empty-string modern-unwind-symbols-chained-empty-string postorder-trie bind-only-offset-pointers dylib-timestamp modern-plus-trie modern-plus-pointer modern-plus-timestamp modern-all-layout; do
  d="evidence/$variant"; mkdir -p "$d/handmade-ios.app"
  cp "$app/handmade-ios.app/Info.plist" "$d/handmade-ios.app/"
  unset CG_COMPACT_LAST_UNWIND CG_PAGE_LINKEDIT CG_STUBS_FIRST CG_MODERN_COMMAND_ORDER CG_SOURCE_VERSION CG_LOCAL_SINGLETON_ENCODINGS CG_ALIGN_UNWIND_PAGE CG_SORT_SYMBOL_STRINGS CG_CHAINED_EMPTY_STRING CG_POSTORDER_TRIE CG_BIND_ONLY_OFFSET_POINTERS CG_MODERN_DYLIB_TIMESTAMP
  case "$variant" in
    unwind*) export CG_COMPACT_LAST_UNWIND="${variant#unwind}";;
    page-linkedit) export CG_PAGE_LINKEDIT=1;;
    stubs-first) export CG_STUBS_FIRST=1;;
    commands) export CG_MODERN_COMMAND_ORDER=1;;
    source-version) export CG_SOURCE_VERSION=1;;
    combined*) export CG_COMPACT_LAST_UNWIND="${variant#combined}" CG_PAGE_LINKEDIT=1 CG_STUBS_FIRST=1 CG_MODERN_COMMAND_ORDER=1 CG_SOURCE_VERSION=1;;
    chained-empty-string) export CG_CHAINED_EMPTY_STRING=1;;
    postorder-trie) export CG_POSTORDER_TRIE=1;;
    bind-only-offset-pointers) export CG_BIND_ONLY_OFFSET_POINTERS=1;;
    dylib-timestamp) export CG_MODERN_DYLIB_TIMESTAMP=1;;
    modern-plus-*|modern-all-layout)
      export CG_COMPACT_LAST_UNWIND=8 CG_PAGE_LINKEDIT=1 CG_STUBS_FIRST=1 CG_MODERN_COMMAND_ORDER=1 CG_SOURCE_VERSION=1 CG_LOCAL_SINGLETON_ENCODINGS=1 CG_ALIGN_UNWIND_PAGE=1 CG_SORT_SYMBOL_STRINGS=1 CG_CHAINED_EMPTY_STRING=1
      case "$variant" in
        modern-plus-trie) export CG_POSTORDER_TRIE=1;;
        modern-plus-pointer) export CG_BIND_ONLY_OFFSET_POINTERS=1;;
        modern-plus-timestamp) export CG_MODERN_DYLIB_TIMESTAMP=1;;
        modern-all-layout) export CG_POSTORDER_TRIE=1 CG_BIND_ONLY_OFFSET_POINTERS=1 CG_MODERN_DYLIB_TIMESTAMP=1;;
      esac;;
    local-encoding|aligned-unwind|sorted-symbols|modern-unwind|modern-unwind-symbols|modern-unwind-symbols-chained-empty-string)
      export CG_COMPACT_LAST_UNWIND=32 CG_PAGE_LINKEDIT=1 CG_STUBS_FIRST=1 CG_MODERN_COMMAND_ORDER=1 CG_SOURCE_VERSION=1
      case "$variant" in
        local-encoding) export CG_LOCAL_SINGLETON_ENCODINGS=1;;
        aligned-unwind) export CG_ALIGN_UNWIND_PAGE=1 CG_COMPACT_LAST_UNWIND=8;;
        sorted-symbols) export CG_SORT_SYMBOL_STRINGS=1;;
        modern-unwind|modern-unwind-symbols|modern-unwind-symbols-chained-empty-string) export CG_LOCAL_SINGLETON_ENCODINGS=1 CG_ALIGN_UNWIND_PAGE=1 CG_COMPACT_LAST_UNWIND=8;;
      esac
      if [[ "$variant" = modern-unwind-symbols* ]]; then export CG_SORT_SYMBOL_STRINGS=1; fi
      if [ "$variant" = modern-unwind-symbols-chained-empty-string ]; then export CG_CHAINED_EMPTY_STRING=1; fi;;
  esac
  extra=()
  if [[ "${LLD_VERSION:-21}" = 17 || "${LLD_VERSION:-21}" = 18 ]]; then
    extra=(-Wl,-fixup_chains)
  fi
  printf '%s\n' "${extra[@]}" > "$d/extra-link-flags.txt"
  env | grep '^CG_' | sort > "$d/experimental-switches.txt" || true
  if ! "$cc" -target "$TARGET" --ld-path="$linker" -nostdlib -isysroot "$PWD/$src/sysroot" "${unsigned[@]}" "-Wl,-platform_version,$platform,$deployment,$sdkversion" "${extra[@]}" -L "$lib" "$src/main.o" -lSystem -o "$d/handmade-ios.app/handmade-ios" > "$d/link.log" 2>&1 || ! package "$d"; then
    printf '%s\tfailed\t-\t-\t-\t-\t-\n' "$variant" >> evidence/report.tsv
    echo "LLVM ${LLD_VERSION:-21} $variant failed:"; head -n 12 "$d/link.log"
    continue
  fi
  if [ "$variant" = baseline ] && [ "${LLD_VERSION:-21}" = 21 ]; then
    # The patched build with all experiments off must reproduce the old LLD 21 output.
    cmp "$d/payload.tar" baseline/minidarwin/original-binder-absent/payload.tar
  fi
  diagnose "$d"
  python3 - "$variant" "$native_exe" "$d/handmade-ios.app/handmade-ios" <<'PY' >> evidence/report.tsv
import struct,sys
from pathlib import Path
variant, ref, candidate=sys.argv[1:]
def parse(b):
    off=32; cmds=[]; unwind=vm=None; indirect=None
    for _ in range(struct.unpack_from("<I",b,16)[0]):
        cmd,sz=struct.unpack_from("<II",b,off)
        cmds.append((cmd,sz))
        if cmd==0xb:
            i,n=struct.unpack_from("<II",b,off+56)
            indirect=b[i:i+4*n]
        if cmd==0x19:
            name,va,vs,fo,fs,mp,ip,ns,fl=struct.unpack_from("<16s4Q4I",b,off+8)
            if name.rstrip(b"\0")==b"__LINKEDIT": vm=vs
            pos=off+72
            for _ in range(ns):
                sn,sg,addr,size=struct.unpack_from("<16s16sQQ",b,pos)
                if sn.rstrip(b"\0")==b"__unwind_info": unwind=size
                pos+=80
        off+=sz
    return cmds,unwind,vm,indirect
a,b=Path(ref).read_bytes(),Path(candidate).read_bytes()
x,y=parse(a),parse(b)
diff=sum(i!=j for i,j in zip(a,b))+abs(len(a)-len(b))
print(variant,"success",diff,y[1],"yes" if x[0]==y[0] else "no",y[2],"yes" if x[3]==y[3] else "no",sep="\t")
PY
done
cat evidence/report.tsv | tee -a "$GITHUB_STEP_SUMMARY"
