{ id, system ? builtins.currentSystem }:
let tool = (import ./linkers.nix).${id}; in
if tool.kind == "mold" then (import ./mold-package.nix { inherit system; inherit (tool) profile; }).package
else if tool.kind == "cctools" then (import ./cctools-packages.nix).classic
else if tool.version == "22" then import ../handmade-modern-header-reservation.nix { inherit (tool) version; }
else import ../handmade-modern-binder.nix { inherit (tool) version; }
