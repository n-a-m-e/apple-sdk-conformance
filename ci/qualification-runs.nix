# Execution status is separate from immutable payload comparison evidence.
[
  { id = "packaged-cctools-original"; run = "48641997113"; purpose = "TAPI succeeded; libdispatch compiler selection failed"; }
  { id = "shared-patched-llvm"; run = "48647878558"; purpose = "shared host LLVM closure runtime pilot"; }
  { id = "shared-ci-smoke"; run = "48648615508"; purpose = "assembly, reference, sharding and retry integration"; }
  { id = "focused-retry-plan"; run = "48647689215"; purpose = "historical evidence selection only"; }
  { id = "configuration-validation"; run = "48648614954"; purpose = "configuration and synthetic checks only"; }
  { id = "packaged-cctools-repair"; run = "48649629603"; purpose = "explicit Clang and separately exported dependency closure"; }
  { id = "focused-retry-hold"; run = "48649629412"; purpose = "deterministic iSim device failure review-only"; }
]
