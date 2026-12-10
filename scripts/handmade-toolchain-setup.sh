#!/usr/bin/env bash
# Set up an alternative compiler/linker without proprietary SDK dependencies.
ccpin="$TOOL_NIXPKGS"
if [ "$KIND" != lld ]; then ccpin="$nixpkgs"; fi
cpkg=$(nix build --no-link --print-out-paths "$ccpin#llvmPackages_$VERSION.clang-unwrapped")
cc="$cpkg/bin/clang"
"$cc" --version > "$out/compiler.txt"
"$cc" -print-resource-dir > "$out/compiler-resource-dir.txt"
inspect=$(nix build --no-link --print-out-paths "$nixpkgs#llvmPackages_21.llvm")
objdump="$inspect/bin/llvm-objdump"; nm="$inspect/bin/llvm-nm"
case "$KIND" in
  lld)
    lpkg=$(nix build --no-link --print-out-paths "$ccpin#llvmPackages_$VERSION.lld")
    linker="$lpkg/bin/ld64.lld";;
  cctools)
    # Use the historical, already packaged Linux port, not the newer
    # Nixpkgs Darwin-only ld64 package. Reject SDK dependencies before building.
    attr="$TOOL_NIXPKGS#pkgsCross.aarch64-darwin.buildPackages.darwin.cctools-port"
    nix derivation show --recursive "$attr" > "$out/derivation.json"
    if jq -r 'keys[]' "$out/derivation.json" | grep -Ei '/[^/]*-(apple-sdk|MacOSX[0-9]+[.][0-9]+[.]sdk)' > "$out/proprietary-block.txt"; then
      echo "SDK dependency rejected"; exit 1
    fi
    lpkg=$(nix build --no-link --print-out-paths "$attr")
    linker=$(find -L "$lpkg/bin" -maxdepth 1 \( -name ld -o -name '*-ld' \) -type f -print -quit)
    ;;
  darwin-tools)
    # Pin the release and its source revision. Use the release binary only
    # when GitHub provides a content digest. Otherwise build pinned upstream
    # sources using the project's own prepare-toolchain script, no Docker.
    gh api repos/kabiroberai/darwin-tools-linux/releases/tags/v2.4.0 > "$out/release.json"
    test "$(jq -er .id "$out/release.json")" = 172984556
    git ls-remote https://github.com/kabiroberai/darwin-tools-linux.git 'refs/tags/v2.4.0*' > "$out/tag.txt"
    grep -q '^06bd12f7108a5b6e3c62e7d24432bfb4e260e02f' "$out/tag.txt"
    asset=$(jq -c '[.assets[]|select(.name|test("24[._-]?04|noble";"i"))|select(.name|test("arm64|aarch64";"i")|not)|select(.digest!=null)]|if length==1 then .[0] else empty end' "$out/release.json")
    if [ -n "$asset" ]; then
      printf '%s\n' "$asset" > "$out/asset.json"
      curl -fL --retry 3 "$(jq -er .browser_download_url <<< "$asset")" -o "$RUNNER_TEMP/darwin-tools.tar.gz"
      digest=$(jq -er .digest <<< "$asset"); echo "${digest#sha256:}  $RUNNER_TEMP/darwin-tools.tar.gz" | sha256sum -c -
      mkdir -p "$RUNNER_TEMP/darwin-tools"
      tar -xf "$RUNNER_TEMP/darwin-tools.tar.gz" -C "$RUNNER_TEMP/darwin-tools"
      linker=$(find -L "$RUNNER_TEMP/darwin-tools" -path '*/bin/ld' -type f -print -quit)
    else
      dir="$RUNNER_TEMP/darwin-tools-source"
      git init -q "$dir"
      git -C "$dir" remote add origin https://github.com/kabiroberai/darwin-tools-linux.git
      git -C "$dir" fetch --depth=1 origin 06bd12f7108a5b6e3c62e7d24432bfb4e260e02f
      git -C "$dir" checkout --detach FETCH_HEAD
      git -C "$dir" submodule update --init --recursive --depth=1
      git -C "$dir" submodule status --recursive > "$out/submodules.txt"
      (cd "$dir" && nix shell "$nixpkgs#clang" "$nixpkgs#cmake" "$nixpkgs#gnumake" "$nixpkgs#autoconf" "$nixpkgs#automake" "$nixpkgs#libtool" "$nixpkgs#pkg-config" "$nixpkgs#openssl" "$nixpkgs#libxml2" -c bash prepare-toolchain) > "$out/upstream-build.log" 2>&1
      linker=$(find -L "$dir/staging/prefix" -path '*/bin/ld' -type f -print -quit)
    fi;;
esac
test -n "$linker" && test -x "$linker"
"$linker" -v > "$out/linker.txt" 2>&1 || true
printf '%s\n' "$linker" > "$out/linker-path.txt"
# Clang's target SDK metadata option appeared before this version sweep.
# If a version rejects it, keep the error instead of changing the profile.
