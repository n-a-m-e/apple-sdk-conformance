#!/usr/bin/env bash
# Original Repair candidate header assembly using only its own inputs implementation; environment supplied by caller.
set -euo pipefail
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
app=$(jq -er .storePath evidence/application.json)
inc="source/$(jq -er '.[0]' <<< "$PATHS")"
args=(-target "$TARGET" -nostdlibinc)
while IFS= read -r f; do args+=("$f"); done < <(jq -r '.flags[], .metadataFlags[]' evidence/profile.json)
# Preserve candidate origin and log every supplemental dependency.
case "$MODE" in
  oss-assembly|oss-component)
    nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.apple-oss-libc.source)" > evidence/libc-source.json
    nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.apple-oss-xnu.source)" > evidence/xnu-source.json
    nix flake prefetch --json github:apple-oss-distributions/AvailabilityVersions/149b1777f3e8c2133042d8e188f72e3adf6a7110 > evidence/availability-source.json
    nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.apple-oss-libpthread.source)" > evidence/pthread-source.json
    libc=$(jq -er .storePath evidence/libc-source.json)
    pthread=$(jq -er .storePath evidence/pthread-source.json)
    xnu=$(jq -er .storePath evidence/xnu-source.json)
    availability=$(jq -er .storePath evidence/availability-source.json)
    # The candidate Libc source is used directly, not the output of
    # apple-sdk-gen, PadMint, or a proprietary SDK. XNU owns public
    # sys/cdefs.h; the Libc internal wrapper is not installed there.
    base="$GITHUB_WORKSPACE/public-source-headers"
    mkdir -p "$base" evidence/availability-sdk/usr/local/libexec evidence/availability-build
    cp -a "$libc/include/." "$base/"
    chmod -R u+w "$base"
    for d in sys machine arm i386 uuid; do
      mkdir -p "$base/$d"
      cp -a "$xnu/bsd/$d/." "$base/$d/"
      chmod -R u+w "$base/$d"
    done
    # XNU sys/_types.h requires the public pthread opaque types.
    mkdir -p "$base/sys/_pthread"
    cp -a "$pthread/include/sys/_pthread/." "$base/sys/_pthread/"
    mkdir -p "$base/mach" "$base/os"
    cp -a "$xnu/osfmk/mach/." "$base/mach/"
    cp -a "$xnu/libkern/os/." "$base/os/"
    chmod -R u+w "$base"
    if [ -f "$xnu/EXTERNAL_HEADERS/ptrcheck.h" ]; then cp "$xnu/EXTERNAL_HEADERS/ptrcheck.h" "$base/"; fi
    for f in availability.pl availability availability.dsl; do ln -s "$availability/$f" "evidence/availability-sdk/usr/local/libexec/$f"; done
    bash "$xnu/bsd/sys/make_symbol_aliasing.sh" "$GITHUB_WORKSPACE/evidence/availability-sdk" "$base/sys/_symbol_aliasing.h"
    sh "$xnu/bsd/sys/make_posix_availability.sh" "$base/sys/_posix_availability.h"
    "$availability/availability" --av_version 157.2 --preprocess "$availability/availability" "$GITHUB_WORKSPACE/evidence/availability-build/availability"
    chmod +x evidence/availability-build/availability
    cp "$availability/availability.dsl" evidence/availability-build/
    for header in Availability.h AvailabilityInternal.h AvailabilityInternalLegacy.h AvailabilityMacros.h AvailabilityVersions.h AvailabilityProhibitedInternal.h AvailabilityInternalPrivate.h os_availability.h; do
      evidence/availability-build/availability --preprocess "$availability/templates/$header" "$base/$header"
    done
    cp "$xnu/libsyscall/wrappers/gethostuuid.h" "$base/"
    platform=iPhoneOS; if [[ "$TARGET" == *simulator ]]; then platform=iPhoneSimulator; fi
    args+=("-DXNU_PLATFORM_$platform")
    if [ "$MODE" = oss-component ]; then
      # PadMint's original independently authored TargetConditionals
      # supports only ARM64 iOS; do not use it for simulator probes.
      test "$TARGET" = arm64-apple-ios17.0
      nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.padmint.source)" > evidence/platform-header-source.json
      platform_source=$(jq -er .storePath evidence/platform-header-source.json)
      cp "$platform_source/padmint/ios-sdk/include/TargetConditionals.h" "$base/"
      cp "$base/os_availability.h" "$base/os/availability.h"
      # Install only missing public headers from the same pinned XNU tree.
      # Its mach_debug and libkern Makefiles list these in public DATAFILES.
      case "$SDK" in
        malloc-resolved)
          mkdir -p "$base/mach_debug"
          cp "$xnu/osfmk/mach_debug/ipc_info.h" "$base/mach_debug/"
          cp "$xnu/libsyscall/mach/mach/vm_page_size.h" "$base/mach/"
          ;;
        dispatch-resolved|swift-dispatch-resolved)
          mkdir -p "$base/libkern/arm" "$base/libkern/i386"
          cp "$xnu/libkern/libkern/_OSByteOrder.h" "$base/libkern/"
          for arch in arm i386; do
            cp "$xnu/libkern/libkern/$arch/_OSByteOrder.h" "$base/libkern/$arch/"
          done
          ;;
      esac
      if [ "$SDK" = dispatch-resolved ]; then
        # The 2024 Apple dispatch revision uses API_AVAILABLE(xros(...)).
        # The current AvailabilityVersions DSL retains xros as a CLI alias,
        # but not an availability alias. Generate matching public headers
        # using the 140.1 release that explicitly supports both spellings.
        # Leave XNU's generated symbol alias and POSIX headers untouched.
        nix flake prefetch --json github:apple-oss-distributions/AvailabilityVersions/80149e74f75a1fed63fbf116bb6dfbb7e1bd0a4c > evidence/dispatch-availability-source.json
        dispatch_availability=$(jq -er .storePath evidence/dispatch-availability-source.json)
        grep -F 'availability_aliases=xros' "$dispatch_availability/availability.dsl"
        mkdir -p evidence/dispatch-availability-build
        "$dispatch_availability/availability" --preprocess "$dispatch_availability/availability" "$GITHUB_WORKSPACE/evidence/dispatch-availability-build/availability"
        chmod +x evidence/dispatch-availability-build/availability
        cp "$dispatch_availability/availability.dsl" evidence/dispatch-availability-build/
        for header in Availability.h AvailabilityInternal.h AvailabilityInternalLegacy.h AvailabilityMacros.h AvailabilityVersions.h AvailabilityProhibitedInternal.h AvailabilityInternalPrivate.h os_availability.h; do
          # The upstream generator preserves template modes, so the earlier
          # generated files can be read-only. Generate into a new path, then
          # replace the assembled header atomically; original sources untouched.
          evidence/dispatch-availability-build/availability --preprocess "$dispatch_availability/templates/$header" "$base/$header.dispatch-new"
          mv -f "$base/$header.dispatch-new" "$base/$header"
        done
        cp "$base/os_availability.h" "$base/os/availability.h.dispatch-new"
        mv -f "$base/os/availability.h.dispatch-new" "$base/os/availability.h"
        # Libc's _stdlib.h imports public libmalloc headers. Record that
        # component independently; use no proprietary or host headers.
        nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.apple-oss-libmalloc.source)" > evidence/malloc-source.json
        malloc=$(jq -er .storePath evidence/malloc-source.json)
        mkdir -p "$base/malloc"
        for h in _malloc.h _malloc_type.h _ptrcheck.h; do
          cp "$malloc/include/malloc/$h" "$base/malloc/"
        done
      fi
      # Some dispatch headers use Clang blocks syntax.
      if [[ "$SDK" == *dispatch* ]]; then args+=(-fblocks); fi
      if [ -n "$INCLUDE_ROOT" ]; then inc="source/$INCLUDE_ROOT"; fi
      args+=(-isystem "$inc")
    fi
    nix hash path "$base" > evidence/base-header-tree-hash.txt
    if [ "$SDK" = finch-oss-overlay ] || [ "$SDK" = gamepack-posix-overlay ]; then
      # Both candidates are overlays, not public POSIX sysroots.
      # Preserve their original headers ahead of the public base.
      args+=(-isystem "$inc")
    fi
    inc="$base"
    ;;
  librecompat-overlay)
    # This project explicitly uses include_next. Scion is a
    # pinned open header base that already compiled Handmade C.
    # A successful result here is an overlay compatibility result,
    # not a new independent SDK.
    nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.scion-darwin.source)" > evidence/base-source.json
    base=$(jq -er .storePath evidence/base-source.json)/sdk/darwin/usr/include
    test -f "$base/os/base.h"
    args+=(-isystem "$inc")
    inc="$base"
    ;;
  zig-headers|zig-sdk)
    # The Nixpkgs Zig package (not the unbuilt registry revision)
    # supplies the Darwin headers. No graphics.gd inputs are used.
    if [[ "$SDK" = zig-darwin-0* ]]; then
      # Older Zig releases include actual plain arm64 declarations.
      # Use both headers and stub from the same pinned checkout.
      inc="$GITHUB_WORKSPACE/source/lib/libc/include/any-macos-any"
      stub="$GITHUB_WORKSPACE/source/lib/libc/darwin/libSystem.tbd"
      test -f "$inc/unistd.h"
      test -f "$stub"
      git -C source rev-parse HEAD > evidence/zig-version.txt
      cp "$stub" evidence/zig-libSystem.tbd
      sha256sum evidence/zig-libSystem.tbd > evidence/zig-stub.sha256
      sed -n '1,9p' "$stub"
      nix hash path "$inc" > evidence/header-tree-hash.txt
    else
      pkg=$(nix build --no-link --print-out-paths "$nixpkgs#zig")
      echo "$pkg" > evidence/zig-package.txt
      "$pkg/bin/zig" version > evidence/zig-version.txt
      h=$(find -L "$pkg" -path '*/any-darwin-any/unistd.h' -print -quit)
      test -n "$h"
      inc=$(dirname "$h")
      nix hash path "$inc" > evidence/header-tree-hash.txt
      if [ "$MODE" = zig-sdk ]; then
        stub=$(find -L "$pkg" -path '*/libc/darwin/libSystem.tbd' -print -quit)
        test -n "$stub"
        cp "$stub" evidence/zig-libSystem.tbd
        sha256sum evidence/zig-libSystem.tbd > evidence/zig-stub.sha256
      fi
    fi
    ;;
  padmint-headers)
    # The upstream assembler omits public XNU headers needed by
    # its own unistd.h. Extend the manifest, not the C source.
    # PadMint's original digest-locked source archives are reused.
    root="$GITHUB_WORKSPACE/source"
    out="$GITHUB_WORKSPACE/evidence"
    # Same XNU commit as the PadMint tools lock; its trimmed archive
    # omits the wrapper and UUID directories. Fetch only public source.
    nix flake prefetch --json github:apple-oss-distributions/xnu/ac9718fb1af618d5ce8678d0dc6e8a58f252216f > evidence/padmint-xnu.json
    full_xnu=$(jq -er .storePath evidence/padmint-xnu.json)
    (
      cd "$root"
      python3 - "$GITHUB_WORKSPACE/repaired-sdk" "$out" "$full_xnu" < "$GITHUB_WORKSPACE/scripts/assemble-padmint-sdk.py"
    ) 2>&1 | tee evidence/assembly.log
    inc="$GITHUB_WORKSPACE/repaired-sdk/usr/include"
    cp repaired-sdk/SOURCES.json evidence/assembled-sources.json
    nix hash path repaired-sdk > evidence/header-tree-hash.txt
    ;;
  darling-headers|darling-libc-overlay|darling-platform)
    # Populate only the source submodules referenced by the SDK's
    # original symlinks. Verify each gitlink against the parent
    # commit; no unrelated SDK and no recursive runtime build.
    mkdir -p source/src/external
    while read -r name upstream; do
      path="src/external/$name"
      sha=$(git -C source ls-tree HEAD "$path" | awk '$1=="160000"{print $3}')
      test "${#sha}" = 40
      nix flake prefetch --json "github:darlinghq/$upstream/$sha" > "evidence/submodule-$name.json"
      dest=$(jq -er .storePath "evidence/submodule-$name.json")
      if [ -e "source/$path" ]; then rmdir "source/$path"; fi
      ln -s "$dest" "source/$path"
    done <<'SUBMODULES'
