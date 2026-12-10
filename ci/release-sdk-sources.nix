# Reuse exact existing release pins. Host architecture describes the archive,
# not a claim of target support. Only audited public SDK releases are listed.
let
  candidates = (import ../sdks.nix).candidates;
  ravyn = candidates.ravynos;
  isim = candidates.isim;
  touch = candidates.touchhle;
in {
  ravynos = {
    repo = ravyn.releaseRepository; tag = ravyn.release;
    inherit (ravyn.releaseAssets.x86_64) name sha256;
    layout = "find-unistd";
  };
  isim = {
    repo = "kolabs-dev/isim"; tag = "v" + isim.release;
    name = "isim-" + isim.release + "-linux-x86_64.tar.gz";
    sha256 = isim.releaseSha256;
    layout = "isim-" + isim.release + "-linux-x86_64/sdk";
  };
  touchhle = {
    repo = "touchHLE/common-3.0-sdk"; tag = touch.release;
    name = "common-3.0.sdk-linux-x86_64.tar.gz";
    sha256 = touch.releaseSha256 or "b72fdbe2f9104ee4886fb76a977fd617cb5d5b168b4225e1b4fd582d99c65e9b";
    layout = "common-3.0.sdk";
  };
}
