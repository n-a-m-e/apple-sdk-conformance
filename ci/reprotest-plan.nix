# Reprotest variations are one-variable diagnostic controls, not independent qualification.
{
  matrix.include = map (variation: { inherit variation; sdk = "isim"; target = (import ../minimal-build-profiles.nix).handmade.targets.simulator; }) [ "build_path" "timezone" "umask" ];
}
