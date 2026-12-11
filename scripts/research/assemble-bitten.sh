#!/usr/bin/env bash
# Original Assemble bitten SDK linker stub using its upstream Linux recipe implementation; environment supplied by caller.
set -euo pipefail
nixpkgs=$(nix eval --raw --file sdks.nix nixpkgs)
# Compile the upstream runtime, then use only its list-exports
# command via the existing generator. No guest application is run.
# Upstream's default host C compiler is cc (GCC on Linux).
# Use GCC for the host runtime's GNU atomic builtins, and Clang
# for its special swiftasync translation unit. The guest app
# remains pinned LLVM 22 with the shared Handmade flags.
nix shell "$nixpkgs#gcc" "$nixpkgs#llvmPackages_22.clang" "$nixpkgs#gnumake" "$nixpkgs#coreutils" "$nixpkgs#gnused" "$nixpkgs#gnugrep" --command bash -c 'gcc --version; clang --version; cd source && make -j2 CC=gcc CLANG=clang build/sdk/libSystem.tbd' 2>&1 | tee evidence/assembly.log
test -s source/build/sdk/libSystem.tbd
sha256sum source/build/sdk/libSystem.tbd > evidence/upstream-stub.sha256
