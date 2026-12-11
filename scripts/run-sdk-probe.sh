#!/usr/bin/env bash
# Original probe adapters. Diagnostic outputs, never application qualification.
set -e
case "$FAMILY:$SDK" in
  sdk:graphics-gd)
    cd "$SOURCE/cmd/gd/internal/builder/bundled"
    # Mirror upstream's macOS then iOS SDK overlay, in temporary storage only.
    mkdir -p "$RUNNER_TEMP/sysroot"
    cp -R macos/. "$RUNNER_TEMP/sysroot/"
    cp -R ios/. "$RUNNER_TEMP/sysroot/"
    cd ios-conformance
    zig_root=$(nix build --no-link --print-out-paths "$NIXPKGS#zig")
    darwin_header=$(find -L "$zig_root" -path "*/any-darwin-any/sys/types.h" -print -quit)
    test -n "$darwin_header"
    export DARWIN_INCLUDE="$(dirname "$(dirname "$darwin_header")")"
    nix shell "$NIXPKGS#python3" "$NIXPKGS#zig" -c bash -euc '
      python3 values_source.py ios
      python3 declarations_source.py ios
      zig version > "$EVIDENCE/compiler.txt"
      zig cc -target aarch64-ios.15.0 -fobjc-arc -fblocks \
        -isystem "$RUNNER_TEMP/sysroot/include" -isystem "$DARWIN_INCLUDE" -iframework "$RUNNER_TEMP/sysroot/Frameworks" \
        -S -o "$EVIDENCE/values.s" conformance.m
      python3 values_of.py "$EVIDENCE/values.s" > "$EVIDENCE/values.txt"
      test -s "$EVIDENCE/values.txt"
      cp conformance.m conformance2.m "$EVIDENCE/"
      sha256sum "$EVIDENCE/values.txt" | cut -d" " -f1 > "$EVIDENCE/result.sha256"
    '
    ;;
  sdk:apple-sdk-gen)
    cd "$SOURCE"
    # No Swift runtime download or Xcode input. Live public API responses
    # are not locked: this is a capability probe, not a qualification.
    nix shell --impure --expr 'let pkgs = import (builtins.getFlake (builtins.getEnv "NIXPKGS")) { system = "x86_64-linux"; }; in pkgs.python3.withPackages (p: [ p.httpx p.h2 ])' -c python3 -m tools.apple_sdk_gen \
      --sdk-version 26.2 --platforms ios --frameworks Foundation,UIKit,CoreFoundation,CoreGraphics,QuartzCore \
      --include-libc --output "$RUNNER_TEMP/generated"
    sysroot="$RUNNER_TEMP/generated/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk"
    test -d "$sysroot"
    nix hash path "$sysroot" > "$EVIDENCE/generated-sdk.narHash"
    nix flake archive --json --no-update-lock-file "$GITHUB_WORKSPACE" > "$RUNNER_TEMP/references.json"
    fixture="$(jq -er '.inputs.isim.path' "$RUNNER_TEMP/references.json")/isim/samples/HelloCounter/HelloCounter"
    # First retain the normal hosted compilation test. The generated
    # stdint.h uses include_next, but the SDK lacks a complete libc.
    # Diagnose further with Clang's own freestanding headers, without
    # changing the SDK or treating the diagnostic as a hosted pass.
    rc=0
    nix shell "$NIXPKGS#llvmPackages_22.clang-unwrapped" -c clang \
      -target arm64-apple-ios15.0 -isysroot "$sysroot" -F "$sysroot/System/Library/Frameworks" \
      -fobjc-arc -fblocks -fsyntax-only "$fixture/"*.m > "$EVIDENCE/hosted-compile.txt" 2>&1 || rc=$?
    cat "$EVIDENCE/hosted-compile.txt"
    echo "$rc" > "$EVIDENCE/hosted-compile.exit"
    if [ "$rc" != 0 ]; then
      diagnostic=0
      nix shell "$NIXPKGS#llvmPackages_22.clang-unwrapped" -c clang \
        -target arm64-apple-ios15.0 -isysroot "$sysroot" -F "$sysroot/System/Library/Frameworks" \
        -ffreestanding -fobjc-arc -fblocks -fsyntax-only "$fixture/"*.m > "$EVIDENCE/freestanding-compile.txt" 2>&1 || diagnostic=$?
      echo "$diagnostic" > "$EVIDENCE/freestanding-compile.exit"
      cat "$EVIDENCE/freestanding-compile.txt"
      # Separate compatibility diagnostic: use the existing pinned Zig
      # Darwin headers, not an Apple SDK or newly authored header.
      # Retain the original hosted failure and generated SDK unchanged.
      zig_root=$(nix build --no-link --print-out-paths "$NIXPKGS#zig")
      header=$(find -L "$zig_root" -path '*/any-darwin-any/sys/_symbol_aliasing.h' -print -quit)
      test -n "$header"
      overlay="$RUNNER_TEMP/zig-header-overlay"
      mkdir -p "$overlay/sys"
      cp "$header" "$overlay/sys/_symbol_aliasing.h"
      printf '%s\n' "$zig_root" > "$EVIDENCE/zig-package.txt"
      (cd "$overlay" && sha256sum sys/_symbol_aliasing.h) > "$EVIDENCE/zig-header.sha256"
      diagnostic=0
      nix shell "$NIXPKGS#llvmPackages_22.clang-unwrapped" -c clang \
        -target arm64-apple-ios15.0 -isysroot "$sysroot" -F "$sysroot/System/Library/Frameworks" \
        -isystem "$overlay" -fobjc-arc -fblocks -fsyntax-only "$fixture/"*.m > "$EVIDENCE/zig-single-header-compile.txt" 2>&1 || diagnostic=$?
      echo "$diagnostic" > "$EVIDENCE/zig-single-header-compile.exit"
      cat "$EVIDENCE/zig-single-header-compile.txt"
      exit "$rc"
    fi
    cp "$EVIDENCE/generated-sdk.narHash" "$EVIDENCE/result.sha256"
    ;;
  sdk:padmint)
    cd "$SOURCE"
    # Reuse the upstream SDK assembly and native-module integration test.
    # Do not publish the pinned fixture IPA, generated SDK or modified IPA.
    # Upstream retains verified completed downloads; retry a failed
    # network fetch using the same pinned source and work directory.
    for attempt in 1 2 3; do
      if nix shell "$NIXPKGS#python3" "$NIXPKGS#llvmPackages_21.clang-unwrapped" "$NIXPKGS#llvmPackages_21.llvm" "$NIXPKGS#llvmPackages_21.lld" "$NIXPKGS#cmake" "$NIXPKGS#ninja" -c python3 scripts/ios-module-probe.py "$RUNNER_TEMP/padmint-work"; then break; fi
      test "$attempt" != 3
    done
    module="$RUNNER_TEMP/padmint-work/build/libgame.dylib"
    test -s "$module"
    nix shell "$NIXPKGS#llvmPackages_21.llvm" -c llvm-objdump --macho --private-headers "$module" > "$EVIDENCE/macho.txt"
    sha256sum "$module" | cut -d" " -f1 > "$EVIDENCE/result.sha256"
    ;;
  sdk:touchhle)
    version=$(jq -er '.release' "$EVIDENCE/candidate.json")
    name=common-3.0.sdk-linux-x86_64.tar.gz
    gh api "repos/touchHLE/common-3.0-sdk/releases/tags/$version" > "$RUNNER_TEMP/release.json"
    digest=$(jq -er --arg n "$name" '.assets[] | select(.name == $n) | .digest | select(startswith("sha256:")) | sub("^sha256:";"")' "$RUNNER_TEMP/release.json")
    url=$(jq -er --arg n "$name" '.assets[] | select(.name == $n) | .browser_download_url' "$RUNNER_TEMP/release.json")
    curl --fail --location --retry 3 "$url" -o "$RUNNER_TEMP/$name"
    echo "$digest  $RUNNER_TEMP/$name" | sha256sum -c -
    echo "$version $digest" > "$EVIDENCE/sdk-release.txt"
    tar -xzf "$RUNNER_TEMP/$name" -C "$RUNNER_TEMP"
    sdk="$RUNNER_TEMP/common-3.0.sdk"
    test -f "$sdk/cmake/Toolchain/common-3.0.cmake"
    # Fetch the immutable fixture and its dependency separately.
    nix flake prefetch --json "$(jq -er '.fixture' "$EVIDENCE/candidate.json")" > "$EVIDENCE/fixture.json"
    nix flake prefetch --json "$(jq -er '.fixtureDependency' "$EVIDENCE/candidate.json")" > "$EVIDENCE/fixture-dependency.json"
    mkdir -p "$RUNNER_TEMP/zlib"
    cp -R "$(jq -er '.storePath' "$EVIDENCE/fixture.json")/." "$RUNNER_TEMP/zlib/"
    chmod -R u+w "$RUNNER_TEMP/zlib"
    mkdir -p "$RUNNER_TEMP/zlib/zlib-src"
    cp -R "$(jq -er '.storePath' "$EVIDENCE/fixture-dependency.json")/." "$RUNNER_TEMP/zlib/zlib-src/"
    unset GH_TOKEN
    nix shell "$NIXPKGS#cmake" "$NIXPKGS#ninja" "$NIXPKGS#llvmPackages_22.clang-unwrapped" "$NIXPKGS#llvmPackages_22.llvm" -c bash -euc '
      export CC=clang CXX=clang++
      clang --version > "$EVIDENCE/compiler.txt"
      cmake -S "$RUNNER_TEMP/zlib" -B "$RUNNER_TEMP/zlib-build" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$RUNNER_TEMP/common-3.0.sdk/cmake/Toolchain/common-3.0.cmake"
      cmake --build "$RUNNER_TEMP/zlib-build"
      module="$RUNNER_TEMP/zlib-build/libz.1.2.3.dylib"
      test -s "$module"
      llvm-objdump --macho --private-headers "$module" > "$EVIDENCE/macho.txt"
      sha256sum "$module" | cut -d" " -f1 > "$EVIDENCE/result.sha256"
    '
    ;;
  additional:omarchy)
    set -euo pipefail
    nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.omarchy.objc4)" > "$EVIDENCE/objc4-source.json"
    objc=$(jq -er .storePath "$EVIDENCE/objc4-source.json")
    sysroot="$RUNNER_TEMP/headers"
    mkdir -p "$sysroot/usr/include/objc"
    for h in objc.h objc-api.h NSObject.h NSObjCRuntime.h runtime.h message.h Protocol.h; do
      cp "$objc/runtime/$h" "$sysroot/usr/include/objc/"
    done
    cp "$objc/APPLE_LICENSE" "$sysroot/usr/include/objc/"
    cp -R "$SOURCE/sdk-free/headers/." "$sysroot/"
    chmod -R u+w "$sysroot"
    nix hash path "$sysroot" > "$EVIDENCE/headers.narHash"
    export NOSDK_SYSROOT="$sysroot"
    nix shell "$NIXPKGS#llvmPackages_22.clang-unwrapped" -c bash -euc '
      export SDKFREE_CLANG="$(command -v clang)" NOSDK_MIN=17.0
      "$SDKFREE_CLANG" --version > "$EVIDENCE/compiler.txt"
      for file in "$FIXTURE/"*.m; do
        bash "$SOURCE/sdk-free/cc.sh" -O2 -c "$file" -o "$OUTPUT/$(basename "$file" .m).o"
      done
    '
    ;;
  additional:tinygo-macos)
    cd "$SOURCE"
    nix shell "$NIXPKGS#llvmPackages_22.clang-unwrapped" "$NIXPKGS#llvmPackages_22.lld" "$NIXPKGS#gnumake" "$NIXPKGS#file" -c bash -euc '
      clang --version > "$EVIDENCE/compiler.txt"
      make test
      for name in hello socket spawn; do
        clang --target=arm64-apple-macos11 --sysroot=sysroot-macos-arm64 -fuse-ld=lld -O2 -o "$OUTPUT/$name" "$FIXTURE/$name.c"
      done
    '
    nix hash path sysroot-macos-arm64 > "$EVIDENCE/sysroot.narHash"
    ;;
  additional:osxcross-open)
    set -euo pipefail
    cd "$SOURCE"
    # The upstream generator embeds Git commit and date in its outputs.
    # Restore a real exact checkout instead of treating an archive as a Git repo.
    git init -q
    git remote add origin https://github.com/tpoechtrager/osxcross-open-sdk.git
    git fetch --depth=1 origin 82b266db60eb0053012a1c7fc0230386f2cf88de
    git reset --mixed FETCH_HEAD
    test -z "$(git status --porcelain)"
    # Upstream documents distro Clang on Ubuntu. Unlike a Nix
    # host wrapper it can target Darwin without injected Linux headers.
    export OPEN_SDK_CLANG=/usr/bin/clang
    test -x "$OPEN_SDK_CLANG"
    "$OPEN_SDK_CLANG" --version > "$EVIDENCE/compiler.txt"
    # GitHub runners install versioned Clang packages, not necessarily
    # the unversioned clang metapackage. Record the actual binary owner.
    clang_binary=$(readlink -f "$OPEN_SDK_CLANG")
    clang_package=$(dpkg-query -S "$clang_binary" | head -n 1 | sed 's/: .*//')
    test -n "$clang_package"
    dpkg-query -W "$clang_package" > "$EVIDENCE/host-clang-package.txt"
    sha256sum "$clang_binary" | awk '{print $1}' >> "$EVIDENCE/host-clang-package.txt"
    nix shell "$NIXPKGS#git" "$NIXPKGS#python3" "$NIXPKGS#perl" "$NIXPKGS#gnumake" "$NIXPKGS#flex" "$NIXPKGS#bison" "$NIXPKGS#llvmPackages_22.lld" "$NIXPKGS#llvmPackages_22.llvm" "$NIXPKGS#xz" "$NIXPKGS#gnutar" "$NIXPKGS#curl" "$NIXPKGS#coreutils" -c bash -euc '
      set -o pipefail
      bash make-open-sdk.sh --clang "$OPEN_SDK_CLANG" --core --macos 26.5 --tree-hash 2>&1 | tee "$EVIDENCE/generator.log"
    ' || {
      if [ -f build/build.log ]; then cp build/build.log "$EVIDENCE/generator-detail.log"; fi
      if [ -f build/stage-core/work/libsystem.errors ]; then
        cp build/stage-core/work/libsystem.errors "$EVIDENCE/libsystem.errors"
      fi
      exit 1
    }
    # The preceding command must succeed before inspecting the archive.
    test -s "$EVIDENCE/generator.log"
    mkdir "$RUNNER_TEMP/sysroot"
    archives=(out/MacOSX26.5-open-core-sdk-*.tar.xz)
    test "${#archives[@]}" = 1
    tar -xf "${archives[0]}" -C "$RUNNER_TEMP/sysroot"
    sysroot="$RUNNER_TEMP/sysroot/MacOSX26.5.sdk"
    test -d "$sysroot"
    nix hash path "$sysroot" > "$EVIDENCE/sysroot.narHash"
    export SYSROOT="$sysroot"
    nix shell "$NIXPKGS#llvmPackages_22.clang-unwrapped" "$NIXPKGS#llvmPackages_22.lld" -c bash -euc '
      for name in hello socket spawn; do
        clang --target=arm64-apple-macos11 -isysroot "$SYSROOT" -fuse-ld=lld -O2 -o "$OUTPUT/$name" "$FIXTURE/$name.c"
      done
    '
    ;;
  additional:xenolith-open)
    cd "$SOURCE/runtime/toolchains/target-apple"
    export SYSROOT="$RUNNER_TEMP/sysroot"
    nix shell "$NIXPKGS#git" "$NIXPKGS#gnumake" "$NIXPKGS#python3" "$NIXPKGS#perl" "$NIXPKGS#unifdef" "$NIXPKGS#rsync" "$NIXPKGS#llvmPackages_22.clang-unwrapped" "$NIXPKGS#llvmPackages_22.lld" -c bash -euc '
      clang --version > "$EVIDENCE/compiler.txt"
      make -f open-sysroot.mk T_TARGET="$SYSROOT" SP_SYSNAME=Darwin all
      nix hash path "$SYSROOT" > "$EVIDENCE/sysroot.narHash"
      for name in hello socket spawn; do
        clang --target=arm64-apple-macos11 -isysroot "$SYSROOT" -isystem "$SYSROOT/include_libc" -fuse-ld=lld -O2 -o "$OUTPUT/$name" "$FIXTURE/$name.c"
      done
    '
    ;;
  additional:zig-darwin)
    zig=$(nix build --no-link --print-out-paths "$NIXPKGS#zig")
    printf '%s\n' "$zig" > "$EVIDENCE/package.txt"
    "$zig/bin/zig" version > "$EVIDENCE/compiler.txt"
    "$zig/bin/zig" env > "$EVIDENCE/zig-env.json"
    # Preserve the original one-step route as diagnostic evidence.
    # The separate experiment controls the mtime of the object INPUT
    # to the Mach-O linker; no executable bytes or UUID are edited.
    mkdir -p "$RUNNER_TEMP/objects" "$RUNNER_TEMP/default"
    for name in hello socket spawn; do
      "$zig/bin/zig" cc -target aarch64-macos.11.0 -O2 -o "$RUNNER_TEMP/default/$name" "$FIXTURE/$name.c"
      "$zig/bin/zig" cc -target aarch64-macos.11.0 -O2 -c "$FIXTURE/$name.c" -o "$RUNNER_TEMP/objects/$name.o"
      touch -d @1 "$RUNNER_TEMP/objects/$name.o"
      "$zig/bin/zig" cc -target aarch64-macos.11.0 -o "$OUTPUT/$name" "$RUNNER_TEMP/objects/$name.o"
    done
    (cd "$RUNNER_TEMP/default" && sha256sum *) > "$EVIDENCE/default.sha256"
    (cd "$RUNNER_TEMP/objects" && sha256sum *) > "$EVIDENCE/objects.sha256"
    (cd "$RUNNER_TEMP/objects" && stat -c '%n %Y' *.o) > "$EVIDENCE/object-mtimes.txt"
    ;;
  *) echo "Unknown SDK probe: $FAMILY:$SDK" >&2; exit 2;;
esac
