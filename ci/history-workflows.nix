# Bounded historical workflow families, not a second compatibility matrix.
[
  { id = "configuration"; workflow = "ci-validate.yml"; }
  { id = "execution"; workflow = "experiment-execution.yml"; }
  { id = "llvm-macho"; workflow = "patched-llvm-pilot.yml"; }
  { id = "historical-byte"; workflow = "historical-byte-diagnostics.yml"; }
  { id = "historical-linker"; workflow = "handmade-c-modern-recover.yml"; }
  { id = "clean-link"; workflow = "clean-link-conformance.yml"; }
  { id = "minimal-sdk"; workflow = "minimal-linux-sdks.yml"; }
  { id = "alternative-linker"; workflow = "handmade-c-alternative-linkers.yml"; }
]
