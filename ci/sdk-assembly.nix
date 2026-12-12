# Common assembly adapter. All inputs come from immutable source definitions.
{ pkgs, name, assembly, source }:
let
  mode = assembly.kind;
  root = assembly.root or "";
in
assert builtins.elem mode [ "archive" "tree" ];
assert root == "find-unistd" || (builtins.match "[A-Za-z0-9._/-]*" root != null
  && !(builtins.elem ".." (pkgs.lib.splitString "/" root)));
pkgs.runCommand name { nativeBuildInputs = with pkgs; [ gnutar gzip xz unzip findutils coreutils ]; } ''
  ${if mode == "tree" then "ln -s ${source} extracted" else
    "mkdir extracted; " + (
    if (assembly.format or "tar") == "zip" then "unzip -q ${source} -d extracted"
    else "tar -xf ${source} -C extracted")}
  if [ "${root}" = find-unistd ]; then
    # Reject ambiguous layouts instead of picking an arbitrary SDK.
    mapfile -t roots < <(find -L extracted -path '*/usr/include/unistd.h' -print | LC_ALL=C sort)
    test "''${#roots[@]}" = 1
    root="''${roots[0]%/usr/include/unistd.h}"
  else
    root="extracted/${root}"
  fi
  test -d "$root"
  mkdir -p "$out"
  cp -a "$root/." "$out/"
''
