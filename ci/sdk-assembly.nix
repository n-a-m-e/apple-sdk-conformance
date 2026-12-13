# Extract or stage original upstream SDK contents without modifying declarations.
{ pkgs, name, assembly, source }:
let
  inherit (assembly) kind;
  safePath = path: builtins.match "[A-Za-z0-9._/-]*" path != null
    && !(builtins.elem ".." (pkgs.lib.splitString "/" path))
    && !(pkgs.lib.hasPrefix "/" path);
  quote = pkgs.lib.escapeShellArg;
  installLayout = root:
    assert assembly.layout != {};
    assert builtins.all (path: path != "" && path != "." && safePath path) (builtins.attrNames assembly.layout);
    assert builtins.all (path: path != "" && safePath path) (builtins.attrValues assembly.layout);
    ''
      mkdir -p "$out"
    '' + pkgs.lib.concatStringsSep "\n" (pkgs.lib.mapAttrsToList (dest: path: ''
      mkdir -p "$out"/${quote (builtins.dirOf dest)}
      cp -aH ${quote "${root}/${path}"} "$out"/${quote dest}
    '') assembly.layout);
in
assert builtins.elem kind [ "archive" "tree" "layout" "make" ] || throw ("unknown SDK source adapter " + kind);
if kind == "make" then
  pkgs.stdenv.mkDerivation {
    inherit name;
    src = source;
    inherit (assembly) nativeBuildInputs makeFlags buildFlags;
    dontConfigure = true;
    dontFixup = true;
    enableParallelBuilding = true;
    installPhase = ''
      runHook preInstall
      ${installLayout "."}
      runHook postInstall
    '';
  }
else if kind == "layout" then
  pkgs.runCommand name {} (installLayout source)
else
  assert safePath assembly.root;
  if kind == "tree" then
    if assembly.root == "" then source else pkgs.runCommand name {} ''
      cp -a ${quote "${source}/${assembly.root}/."} "$out"
    ''
  else pkgs.applyPatches ({
    inherit name;
    # applyPatches defaults to local builds without substitution.
    allowSubstitutes = true;
    preferLocalBuild = false;
    src = source;
    sourceRoot = assembly.root;
    patches = [];
    dontMakeSourcesWritable = assembly.dontMakeSourcesWritable or true;
    nativeBuildInputs = assembly.nativeBuildInputs or [ pkgs.unzip ];
  } // pkgs.lib.optionalAttrs (assembly ? unpackCmd) {
    inherit (assembly) unpackCmd;
  })
