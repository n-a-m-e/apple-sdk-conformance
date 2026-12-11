#!/usr/bin/env bash
# Native UUID domain controls for debug maps and distinct Mach-O output kinds.
set -euo pipefail
mkdir -p evidence
nix eval --json --file xcode-policy.nix toolchain > evidence/xcode-policy.json
bash scripts/select-official-xcode.sh evidence/xcode-policy.json iphoneos strict
ld=$(xcrun --find ld)
"$ld" -version_details > evidence/linker.txt 2>&1 || "$ld" -v > evidence/linker.txt 2>&1
unset RC_UUID_SALT
for lane in arm64-ios arm64-ios-simulator x86_64-ios-simulator; do
  case "$lane" in
    arm64-ios) arch=arm64; sdk=iphoneos; platform=ios; target=arm64-apple-ios17.0;;
    arm64-ios-simulator) arch=arm64; sdk=iphonesimulator; platform=ios-simulator; target=arm64-apple-ios17.0-simulator;;
    x86_64-ios-simulator) arch=x86_64; sdk=iphonesimulator; platform=ios-simulator; target=x86_64-apple-ios17.0-simulator;;
  esac
  root=$(xcrun --sdk "$sdk" --show-sdk-path)
  version=$(xcrun --sdk "$sdk" --show-sdk-version)
  cc=$(xcrun --sdk "$sdk" --find clang)
  for size in 0 49152; do
    d="$PWD/evidence/$lane/size$size"; mkdir -p "$d"
    printf 'int main(void) { return 0; }\nint exported(void) { return 37; }\n' > "$d/fixture.c"
    if [ "$size" != 0 ]; then
      printf 'const unsigned char payload[%s] = { [0 ... %s] = 90 };\n' "$size" "$((size-1))" >> "$d/fixture.c"
    fi
    # Independent native compiler invocations use reproducible logical source
    # paths; actual input object path variations remain intentional.
    "$cc" -target "$target" -isysroot "$root" -O0 -g0 -c "$d/fixture.c" -o "$d/plain.o"
    "$cc" -target "$target" -isysroot "$root" -O0 -g -fdebug-compilation-dir=/uuid-fixture -fdebug-prefix-map="$d"=/uuid-fixture -c "$d/fixture.c" -o "$d/debug.o"
    cp "$d/debug.o" "$d/alternate-debug-longer-name.o"
    touch -t 200001010000 "$d/debug.o"
    touch -t 202001010000 "$d/alternate-debug-longer-name.o"
    (cd "$d" && shasum -a 256 fixture.c plain.o debug.o alternate-debug-longer-name.o > inputs.sha256)
    for kind in executable dylib bundle; do
      for mode in plain debug debug-alternate debug-stripped signed; do
        out="$d/$kind/$mode"; mkdir -p "$out"
        cmd=("$ld" -arch "$arch" -platform_version "$platform" 17.0 "$version" -syslibroot "$root" -lSystem)
        case "$kind" in
          executable) cmd+=(-e _main);;
          dylib) cmd+=(-dylib -install_name /usr/lib/libuuid-fixture.dylib);;
          bundle) cmd+=(-bundle);;
        esac
        case "$mode" in
          signed) cmd+=(-adhoc_codesign);;
          *) cmd+=(-no_adhoc_codesign);;
        esac
        case "$mode" in
          debug) object="$d/debug.o";;
          debug-alternate) object="$d/alternate-debug-longer-name.o";;
          debug-stripped) object="$d/debug.o"; cmd+=(-S);;
          *) object="$d/plain.o";;
        esac
        # -oso_prefix makes paired absolute object paths independent of runner.
        # Its effect on the UUID is explicitly examined below.
        cmd+=(-oso_prefix "$d/" "$object" -o "$out/fixture")
        printf '%q ' "${cmd[@]}" > "$out/command.txt"
        rc=0; "${cmd[@]}" > "$out/link.log" 2>&1 || rc=$?
        echo "$rc" > "$out/link.exit"
        if [ "$rc" = 0 ]; then
          (cd "$out" && shasum -a 256 fixture > SHA256SUMS)
          xcrun nm -a -p "$out/fixture" > "$out/symbols.txt" || true
        else cat "$out/link.log"; fi
      done
    done
  done
done
