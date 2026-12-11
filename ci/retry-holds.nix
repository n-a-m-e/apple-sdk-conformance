# Hold only the unchanged, demonstrated deterministic failure, never an entire SDK.
let sdk = (import ../sdks.nix).candidates.isim;
in [
  {
    family = "minimal";
    lane = "isim--arm64-apple-ios17.0";
    active = sdk.release == "0.36.0" && sdk.releaseSha256 == "d8c53a24daa9eddbad0bc8e51efe93d3854c9f2d868f3d7f452102aa34746520";
    run = "48648615508";
    jobs = [ "149518213677" "149518213722" ];
    expected = {
      application = "handmade-c";
      stage = "link";
      replicaCount = 2;
      logContains = [ "incompatible with arm64 (iOS17.0)" "undefined symbol: sleep" "undefined symbol: write" ];
    };
    reason = "Both fresh replicas rejected the unchanged simulator SDK libSystem.tbd as incompatible with arm64 iOS17.0; sleep/write/stack-check symbols unavailable on that target. Investigate target support, not a blind rebuild.";
  }
]
