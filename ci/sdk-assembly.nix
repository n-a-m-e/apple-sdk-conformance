# Common assembly adapter. All inputs come from immutable source definitions.
{ pkgs, name, assembly, source }:
let
  mode = assembly.kind;
  root = assembly.root or "";
in
assert builtins.elem mode [ "archive" "tree" ];
assert (mode == "archive" && root == "find-unistd") || (root != "find-unistd" &&builtins.match "[A-Za-z0-9._/-]*" root != null
  && !(builtins.elem ".." (pkgs.lib.splitString "/" root)));
pkgs.runCommand name {
  nativeBuildInputs = with pkgs; lib.optionals (mode == "archive") [ gnutar gzip xz unzip ]
    ++ lib.optional (root == "find-unistd") findutils;
} ''
  ${pkgs.lib.optionalString (mode == "archive") "mkdir extracted; (cd extracted && unpackFile ${source})"}
  ${if root == "find-unistd" then ''
    # The one archive without a reviewed fixed layout must have exactly one SDK root.
    mapfile -t roots < <(find -L extracted -path '*/usr/include/unistd.h' -print)
    test "''${#roots[@]}" = 1
    root="''${roots[0]%/usr/include/unistd.h}"
  '' else ''
    root="${if mode == "tree" then toString source else "extracted"}/${root}"
  ''}
  test -d "$root"
  mkdir -p "$out"
  cp -a "$root/." "$out/"
''