libc darling-libc
xnu darling-xnu
libplatform darling-libplatform
libpthread darling-libpthread
libmalloc darling-libmalloc
AvailabilityVersions darling-AvailabilityVersions
SUBMODULES
    # Additional unresolved generated headers are reported, not fabricated.
    test -f "$inc/unistd.h"
    find -L "$inc" -type l -print > evidence/unresolved-header-links.txt
    if [ "$MODE" = darling-platform ]; then
      # Older XNU headers choose the Darwin ABI via this exact
      # upstream platform switch, normally set during SDK assembly.
      # Without it they emit obsolete $UNIX2003 aliases.
      grep -A5 '^#ifdef PLATFORM_iPhoneSimulator' "$inc/sys/cdefs.h" > evidence/platform-contract.txt
      grep -Eq '__DARWIN_ONLY_UNIX_CONFORMANCE[[:space:]]+1' evidence/platform-contract.txt
      args+=(-DPLATFORM_iPhoneSimulator)
    fi
    if [ "$MODE" = darling-libc-overlay ]; then
      nix flake prefetch --json "$(nix eval --raw --file sdks.nix candidates.darling-libc.source)" > evidence/libc-source.json
      libc=$(jq -er .storePath evidence/libc-source.json)
      # The raw Libc include/sys/cdefs.h explicitly says it must
      # not be installed in /usr/include. Use the public install
      # manifest in upstream xcodescripts/headers.sh instead of
      # placing its private build-only wrapper ahead of XNU.
      # Copy only manifest-listed public headers; the original
      # header files and all declarations remain unchanged.
      public="$GITHUB_WORKSPACE/darling-libc-public"
      python3 - "$libc" "$public" <<'PY'
