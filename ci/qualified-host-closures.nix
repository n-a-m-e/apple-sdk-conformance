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
}
