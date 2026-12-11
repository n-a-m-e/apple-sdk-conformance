# Execution adapter interface; modes retain their original independent evidence classification.
{
  research = {
    inputs = [ "MODE" "SDK" "TARGET" "PATHS" "UPSTREAM" ];
    executor = "scripts/research/run-adapter.sh";
    lit = [ { sdk = "zig-darwin-013"; } { sdk = "zig-darwin-014"; } { sdk = "zig-darwin-015"; } { sdk = "padmint-headers"; } { sdk = "gamepack-posix-overlay"; } { sdk = "pthread-resolved"; } { sdk = "malloc-resolved"; } { sdk = "libplatform-resolved"; } { sdk = "dispatch-resolved"; } { sdk = "swift-dispatch-resolved"; } ];
    preparation = { sourceMode = "component"; sourceDirectory = "source"; rootPolicy = "none"; evidenceFiles = [ "source.txt" "source-tree.txt" "inputs.sha256" "target.txt" ]; };
    sourceRoot = "source";
    evidenceRoot = "evidence";
    stageOrder = [ "originalHeaders" "assembledHeaders" "upstreamStub" "link" ];
    stages = {
      originalHeaders = { script = "scripts/research/probe-headers.sh"; modes = [ "headers" "bitten-sdk" "headers-and-stub" ]; };
      assembledHeaders = { script = "scripts/research/assemble-and-probe-headers.sh"; modes = [ "zig-headers" "zig-sdk" "padmint-headers" "darling-headers" "declaration-control" "oss-assembly" "darling-libc-overlay" "librecompat-overlay" "darling-platform" "oss-component" ]; };
      upstreamStub = { script = "scripts/research/assemble-bitten.sh"; modes = [ "bitten-sdk" ]; };
      link = { script = "scripts/research/link-stubs.sh"; modes = [ "linker" "silk-linker" "stub-directory" "rust-fixture-linker" "bitten-sdk" "zig-sdk" "headers-and-stub" ]; };
    };
  };
  retarget = { inputs = [ "SDK" "TARGET" "SOURCE" "SYSROOT" "EVIDENCE" "PROFILE_JSON" ]; executor = "scripts/handmade-retarget-execute.sh"; lit = [ { sdk = "scalino"; target = "arm64-apple-ios17.0"; } { sdk = "minidarwin"; } { sdk = "ravynos"; } ]; preparation = { sourceMode = "assembled"; sourceDirectory = "SOURCE"; rootPolicy = "required"; evidenceFiles = [ "source.json" "handmade-profile.json" "target.txt" ]; }; };
  minimal = { inputs = [ "SDK" "TARGET" "ADAPTER" "TEST_SCOPE" "PLAN" "EVIDENCE" "PROFILE_JSON" ]; executor = "scripts/minimal-linux-execute.sh"; lit = [ { sdk = "isim"; } { sdk = "graphics-gd"; } { sdk = "omarchy"; } { sdk = "gamepack-mini"; } { sdk = "kuna-minimal-objc"; } ]; preparation = { sourceMode = "assembled-or-control"; sourceDirectory = "SOURCE"; rootPolicy = "optional"; evidenceFiles = [ "candidate.json" "handmade-profile.json" "target.txt" ]; }; };
}
