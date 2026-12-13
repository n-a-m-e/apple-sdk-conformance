# Native source unpacking and tree installation with declared roots.
{ pkgs, name, assembly, source, patchArgs ? {} }:
let
  inherit (assembly) kind root;
in
assert builtins.elem kind [ "archive" "tree" ];
assert builtins.match "[A-Za-z0-9._/-]*" root != null
  && !(builtins.elem ".." (pkgs.lib.splitString "/" root))
  && !(pkgs.lib.hasPrefix "/" root);
if kind == "tree" && patchArgs == {} then pkgs.runCommand name {} ''
  cp -a ${source}/${root}/. "$out"
'' else pkgs.applyPatches ({
  inherit name;
  # The trailing slash selects the directory, including when the upstream root is a symlink.
  src = if kind == "tree" then "${source}/${root}/" else source;
  patches = [];
  allowSubstitutes = true;
  preferLocalBuild = false;
  dontMakeSourcesWritable = patchArgs == {};
} // pkgs.lib.optionalAttrs (kind == "archive") {
  sourceRoot = root;
} // patchArgs // {
  nativeBuildInputs = pkgs.lib.optionals (kind == "archive") (with pkgs; [ gnutar gzip xz unzip ])
    ++ (patchArgs.nativeBuildInputs or []);
})
