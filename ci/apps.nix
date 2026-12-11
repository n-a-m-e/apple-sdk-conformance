{
  minimal = { kind = "asm"; scope = "smoke"; capabilities = [ "entry-point" ]; leaf = "minimal"; };
  handmade = { kind = "c"; scope = "smoke"; parent = "minimal"; capabilities = [ "system-calls" "stack-protector" "bundle" ]; source = "github:tommylau-exe/handmade-ios/b2d74e0841616519748ac29b13c789d5aaa94e10"; file = "main.c"; plist = "handmade-ios.app/Info.plist"; leaf = "handmade-ios"; };
}
