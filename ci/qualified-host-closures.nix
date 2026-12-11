# Only host-tool closures; never candidate objects or applications.
{
  llvm23-layout = {
    run = "48647878558";
    commit = "8ede4b3061a2d8b332b4c58da3818216884ced0b";
    replay = "48653651934";
    cacheRun = "48673797976";
    cacheCommit = "2b69c82a66e0c231311aefae3022a02f4257435f";
  };
  cctools-classic = {
    run = "48649629603";
    commit = "9cff58f43b66d5f39fbd0c7ebfcb48619c0850fe";
    regression = "48657472696";
    cacheRun = "48673797976";
    cacheCommit = "2b69c82a66e0c231311aefae3022a02f4257435f";
  };
  cctools-current = {
    run = "48649629603";
    commit = "9cff58f43b66d5f39fbd0c7ebfcb48619c0850fe";
    diagnostic = "48666103085";
    cacheRun = "48675276140";
    cacheCommit = "755d1f146ddfcd239e203141e64448ec419e4b4e";
  };
  # Host transport identity only, not native-payload qualification.
  llvm18-layout = {
    run = "48675276140";
    commit = "755d1f146ddfcd239e203141e64448ec419e4b4e";
    cacheRun = "48675276140";
    cacheCommit = "755d1f146ddfcd239e203141e64448ec419e4b4e";
  };
  llvm22-layout = {
    run = "48675276140";
    commit = "755d1f146ddfcd239e203141e64448ec419e4b4e";
    cacheRun = "48675276140";
    cacheCommit = "755d1f146ddfcd239e203141e64448ec419e4b4e";
  };
  # Successful host packaging jobs in otherwise intentionally failing strict
  # comparison runs. These pins qualify transport only, not application parity.
  llvm22-binder = {
    run = "48716363287";
    commit = "e4a39ff4357ff0f42170c16a48039286d310b676";
    packageJob = "149756947757";
    packageJobName = "package (22) / package";
    workflow = ".github/workflows/handmade-c-modern-llvm23.yml";
  };
  llvm22-align2 = {
    run = "48722153985";
    commit = "ac75b0665db80d24ebaaca03786f82e6283dc704";
    packageJob = "149770913480";
    packageJobName = "package-align / package";
    workflow = ".github/workflows/modern-llvm18-recovery.yml";
  };
  llvm22-reserve = {
    run = "48724691988";
    commit = "300a93198c364c01c6000147c3e971bbc84d0972";
    packageJob = "149779263095";
    packageJobName = "package-reserve / package";
    workflow = ".github/workflows/modern-llvm18-recovery.yml";
  };
  llvm22-smalluuid = {
    run = "48732943117";
    commit = "f913d29416d445d20c9f59d2b3a4266c920c0fb3";
    packageJob = "149806367602";
    packageJobName = "small-uuid-package / package";
    workflow = ".github/workflows/minimal-macho.yml";
  };
  llvm22-legacymacos = {
    run = "48738236419";
    commit = "7cefbe7d00714fd922be7b881191ad2d4752de4d";
    packageJob = "149823826494";
    packageJobName = "macos-package / package";
    workflow = ".github/workflows/minimal-macho.yml";
  };
  llvm22-arm64smalluuid = {
    run = "48741367259";
    commit = "12c8fe294e4e7e3e0895f6c75f20019b4ddf2ea8";
    packageJob = "149834163636";
    packageJobName = "arm64-package / package";
    workflow = ".github/workflows/minimal-macho.yml";
  };
  # Transport qualified, strict imported-call parity still fails.
  llvm22-macosimports = {
    run = "48746540930";
    commit = "c9802dc27b5076e87edd8ee8ee89e1bc81371367";
    packageJob = "149851479219";
    packageJobName = "import-package / package";
    workflow = ".github/workflows/minimal-macho.yml";
  };
}
