#!/usr/bin/env bash
# New original native references for later independent non-LLVM relinks.
# No SDK files are uploaded. No third-party compiler/linker is built or run.
set -euo pipefail
umask 022
mkdir -p evidence/x86_64
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
xcodebuild -version > evidence/xcode.txt
sdk=macosx
root=$(xcrun --sdk "$sdk" --show-sdk-path)
version=$(xcrun --sdk "$sdk" --show-sdk-version)
cc=$(xcrun --sdk "$sdk" --find clang)
linker=$(xcrun --find ld)
"$linker" -version_details > evidence/linker.txt 2>&1 || "$linker" -v > evidence/linker.txt 2>&1
"$cc" --version > evidence/x86_64/compiler.txt
xcrun --sdk "$sdk" --show-sdk-build-version > evidence/x86_64/sdk-build.txt
printf '%s\n' x86_64-apple-macos10.13 "$version" > evidence/x86_64/profile.txt
case "${IMPORT_COUNT:-2}" in 2|3) ;; *) exit 2;; esac
printf '%s\n' "${IMPORT_COUNT:-2}" > evidence/import-count.txt
if [ "${IMPORT_COUNT:-2}" = 3 ]; then
cat > evidence/multi.c <<'SRC'
extern int getpid(void);
extern unsigned int getuid(void);
extern unsigned int getgid(void);
int main(void) { return getpid() + (int)getuid() + (int)getgid(); }
SRC
cat > evidence/multi.s <<'SRC'
.text
.globl _main
_main:
 pushq %rbp
 movq %rsp, %rbp
 pushq %rbx
 subq $8, %rsp
 callq _getpid
 movl %eax, %ebx
 callq _getuid
 addl %eax, %ebx
 callq _getgid
 addl %ebx, %eax
 addq $8, %rsp
 popq %rbx
 popq %rbp
 retq
SRC
else
cat > evidence/multi.c <<'SRC'
extern int getpid(void);
extern unsigned int getuid(void);
int main(void) { return getpid() + (int)getuid(); }
SRC
cat > evidence/multi.s <<'SRC'
.text
.globl _main
_main:
 pushq %rbp
 movq %rsp, %rbp
 pushq %rbx
 subq $8, %rsp
 callq _getpid
 movl %eax, %ebx
 callq _getuid
 addl %ebx, %eax
 addq $8, %rsp
 popq %rbx
 popq %rbp
 retq
SRC
fi
for kind in asm c; do
  d="evidence/x86_64/$kind"; mkdir -p "$d"
  if [ "$kind" = asm ]; then
    "$cc" -target x86_64-apple-macos10.13 -c evidence/multi.s -o "$d/main.o"
  else
    "$cc" -target x86_64-apple-macos10.13 -O2 -g0 -ffreestanding -fno-stack-protector -c evidence/multi.c -o "$d/main.o"
  fi
  (cd "$d" && shasum -a 256 main.o > object.sha256)
  for variant in executable executable-no-uuid; do
    o="$d/$variant"; mkdir -p "$o"
    cmd=("$linker" -arch x86_64 -platform_version macos 10.13 "$version" -no_adhoc_codesign "$d/main.o" -syslibroot "$root" -e _main -lSystem)
    if [ "$variant" = executable-no-uuid ]; then cmd+=(-no_uuid); fi
    cmd+=(-o "$o/multi")
    printf '%q ' "${cmd[@]}" > "$o/command.txt"
    "${cmd[@]}" > "$o/link.log" 2>&1
    echo 0 > "$o/link.exit"
    otool -l "$o/multi" > "$o/macho.txt"
    ! grep -q LC_CODE_SIGNATURE "$o/macho.txt"
    nm -u "$o/multi" > "$o/imports.txt"
    grep -w _getpid "$o/imports.txt"
    grep -w _getuid "$o/imports.txt"
    if [ "${IMPORT_COUNT:-2}" = 3 ]; then grep -w _getgid "$o/imports.txt"; fi
    (cd "$o" && shasum -a 256 multi > SHA256SUMS)
  done
done
