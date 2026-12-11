# Copy to experiment.nix on experiment/<topic>, never on the stable branch.
{
  schema = 1;
  name = "minimal-mold";
  hypothesis = "Compare minimal device output with the native Mold baseline.";
  cases = [
    { app = "minimal"; target = "device"; sdk = "minidarwin"; compiler = "llvm22-clang"; linker = "mold"; }
  ];
  regressions = [];
  variants = {};
  # A variant is e.g. linkers.mold-uuid = {
  #   base = "mold"; patches = [ "patches/uuid.patch" ];
  # };
  # Use its name in a case. SDK and compiler variants work identically.
  # Remote patches: upstreamPatches = [{ url = "https://..."; hash = "sha256-..."; }];
}
