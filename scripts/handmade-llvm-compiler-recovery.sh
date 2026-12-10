#!/usr/bin/env bash
# Focused compiler diagnostics: pinned public headers, original source,
# unchanged Apple reference, independently rebuilt objects. Flag experiments
# are separate profiles, not canonical SDK qualification.
source scripts/handmade-toolchain-common.sh
mkdir -p evidence/variants
printf '%s\n' "$profile" > evidence/profile.json
printf '%s\n' "$sourcehash" > evidence/source-hash.txt
cmp native/profile.json evidence/profile.json
cmp native/source-hash.txt evidence/source-hash.txt
(cd native && sha256sum -c object.sha256)
cp native/main.o evidence/native.o
pin=$(nix eval --json --file handmade-c-toolchains.nix toolchains | jq -er --arg version "$VERSION" '.[] | select(.id == ("llvm"+$version)) | .nixpkgs')
printf '%s\n' "$pin" > evidence/compiler-pin.txt
cc="$(nix build --no-link --print-out-paths "$pin#llvmPackages_$VERSION.clang-unwrapped")/bin/clang"
"$cc" --version > evidence/compiler.txt
llvm=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.mine-darwin.source)" > evidence/header-source.json
headers=$(jq -er .storePath evidence/header-source.json)/sdk/include
nix hash path "$headers" > evidence/header-hash.txt
describe() {
  "$llvm/bin/llvm-readobj" --file-headers --sections --symbols --relocations --section-data "$1" | sed -E 's/^File: .*/File: object/'
}
describe evidence/native.o > evidence/native.structure.txt
printf 'variant\tvs-apple\tsha256\n' > evidence/report.tsv
for v in canonical frame-pointer leaf-frame-pointer omit-frame-pointer no-addrsig addrsig no-unwind unwind no-asynchronous-unwind protector-all protector-basic no-protector fast-isel no-fast-isel global-isel no-global-isel selectiondag-sp no-selectiondag-sp no-branch-fold no-block-placement no-branch-fold-fast-isel no-branch-fold-no-fast-isel no-selectiondag-sp-fast-isel no-selectiondag-sp-no-fast-isel no-metadata; do
  d="evidence/variants/$v"; mkdir -p "$d"; extra=(); meta=("${metadata[@]}")
  case "$v" in
    frame-pointer) extra=(-fno-omit-frame-pointer);;
    leaf-frame-pointer) extra=(-fno-omit-frame-pointer -mno-omit-leaf-frame-pointer);;
    omit-frame-pointer) extra=(-fomit-frame-pointer);;
    no-addrsig) extra=(-fno-addrsig);;
    addrsig) extra=(-faddrsig);;
    no-unwind) extra=(-fno-unwind-tables -fno-asynchronous-unwind-tables);;
    unwind) extra=(-funwind-tables -fasynchronous-unwind-tables);;
    no-asynchronous-unwind) extra=(-fno-asynchronous-unwind-tables);;
    protector-all) extra=(-fstack-protector-all);;
    protector-basic) extra=(-fstack-protector);;
    no-protector) extra=(-fno-stack-protector);;
    fast-isel) extra=(-mllvm -fast-isel=true);;
    no-fast-isel) extra=(-mllvm -fast-isel=false);;
    global-isel) extra=(-fglobal-isel);;
    no-global-isel) extra=(-fno-global-isel);;
    selectiondag-sp) extra=(-mllvm -enable-selectiondag-sp=true);;
    no-selectiondag-sp) extra=(-mllvm -enable-selectiondag-sp=false);;
    no-branch-fold) extra=(-mllvm -disable-branch-fold);;
    no-block-placement) extra=(-mllvm -disable-block-placement);;
    no-branch-fold-fast-isel) extra=(-mllvm -disable-branch-fold -mllvm -fast-isel=true);;
    no-branch-fold-no-fast-isel) extra=(-mllvm -disable-branch-fold -mllvm -fast-isel=false);;
    no-selectiondag-sp-fast-isel) extra=(-mllvm -enable-selectiondag-sp=false -mllvm -fast-isel=true);;
    no-selectiondag-sp-no-fast-isel) extra=(-mllvm -enable-selectiondag-sp=false -mllvm -fast-isel=false);;
    no-metadata) meta=();;
  esac
  printf '%s\n' "${flags[@]}" "${meta[@]}" "${extra[@]}" > "$d/flags.txt"
  if "$cc" -target "$TARGET" -nostdlibinc -isystem "$headers" "${flags[@]}" "${meta[@]}" "${extra[@]}" -c "$app/main.c" -o "$d/main.o" > "$d/compile.log" 2>&1; then
    (cd "$d" && sha256sum main.o > SHA256SUMS)
    describe "$d/main.o" > "$d/structure.txt"
    diff -u evidence/native.structure.txt "$d/structure.txt" > "$d/structure.diff" || test "$?" = 1
    printf '%s\t%s\t%s\n' "$v" "$(same "$d/main.o" evidence/native.o)" "$(cut -d' ' -f1 "$d/SHA256SUMS")" >> evidence/report.tsv
  else
    echo "LLVM $VERSION $v compilation error:"; head -n 12 "$d/compile.log"
    rm -f "$d/main.o"
    printf '%s\tcompile-failed\t-\n' "$v" >> evidence/report.tsv
  fi
done
cat evidence/report.tsv | tee -a "$GITHUB_STEP_SUMMARY"
echo 'Canonical object structure differences (diagnostic):'
if [ -f evidence/variants/canonical/structure.diff ]; then head -n 180 evidence/variants/canonical/structure.diff; fi
