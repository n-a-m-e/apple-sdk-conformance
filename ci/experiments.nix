# Central index of declarative registries; do not copy underlying definitions.
{
  references = import ../minimal-references.nix;
  incremental = import ../incremental-references.nix;
  releaseSdkPreparation = import ./release-sdk.nix;
  releaseSdkSources = import ./release-sdk-sources.nix;
  sdkPreparation = import ./minidarwin-sdk.nix;
  stages = import ./stage-plan.nix;
  execution = import ./execution-plan.nix;
  caseManifest = import ./case-manifest.nix;
  litEvidence = import ./lit-evidence-sources.nix;
  retryCasePlan = import ./retry-case-plan.nix;
  presets = import ./experiment-presets.nix;
  profiles = import ./execution-profiles.nix;
  assembly = import ./assembly-plan.nix;
  linker = import ./alternative-plan.nix;
  minidarwinLinker = import ./minidarwin-linker-plan.nix;
  hostClosures = import ./qualified-host-closures.nix;
  cleanLink = import ./clean-link-plan.nix;
  classic = import ./classic-recovery.nix;
  classicAdoption = import ./classic-adoption.nix;
  evidence = import ./reference-evidence.nix;
  dashboard = import ./dashboard-sources.nix;
  retryHolds = import ./retry-holds.nix;
  reprotest = import ./reprotest-plan.nix;
  historyWorkflows = import ./history-workflows.nix;
  durableReportSources = builtins.fromJSON (builtins.readFile ./durable-report-sources.json);
  comparisonContracts = import ./comparison-contracts.nix;
  qualificationProfiles = import ./qualification-profiles.nix;
  qualificationRuns = import ./qualification-runs.nix;
  sdkCapabilityPlan = import ./sdk-capability-plan.nix;
  historicalLinkerReplays = import ./historical-linker-replays.nix;
  machoDifferential = import ./macho-differential-plan.nix;
  upstreamMacho = import ./upstream-macho-plan.nix;
  capability = import ./capability-plan.nix;
}
