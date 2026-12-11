# Execution adapter interface; modes retain their original independent evidence classification.
{
  research = {
    inputs = [ "MODE" "SDK" "TARGET" "PATHS" "UPSTREAM" ];
    executor = "scripts/research/run-adapter.sh";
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
  retarget = { inputs = [ "SDK" "TARGET" "SOURCE" "SYSROOT" "EVIDENCE" "PROFILE_JSON" ]; executor = "scripts/handmade-retarget-execute.sh"; };
  minimal = { inputs = [ "SDK" "TARGET" "ADAPTER" "TEST_SCOPE" "PLAN" "EVIDENCE" "PROFILE_JSON" ]; executor = "scripts/minimal-linux-execute.sh"; };
}
