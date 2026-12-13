# Extract or stage original upstream SDK contents without modifying declarations.
{ pkgs, name, assembly, source }:
let
  inherit (assembly) kind;
  safePath = path: builtins.match "[A-Za-z0-9._/-]*" path != null
    && !(builtins.elem ".." (pkgs.lib.splitString "/" path))
    && !(pkgs.lib.hasPrefix "/" path);
  quote = pkgs.lib.escapeShellArg;
in
assert builtins.elem kind [ "archive" "tree" "layout" ];
if kind == "layout" then
  assert assembly.layout != {};
  assert builtins.all (path: path != "" && path != "." && safePath path) (builtins.attrNames assembly.layout);
  assert builtins.all (path: path != "" && safePath path) (builtins.attrValues assembly.layout);
  pkgs.runCommand name { allowSubstitutes = true; preferLocalBuild = false; } (''
    mkdir -p "$out"
  '' + pkgs.lib.concatStringsSep "\n" (pkgs.lib.mapAttrsToList (dest: path: ''
    mkdir -p "$out"/${quote (builtins.dirOf dest)}
    cp -aH ${quote "${source}/${path}"} "$out"/${quote dest}
  '') assembly.layout))
else
  assert safePath assembly.root;
  if kind == "tree" then pkgs.runCommand name {} ''
    cp -a ${source}/${assembly.root}/. "$out"
  '' else pkgs.applyPatches {
    inherit name;
    src = source;
    sourceRoot = assembly.root;
    patches = [];
    allowSubstitutes = true;
    preferLocalBuild = false;
    dontMakeSourcesWritable = true;
    nativeBuildInputs = with pkgs; [ gnutar gzip xz unzip ];
  }
