# Retarget only the upstream's own library declarations or original stub assembly.
{ pkgs, sdk, target, definition, compiled }:
let
  a = definition.assembly;
  triple = if target == "device" then "arm64-apple-ios17.0" else "x86_64-apple-ios17.0-simulator";
  tinygo = a.kind == "tinygo";
  source = if tinygo then (import ./fetch-source.nix a.source).outPath else null;
  clang = pkgs.llvmPackages_22.clang-unwrapped;
  lld = pkgs.llvmPackages_22.lld;
in pkgs.runCommand "${sdk}-${target}-retargeted" {
  nativeBuildInputs = with pkgs; [ bash gnused findutils coreutils python3 ] ++ (if tinygo then [ clang lld ] else []);
} ''
  cp -a ${compiled} "$out"
  chmod -R u+w "$out"
  ${if tinygo then ''
    version=$(sed -n 's/^Libc_version[[:space:]]*[:?]*=[[:space:]]*//p' ${source}/versions.inc)
    test -n "$version"
    rm -f "$out/usr/lib/libSystem.dylib" "$out/usr/lib/libSystem.B.dylib"
    ${clang}/bin/clang -target ${triple} -dynamiclib --ld-path=${lld}/bin/ld64.lld -nostdlib \
      -Wl,-no_adhoc_codesign -Wl,-install_name,/usr/lib/libSystem.B.dylib \
      -Wl,-compatibility_version,1.0.0 "-Wl,-current_version,$version" \
      ${source}/src/x86_64/libSystem.s -o "$out/usr/lib/libSystem.B.dylib"
    ln -s libSystem.B.dylib "$out/usr/lib/libSystem.dylib"
  '' else ''
    bash ${../scripts/retarget-sdk-stubs.sh} "$out/usr/lib"
    ${pkgs.lib.optionalString (a.kind == "zig-darwin") ''
      python3 ${../scripts/retarget-zig-targets.py} "$out/usr/lib/libSystem.tbd"
    ''}
  ''}
''
