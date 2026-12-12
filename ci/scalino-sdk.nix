# Directly consume the pinned upstream Scalino sysroot function.
{ source, triple }:
let f = builtins.getFlake (source + "?dir=packaging/nix");
in f.lib.x86_64-linux.mkScalinoSysroot { inherit triple; }
