# Declared execution intent, not measured support. Audit-only routes have no stages.
family: row:
let adapters = import ./sdk-adapters.nix;
in if row.target == "none" then []
else if family == "research" then builtins.filter (stage: builtins.elem row.mode adapters.research.stages.${stage}.modes) adapters.research.stageOrder
else if family == "retarget" then [ "assembledHeaders" "link" ]
else if family == "minimal" && row.scope == "compile-only" then [ "originalHeaders" ]
else if family == "minimal" then [ "assembledHeaders" "link" ]
else throw "unknown adapter family"
