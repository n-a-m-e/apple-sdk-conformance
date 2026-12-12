# Assembly recipes use only pinned public upstream sources or Nix packages.
{ pkgs, sdk, target, definition, inputs ? {} }:
let
  a = definition.assembly;
  arch = if target == "device" then "arm64" else "x86_64";
  source = if a ? source then (builtins.fetchTree a.source).outPath else null;
  clang = pkgs.llvmPackages_22.clang-unwrapped;
  lld = pkgs.llvmPackages_22.lld;
  tools = [ clang lld pkgs.gnumake pkgs.coreutils pkgs.findutils pkgs.gnused ];
  scalinoTriple = a.triples.${target} or ((if target == "device" then "aarch64" else "x86_64") + "-apple-darwin");
  scalinoInput = if a.source == (import ./sources.nix).uri "scalino"
    then inputs.scalino or (builtins.getFlake a.source) else builtins.getFlake a.source;
  scalino = scalinoInput.lib.x86_64-linux.mkScalinoSysroot {
    triple = scalinoTriple;
  };
  upstream = builtins.getFlake a.source;
  package = pkgs.lib.attrByPath (pkgs.lib.splitString "." a.package) (throw "missing upstream SDK package") upstream.legacyPackages.x86_64-linux;
  name = (definition.variantOf or sdk) + "-" + target;
in
if a.kind == "scalino" then import ./sdk-assembly.nix {
  inherit pkgs; name = name + "-original"; assembly = { kind = "tree"; root = scalinoTriple; }; source = scalino;
}
else if a.kind == "upstream-package" then import ./sdk-assembly.nix {
  inherit pkgs; name = name + "-original"; assembly = { kind = "tree"; inherit (a) root; }; source = package;
}
else if a.kind == "zig-darwin" then pkgs.runCommand (name + "-original") { nativeBuildInputs = [ pkgs.findutils pkgs.coreutils ]; } ''
  mapfile -t headers < <(find -L ${pkgs.zig} -path '*/any-darwin-any/unistd.h' -print | LC_ALL=C sort)
  mapfile -t stubs < <(find -L ${pkgs.zig} -path '*/libc/darwin/libSystem.tbd' -print | LC_ALL=C sort)
  test "''${#headers[@]}" = 1
  test "''${#stubs[@]}" = 1
  mkdir -p "$out/usr/include" "$out/usr/lib"
  cp -a "$(dirname "''${headers[0]}")/." "$out/usr/include/"
  cp -L "''${stubs[0]}" "$out/usr/lib/libSystem.tbd"
''
else if a.kind == "tinygo" then pkgs.stdenvNoCC.mkDerivation {
  name = name + "-original";
  src = source;
  nativeBuildInputs = tools;
  dontConfigure = true;
  dontFixup = true; # preserve upstream stub bytes
  makeFlags = [ "CLANG=${clang}/bin/clang" ];
  buildFlags = [ "sysroot-macos-${arch}" ];
  installPhase = ''
    runHook preInstall
    cp -a "sysroot-macos-${arch}" "$out"
    runHook postInstall
  '';
}
else throw ("unknown SDK source adapter " + a.kind)
