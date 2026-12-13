# Native source unpacking and tree installation; no archive extraction protocol.
{ pkgs, name, assembly, source }:
let
  inherit (assembly) kind;
  root = assembly.root or "";
in
assert builtins.elem kind [ "archive" "tree" ];
assert (kind == "archive" && root == "find-unistd") || (root != "find-unistd"
  && builtins.match "[A-Za-z0-9._/-]*" root != null
  && !(builtins.elem ".." (pkgs.lib.splitString "/" root)));
if kind == "tree" then pkgs.runCommand name {} ''
  cp -a ${source}/${root}/. "$out"
'' else pkgs.applyPatches ({
  inherit name;
  src = source;
  patches = [];
  nativeBuildInputs = with pkgs; [ gnutar gzip xz unzip findutils ];
  allowSubstitutes = true;
  preferLocalBuild = false;
  dontMakeSourcesWritable = true;
} // (if root != "find-unistd" then { sourceRoot = root; } else {
  setSourceRoot = ''
    mapfile -t roots < <(find -L . -path '*/usr/include/unistd.h' -print)
    test "''${#roots[@]}" = 1
    sourceRoot="''${roots[0]%/usr/include/unistd.h}"
  '';
}))
