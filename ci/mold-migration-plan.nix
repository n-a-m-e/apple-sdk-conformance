# Independent clean candidate builds; historical original bytes are the parity oracle.
let
  profiles = [
    { id = "uuid"; run = "48786260042"; commit = "98779d844cf5bcc830598d4233397effdf693911"; prefix = "non-llvm-mold-completeuuid"; tree = "modern"; }
    { id = "handmade"; run = "48787926167"; commit = "fdc4d7567f3d9b2e53fd8ad0405afe09fb0bf232"; prefix = "handmade-mold"; tree = "handmade"; }
    { id = "synthetic"; run = "48878118585"; commit = "5dea3ed4b10c5fc51cdb3b448a0d58984d4029fa"; prefix = "handmade-mold"; tree = "handmade"; }
  ];
in { inherit profiles; matrix.include = builtins.concatMap (profile: map (replica: { inherit profile replica; }) [ 1 2 ]) profiles; }
