# Extract a declared upstream SDK root without modifying its contents.
{ pkgs, name, assembly, source }:
let
  inherit (assembly) kind root;
in
assert builtins.elem kind [ "archive" "tree" ];
assert builtins.match "[A-Za-z0-9._/-]*" root != null
  && !(builtins.elem ".." (pkgs.lib.splitString "/" root))
  && !(pkgs.lib.hasPrefix "/" root);
if kind == "tree" then pkgs.runCommand name {} ''
  cp -a ${source}/${root}/. "$out"
'' else pkgs.applyPatches {
  inherit name;
  src = source;
  sourceRoot = root;
  patches = [];
  allowSubstitutes = true;
  preferLocalBuild = false;
  dontMakeSourcesWritable = true;
  nativeBuildInputs = with pkgs; [ gnutar gzip xz unzip ];
}
