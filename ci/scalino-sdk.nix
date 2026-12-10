# Delegate to the exact upstream Scalino sysroot derivation.
# Alternate fixed-output fetches preserve upstream names and hashes.
{ source, triple }:
let
  f = builtins.getFlake (source + "?dir=packaging/nix");
  p = f.inputs.nixpkgs.legacyPackages.x86_64-linux;
  s = builtins.fromJSON (builtins.readFile (f.outPath + "/sources.json"));
  mirrors = map (name:
    let filename = name + "-" + s.scalaVersion + "-sources.jar";
        suffix = "/maven2/org/scala-lang/" + name + "/" + s.scalaVersion + "/" + filename;
    in p.fetchurl {
      name = filename;
      urls = map (host: host + suffix) [
        "https://repo.maven.apache.org"
        "https://repo1.maven.org"
        "https://maven-central.storage-download.googleapis.com"
      ];
      sha256 = s.stdlibSources.${name}.sha256;
    }) (builtins.attrNames s.stdlibSources);
in {
  inherit mirrors;
  sysroot = f.lib.x86_64-linux.mkScalinoSysroot { inherit triple; };
}
