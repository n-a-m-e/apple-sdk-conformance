# Candidate dependency recording policy; no fabricated dependency hashes.
{
  padmint = { native = true; method = "Nix source lock + pinned XcodeGen; upstream catalogue consistency check"; };
  isim = { native = true; method = "Nix source lock + pinned XcodeGen"; };
  omarchy-apple-dev = { native = true; method = "Nix source lock + pinned XcodeGen"; };
  kmp-app-template = { method = "Gradle wrapper + record resolved Maven artifacts and Kotlin/Native dependencies"; next = "Review native gradle.fetchDeps recording and offline build"; };
  people-in-space = { method = "Gradle wrapper + record resolved Maven artifacts and Kotlin/Native dependencies"; next = "Review native gradle.fetchDeps recording and offline Swift export"; };
  day-showcase = { method = "Cargo.lock + cargo --locked; record SwiftPM resolution"; next = "Nix cargo vendor closure and offline Rust/SwiftPM build"; };
  graphics-gd = { method = "Pinned upstream Go fixture + go.mod and go.sum"; next = "Nix buildGoModule vendor hash and offline native build"; };
} // builtins.mapAttrs (_: _: {
  method = "Pinned upstream Gradle wrapper and existing Xcode integration; record resolved Maven, Konan and SwiftPM inputs";
  next = "Pin recorded NAR hash and native dependency closures; offline independent build";
}) (import ./kotlin-references.nix)
