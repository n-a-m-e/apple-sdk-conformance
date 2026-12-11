# Identical upstream Mach-O fixture inputs across three linker implementations.
# A shared object isolates linking; these runs are NOT independent SDK builds.
let
  pin = (import ./qualified-host-closures.nix).llvm22-layout;
  upstream = (builtins.fromJSON (builtins.readFile ./upstream-macho-tests.json)).matching."22";
  variants = [
    { id = "apple"; os = "macos-26"; }
    { id = "llvm22"; os = "ubuntu-24.04"; }
    { id = "llvm22-layout"; os = "ubuntu-24.04"; }
  ];
in {
  inherit upstream;
  fixture = "uuid.s";
  matrix.include = builtins.concatLists (map (v: map (replica: v // { inherit replica; }) [1 2]) variants);
  hostClosure = pin;
  qualification = false;
}