import pathlib, re, shutil, sys
root, dst = map(pathlib.Path, sys.argv[1:])
script = (root / "xcodescripts/headers.sh").read_text()
match = re.search(r"(?m)^INC_INSTHDRS=\(\s*\n(.*?)^\)", script, re.S | re.M)
assert match, "public install manifest not found"
files = [line.strip() for line in match.group(1).splitlines()
         if re.fullmatch(r"[A-Za-z0-9_.-]+\.h", line.strip())]
assert "unistd.h" in files and "cdefs.h" not in files
dst.mkdir(parents=True, exist_ok=True)
for name in files:
    src = root / "include" / name
    if src.is_file():
        shutil.copyfile(src, dst / name)
for folder in ("_types", "secure", "xlocale"):
    src = root / "include" / folder
    if src.is_dir():
        shutil.copytree(src, dst / folder, dirs_exist_ok=True)
assert (dst / "unistd.h").is_file()
assert not (dst / "sys/cdefs.h").exists()
PY
      nix hash path "$public" > evidence/libc-public-header-hash.txt
      find "$public" -type f | sort > evidence/libc-public-headers.txt
      args+=(-DPLATFORM_iPhoneSimulator -isystem "$public")
    fi
    ;;
  declaration-control)
    # These two minimal SDKs omit a declaration for POSIX sleep.
    # This is explicitly a supplemented header diagnostic; it
    # demonstrates compilation only and makes no export claim.
    printf 'extern unsigned int sleep(unsigned int);\n' > evidence/supplement.h
    args+=(-include "$GITHUB_WORKSPACE/evidence/supplement.h")
    ;;
