{
  minimal = { kind = "asm"; scope = "smoke"; bundle = false; flags = []; capabilities = [ "entry-point" ]; leaf = "minimal"; };
  handmade = { kind = "c"; scope = "smoke"; bundle = true; flags = [ "-O0" "-g0" "-fstack-protector-strong" ]; parent = "minimal"; capabilities = [ "system-calls" "stack-protector" "bundle" ]; source = (import ./sources.nix).handmade; file = "main.c"; bundleName = "handmade-ios.app"; plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios"; };
}
