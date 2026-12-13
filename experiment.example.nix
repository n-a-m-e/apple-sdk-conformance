# Copy to experiment.nix only on an experiment/<topic> branch.
{
  name = "llvm-unwind";
  hypothesis = "Does compact unwind alone change the minimal device output?";
  cases = [
    { app = "minimal"; target = "device"; sdk = "minidarwin-21"; compiler = "llvm22-clang"; linker = "llvm22-upstream"; }
    { app = "minimal"; target = "device"; sdk = "minidarwin-21"; compiler = "llvm22-clang"; linker = "llvm22-unwind"; }
  ];
  # Alternatively select explicit dimensions using the same routine scenario format:
  # applications = [{
  #   apps = [ "minimal" ]; targets = [ "device" ]; sdks = [ "minidarwin-21" ];
  #   compilers = [ "llvm21-clang" "llvm22-clang" ];
  #   linkers = [ "llvm22-upstream" "llvm22-unwind" ];
  # }];
  # Optional original upstream lit tests; null selects directory discovery:
  # regressions = [{ llvm = "18"; project = "lld"; directory = "MachO";
  #   tests = [ "arch.s" ]; linker = "llvm22-unwind"; }];
  # Ordinary Nix attribute merging; no separate variant schema.
  components = base: {
    linkers.llvm22-unwind = base.linkers.llvm22-upstream // {
      patches = [ "patches/llvm-18-runtime-includes.patch" "patches/llvm-22-compact-unwind.patch" ];
      runtime.CG_COMPACT_LAST_UNWIND = "8";
      # Optional native derivation attributes: packageAttrs.doCheck = true;
      # Optional remote patch: upstreamPatches = [{ url = "https://..."; hash = "sha256-..."; }];
    };
  };
}
