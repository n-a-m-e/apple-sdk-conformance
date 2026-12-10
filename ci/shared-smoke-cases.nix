# Pinned historical execution contract for the measured shared smoke.
import ./selected-case-manifest.nix {
  selections = [
    { family = "research"; scope = "zig-history"; }
    { family = "retarget"; scope = "scalino-arm"; }
    { family = "minimal"; scope = "handmade-c"; laneKeys = [ "isim--x86_64-apple-ios17.0-simulator" ]; }
  ];
}
