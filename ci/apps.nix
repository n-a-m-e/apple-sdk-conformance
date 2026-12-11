{
  minimal = { kind = "asm"; scope = "smoke"; bundle = false; flags = []; capabilities = [ "entry-point" ]; leaf = "minimal"; };
  handmade = { kind = "c"; scope = "smoke"; bundle = true; flags = [ "-O0" "-g0" "-fstack-protector-strong" ]; parent = "minimal"; capabilities = [ "system-calls" "stack-protector" "bundle" ]; source = "github:tommylau-exe/handmade-ios/b2d74e0841616519748ac29b13c789d5aaa94e10"; file = "main.c"; bundleName = "handmade-ios.app"; plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios"; };
}