esac
args+=(-isystem "$inc")
if [ "$MODE" = darling-platform ]; then
  clang "${args[@]}" -E -dM "$app/main.c" > evidence/preprocessor-macros.txt
  grep -E '^#define (__DARWIN_ONLY_|__DARWIN_SUF_|PLATFORM_iPhoneSimulator)' evidence/preprocessor-macros.txt > evidence/darwin-abi-macros.txt
  cat evidence/darwin-abi-macros.txt
fi
printf '%s\n' "${args[@]}" > evidence/flags.txt
if [ "$MODE" = oss-component ]; then
  printf '#include <%s>\n' "$HEADER" > evidence/header-probe.txt
  rc=0
  clang "${args[@]}" -H -x "$LANGUAGE" -fsyntax-only - < evidence/header-probe.txt > evidence/compile.log 2>&1 || rc=$?
  cat evidence/compile.log
  echo "$rc" > evidence/compile.exit
  printf 'composite-component-header-syntax:%s\n' "$rc" | tee evidence/result.txt
  exit 0
fi
rc=0
clang "${args[@]}" -H -c "$app/main.c" -o evidence/main.o > evidence/compile.log 2>&1 || rc=$?
cat evidence/compile.log
echo "$rc" > evidence/compile.exit
result=compile-failed
if [ "$rc" = 0 ]; then
  llvm-nm -u evidence/main.o > evidence/imports.txt
  (cd evidence && sha256sum main.o > object.sha256)
  result=object-different
  if cmp -s evidence/main.o reference/main.o; then result=object-identical; fi
fi
case "$MODE" in
  declaration-control) result="supplemented-$result";;
  darling-platform) result="platform-configured-$result";;
  oss-assembly|darling-libc-overlay|librecompat-overlay) result="composite-$result";;
esac
echo "$result" | tee evidence/result.txt
