# Copy to experiment.nix only on an experiment/<topic> branch.
{
  schema = 1;
  name = "llvm-unwind";
  hypothesis = "Does compact unwind alone change the minimal device output?";
  cases = [
    { app = "minimal"; target = "device"; sdk = "minidarwin"; compiler = "llvm22-clang"; linker = "llvm22-upstream"; }
    { app = "minimal"; target = "device"; sdk = "minidarwin"; compiler = "llvm22-clang"; linker = "llvm22-unwind"; }
  ];
  regressions = [];
  comparisons = [{
    candidate = { app = "minimal"; target = "device"; sdk = "minidarwin"; compiler = "llvm22-clang"; linker = "llvm22-unwind"; };
    control = { app = "minimal"; target = "device"; sdk = "minidarwin"; compiler = "llvm22-clang"; linker = "llvm22-upstream"; };
  }];
  variants.linkers.llvm22-unwind = {
    base = "llvm22-upstream";
    compatibility = [ "compact-unwind" ];
    runtime.CG_COMPACT_LAST_UNWIND = "8";
    # Optional typed settings: buildOptions.doCheck = true;
    # Optional local unified diffs: patches = [ "patches/extra.patch" ];
    # Optional remote patch: upstreamPatches = [{ url = "https://..."; hash = "sha256-..."; }];
  };
}
