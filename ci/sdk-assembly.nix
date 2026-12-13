# Native source unpacking and tree installation with declared roots.
{ pkgs, name, assembly, source, patchArgs ? {} }:
let
  inherit (assembly) kind root;
in
assert builtins.elem kind [ "archive" "tree" ];
assert builtins.match "[A-Za-z0-9._/-]*" root != null
  && !(builtins.elem ".." (pkgs.lib.splitString "/" root))
  && !(pkgs.lib.hasPrefix "/" root);
if kind == "tree" then assert patchArgs == {}; pkgs.runCommand name {} ''
  cp -a ${source}/${root}/. "$out"
'' else pkgs.applyPatches ({
  inherit name;
  src = source;
  sourceRoot = root;
  patches = [];
  allowSubstitutes = true;
  preferLocalBuild = false;
  dontMakeSourcesWritable = patchArgs == {};
} // patchArgs // {
  nativeBuildInputs = (with pkgs; [ gnutar gzip xz unzip ]) ++ (patchArgs.nativeBuildInputs or []);
})
