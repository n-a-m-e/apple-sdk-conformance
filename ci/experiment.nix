# No active experiment is committed to the permanent branch.
if builtins.pathExists ../experiment.nix then import ../experiment.nix else null
