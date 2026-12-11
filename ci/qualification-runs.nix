# Execution status is separate from immutable payload comparison evidence.
[
  { id = "packaged-cctools-original"; run = "48641997113"; purpose = "TAPI succeeded; libdispatch compiler selection failed"; }
  { id = "shared-patched-llvm"; run = "48647878558"; purpose = "shared host LLVM closure runtime pilot"; }
  { id = "shared-ci-smoke"; run = "48648615508"; purpose = "assembly, reference, sharding and retry integration"; }
  { id = "focused-retry-plan"; run = "48647689215"; purpose = "historical evidence selection only"; }
  { id = "configuration-validation"; run = "48648614954"; purpose = "configuration and synthetic checks only"; }
  { id = "packaged-cctools-repair"; run = "48649629603"; purpose = "explicit Clang and separately exported dependency closure"; }
  { id = "focused-retry-hold"; run = "48649629412"; purpose = "deterministic iSim device failure review-only"; }
  { id = "sdk-preparation-parity"; run = "48651788993"; purpose = "complete original/retargeted NAR tree equality on two architectures and replicas"; }
  { id = "sdk-preparation-adoption"; run = "48652230824"; purpose = "fresh two-target MiniDarwin adoption smoke"; }
  { id = "historical-retry-review"; run = "48652471189"; purpose = "historical comparison review; no safe missing-replica retry selected"; }
  { id = "shared-llvm-consumer-validation"; run = "48651550484"; purpose = "new reusable package/import call sites passed configuration checks"; }
  { id = "additional-sdk-parity"; run = "48653376059"; purpose = "RavynOS, iSim and touchHLE original SDK tree parity passed both replicas"; }
  { id = "llvm-cross-run-pilot"; run = "48653651934"; purpose = "prior pinned LLVM23 host closure reuse and exact diagnostic replay"; }
  { id = "release-sdk-adoption"; run = "48653851814"; purpose = "fresh RavynOS and iSim simulator adoption; touchHLE ARMv7 stack-check link and framework-header failures retained"; }
  { id = "cctools-126-regression"; run = "48657472696"; purpose = "All 126 historical classic-match variants preserved, zero regressions; diagnostic replay only"; }
  { id = "dynamic-release-sdk-parity"; run = "48658812817"; purpose = "Nix-derived release SDK pair matrix and complete tree parity passed"; }
  { id = "central-execution-plan-validation"; run = "48659438185"; purpose = "Unified execution planner preserved original matrices"; }
  { id = "execution-profile-validation"; run = "48659890962"; purpose = "Profile and conservative change selection tests passed"; }
  { id = "execution-inventory"; run = "48659890943"; purpose = "Generated inventory and dependency graph, report only"; }
  { id = "standard-sdk-adapter-smoke"; run = "48659602405"; purpose = "Shared planning, independent simulator builds, sharded assembly and reference smoke passed"; }
  { id = "minidarwin-cross-run-llvm23"; run = "48660130390"; purpose = "Both MiniDarwin LLVM23 diagnostic replicas reused pinned host closure; closest executable still differs by 20 bytes"; }
  { id = "fresh-packaged-cctools-adoption"; run = "48660494407"; purpose = "Fresh independent Scalino parity gate, distinct from historical 126-variant replay"; }
  { id = "fresh-scalino-adoption-verified"; run = "48660494407"; purpose = "Fresh packaged classic linker; all four Scalino matching variants preserved"; }
  { id = "shared-sdk-implementation-validation"; run = "48663386283"; purpose = "Shared profile, source acquisition and evidence publishing configuration"; }
  { id = "automatic-sdk-smoke"; run = "48663615184"; purpose = "Bounded change-selected SDK smoke including repaired PadMint adapter"; }
  { id = "fresh-zig-adoption"; run = "48663680744"; purpose = "Fresh packaged classic linker gate for six Zig matching variants"; }
  { id = "focused-compiler-llvm23"; run = "48663782651"; purpose = "Shared version selection and packaged classic linker focused diagnostic"; }
  { id = "shared-standard-comparator-parity"; run = "48663980911"; purpose = "Replay previous packaged classic reports through common strict comparator"; }
  { id = "zig-fresh-adoption-verified"; run = "48663680744"; purpose = "All six historical Zig fresh variants preserved using packaged classic cctools"; }
  { id = "llvm23-compiler-adoption-verified"; run = "48663782651"; purpose = "25 reproducible compiler/relink diagnostic variants; no native classic match"; }
  { id = "canonical-packaging-parity"; run = "48664803992"; purpose = "Synthetic archive and SHA256SUMS byte parity for shared packaging"; }
  { id = "scalino-mirror-recovery"; run = "48664721156"; purpose = "Fresh automatic smoke of declarative upstream sysroot and hash-locked Maven mirrors"; }
  { id = "remaining-classic-adoption"; run = "48665038742"; purpose = "Fresh RavynOS complete report parity gate; no new qualification implied"; }
  { id = "retired-recovery-alias-check"; run = "48665222401"; purpose = "Validation and live-caller check passed before retiring two redundant dispatch aliases"; }

  { id = "ravynos-fresh-adoption-verified"; run = "48665038742"; purpose = "Complete historical report parity on fresh packaged classic recovery"; }
  { id = "current-cctools-packaged-baseline"; run = "48666103085"; purpose = "957.1 diagnostic 26 attempted, 20 reproducible, zero native matches; old build failed before comparison"; }
  { id = "isim-device-packaged-adoption"; run = "48665979240"; purpose = "Both original iSim device link replicas reproduced upstream incompatible stub failure; not qualification"; }
  { id = "full-clean-classic-packaged-adoption"; run = "48665979312"; purpose = "Full fresh candidate comparison and prior exact match preservation gate"; }

  { id = "classic-adoption-registry-replay"; run = "48667558749"; purpose = "Three verified historical cohorts replayed; ten exact rows and RavynOS all-row parity; no fresh qualification"; }
  { id = "workflow-graph-validation"; run = "48669850794"; purpose = "Actual YAML local dependency graph, 86 workflows and 209 edges, no missing local references"; }
  { id = "derivation-inventory-comparison"; run = "48670133647"; purpose = "Ten unchanged exact derivation identities, report only"; }
  { id = "minimal-junit-smoke"; run = "48669997878"; purpose = "Independent iSim simulator build and classified replica report pilot"; }
  { id = "zig-adoption-retirement-check"; run = "48670384135"; purpose = "Caller check and diagnostic/classification helper validation passed"; }

  { id = "hestia-host-dependency-pilot"; run = "48671339432"; purpose = "Host-only libdispatch cache seed and no-local-build consumer with exact NAR hash parity"; }
  { id = "extended-sdk-derivation-inventory"; run = "48671605317"; purpose = "14 host and SDK derivation identities evaluated, report-only"; }
  { id = "weighted-shard-planner-validation"; run = "48671605169"; purpose = "Synthetic deterministic timing-weighted shard test preserves all replica pairs"; }
  { id = "canonical-native-executor-adoption"; run = "48671749306"; purpose = "Fresh two-target independent canonical Apple build under unified executor; reference pins unchanged"; }
  { id = "historical-linker-junit-dashboard"; run = "48671974549"; purpose = "Historical linker replica classification and JUnit export, no new native qualification"; }
  { id = "full-classic-exact-row-regression-detail"; run = "48672280994"; purpose = "45 prior exact rows, nine current exact rows, 36 missing cases; retain legacy path"; }

  { id = "all-sixteen-derivations"; run = "48672631655"; purpose = "16 evaluated outputs, fourteen unchanged and two added MiniDarwin retargeted outputs"; }
  { id = "classic-readonly-extraction-fix"; run = "48673582677"; purpose = "Read-only archive reuse and twelve-lane focused recovery plan validated"; }
  { id = "classic-focused-retarget-recovery"; run = "48673582663"; purpose = "Fresh six-family retarget exact-row recovery gate, not full classic qualification"; }
  { id = "hestia-qualified-linker-closures"; run = "48673797976"; purpose = "Both complete qualified host closures restored without builds; full NAR and executable parity"; }
  { id = "automatic-timing-refresh"; run = "48674187840"; purpose = "Bounded successful-main historical timing refresh and validation passed"; }
  { id = "measured-weighted-shard-smoke"; run = "48673929631"; purpose = "Measured weighted research and retarget shard smoke; no inferred native qualification"; }

  { id = "focused-classic-recovery-verified"; run = "48673582663"; purpose = "Scoped fresh retarget exact-row gate preserved 39/39 historical rows, 43 current exact rows; full 45-row gate remains independent"; }
  { id = "full-classic-parity-transport"; run = "48675708761"; purpose = "Fresh complete comparison report with Hestia preferred; separate 48682776929 gate preserved all 45 mandatory rows, 49 current exact rows"; }
  { id = "extended-hestia-linker-pilots"; run = "48675276140"; purpose = "Production LLVM23 Hestia and forced artifact transport jobs passed; additional current and LLVM18/22 pilots pending"; }
  { id = "unweighted-shard-control"; run = "48675368479"; purpose = "Same-lane sequential control and observational timing comparison against 48673929631"; }
  { id = "focused-classic-39-row-recheck"; run = "48675789114"; purpose = "39 prior exact rows all retained, 43 current exact rows, zero missing; focused recovery includes all 36 previously absent cases"; }

  { id = "canonical-case-manifest-418"; run = "48676504597"; purpose = "418 planned build jobs, 213 cohorts, not qualification"; }
  { id = "lit-historical-evidence-pilot"; run = "48677209231"; purpose = "Three actual historical lit/FileCheck replay tests passed"; }
  { id = "case-coverage-historical-replay"; run = "48677379490"; purpose = "12 planned/observed successful SDK jobs, missing replica fixture returns full cohort"; }
  { id = "retarget-executor-and-live-coverage"; run = "48677532573"; purpose = "Fresh automatic smoke and selected case reconciliation passed"; }
  { id = "all-workflow-lint-and-launcher-retirement"; run = "48677626218"; purpose = "Structural lint across tracked workflows and surviving strict shell checks"; }
  { id = "central-registry-trigger-parity"; run = "48677840993"; purpose = "Previous exact bounded registry-trigger scopes preserved"; }
  { id = "expanded-hestia-production-transport"; run = "48678131206"; purpose = "Eight production imports passed, Hestia and forced artifact for current cctools and LLVM18/22/23"; }
  { id = "case-driven-retry-matrix"; run = "48678316711"; purpose = "Full replica retry cohort fingerprint and review-only exclusion validation"; }
  { id = "shared-filecheck-assertions"; run = "48678501104"; purpose = "Historical Mach-O checks including signature and wrong-target rejection passed; fresh smoke separate"; }

  { id = "mandatory-variant-catalogue-replay"; run = "48680625108"; purpose = "126 packaged historical and 39 focused exact rows preserved; 45 full baseline enumerated; deliberate missing case rejected"; }
  { id = "frozen-mandatory-catalogue"; run = "48681320983"; purpose = "All seven exact row lists captured from validated historical baseline; not distinct SDK qualification"; }
  { id = "research-xcode-executor-extraction"; run = "48680489126"; purpose = "Shell/configuration validation of extracted research stages and native lifecycle"; }
  { id = "fresh-lit-independent-isim"; run = "48680700291"; purpose = "Two independent fresh lit compilation/link jobs and all three iSim payload comparisons identical"; }
  { id = "additive-derivation-dispatch-validation"; run = "48680849025"; purpose = "Bounded additive derivation selection and callable configuration suite tests passed"; }
  { id = "lnt-report-format-pilot"; run = "48681320983"; purpose = "Real observational CI timing exported in LNT v2 custom schema; upstream package unavailable"; }

  { id = "full-clean-classic-45-row-parity"; run = "48682776929"; purpose = "Fresh full report replay preserved 45/45 historical exact rows, 49 actual exact rows; unrelated failed SDKs remain unqualified"; }
  { id = "nix-only-current-cctools-diagnostic"; run = "48683243284"; purpose = "Fresh packaged 957.1 diagnostic after legacy removal, 26 attempted, 20 reproducible, zero native matches"; }
  { id = "nix-only-llvm23-recovery"; run = "48683243376"; purpose = "Fresh compiler/linker recovery after removal of runner-local cctools"; }
  { id = "shared-fresh-sdk-lit"; run = "48682353119"; purpose = "Common prepared-SDK execution across three assembly families; bounded fresh lit pilots passed"; }
  { id = "modern-diagnostic-variant-catalogue"; run = "48682520254"; purpose = "282 historical diagnostic coverage cases across four reports, zero strict modern historical rows"; }
  { id = "same-commit-shard-benchmark"; run = "48683389937"; purpose = "Same-commit weighted and sequential research arm timing; 48685718763 verified identical comparison rows, weighted 642s versus unweighted 635s runner time"; }
  { id = "pinned-lnt-package-pilot"; run = "48683526591"; purpose = "Pinned local package attempted; Nixpkgs dependency marked broken, no CLI qualification"; }

  { id = "upstream-macho-llvm18-pilot"; run = "48685565175"; purpose = "Eight untouched upstream test executions passed across baseline and patched LLVM18"; }
  { id = "upstream-macho-native-lit-shards"; run = "48686280675"; purpose = "20 upstream diagnostic test executions passed across five configurations with native two-shard coverage"; }
  { id = "shared-assembly-sharding-parity"; run = "48685666295"; purpose = "Eight research and two retarget independent jobs and exact shard coverage passed"; }
  { id = "same-commit-timing-replay"; run = "48685718763"; purpose = "Identical comparison rows and benchmark replay; weighted 642/229s vs unweighted 635/216s runner/build-span"; }
  { id = "resolved-plan-selection-validation"; run = "48686467900"; purpose = "418 canonical case decisions; exact replay and missing selected jobs fixture"; }
  { id = "resolved-plan-live-inventory"; run = "48686468204"; purpose = "Live report-only resolved plan published; no execution qualification"; }
  { id = "combined-cctools-diagnostics"; run = "48686704854"; purpose = "Classic and current independent diagnostic and verification jobs passed"; }
  { id = "consolidated-launcher-caller-check"; run = "48686704804"; purpose = "No executable callers of three retired manual launchers"; }
  { id = "full-classic-fresh-comparison-evidence"; run = "48675708761"; purpose = "Complete fresh comparison artifact; unrelated assembly failures retained; separate 45-row parity replay passed in 48682776929"; }
  { id = "prepared-sdk-live-coverage"; run = "48686704840"; purpose = "Central bounded smoke and prepared-SDK handoff across research, retarget and minimal; execution coverage, not native equality"; }
  { id = "post-retirement-configuration"; run = "48687284681"; purpose = "Configuration validation after launcher retirement and exact-revision replay changes"; }
  { id = "post-retirement-inventory"; run = "48687284843"; purpose = "Central plan and inventory after launcher retirement; report-only"; }
  { id = "parallel-validation-suites"; run = "48689782853"; purpose = "All three independent suites and aggregate artifact gate passed, including initial four native flake checks"; }
  { id = "matching-llvm-initial"; run = "48690124688"; purpose = "Seven of nine configurations passed; LLVM23 pair stopped before lit due to release 23.1.7 versus packaged 23.1.5"; }
  { id = "sdk-unique-statistics"; run = "48690124804"; purpose = "Three clean-comparison cohorts mapped 39 unique observed candidates without unmatched aliases; diagnostic counts only"; }
  { id = "historical-replay-matrix-parity"; run = "48690414063"; purpose = "Four immutable historical cohorts and exact original diagnostic report parity passed"; }
  { id = "expanded-flake-checks"; run = "48690413942"; purpose = "All independent validation suites including seven native flake checks passed"; }
  { id = "native-check-upstream-matrix"; run = "48691060832"; purpose = "Pinned nix-github-actions generated exact matrix and all eight flake checks built independently"; }
  { id = "handmade-reprotest-raw-transport"; run = "48691060785"; purpose = "Build path and timezone passed; umask varied only outer diagnostic archive member modes in diffoscope, not an Apple qualification"; }
  { id = "historical-workflow-timeline"; run = "48691120254"; purpose = "Unified dashboard generated bounded actual workflow execution history; not payload qualification"; }
  { id = "bounded-linker-dispatch-validation"; run = "48691252423"; purpose = "Single-version linker selection, independent replica coverage and bounded budget tests passed; actual changed-linker execution not yet verified"; }
  { id = "matching-llvm-repaired"; run = "48691060915"; purpose = "All nine upstream Mach-O configurations passed with matching LLVM22.1.8 and 23.1.5 release pins; 48 test executions, diagnostic only"; }
  { id = "consolidated-snapshot-parity"; run = "48691470288"; purpose = "All five historical comparison cohorts and byte-identical report parity passed, including the snapshot replacement"; }
  { id = "configuration-adapter-extraction"; run = "48692941102"; purpose = "All configuration, historical and adapter suites passed after moving 37 inline steps into callable scripts"; }
  { id = "composable-experiment-preset-validation"; run = "48693130680"; purpose = "All native flake checks including exact existing-plan parity for six named presets passed"; }
  { id = "historical-byte-diagnostics-initial"; run = "48693130769"; purpose = "Native UUID exact report passed; MiniDarwin JSON serialization key-order differences prevented raw-byte parity; subsequent semantic parity required"; }
  { id = "canonical-reprotest-transport"; run = "48691591622"; purpose = "All three same-run environment variation checks passed with canonical outer diagnostic transport; no Apple equivalence qualification"; }
  { id = "historical-byte-diagnostics-parity"; run = "48693450513"; purpose = "Three consolidated read-only reports matched all original report values; JSON object key ordering ignored, non-JSON bytes exact"; }
  { id = "extracted-sdk-adapter-smoke"; run = "48692941170"; purpose = "Fresh iSim and Scalino independent pairs, comparisons and selected-case coverage passed after adapter extraction"; }
  { id = "differential-uuid-first"; run = "48693450456"; purpose = "Both unmodified and patched LLVM22 independent linker pairs completed; both Apple jobs stopped on macOS Bash 3.2 empty array nounset before linking; no Apple comparison qualification"; }
  { id = "shared-payload-first-validation"; run = "48694484879"; purpose = "Initial shared evidence verification and comparator migration passed all validation suites"; }
  { id = "shared-payload-native-fresh"; run = "48694484863"; purpose = "Fresh independent Apple canonical builds and comparison passed using shared payload helper"; }
  { id = "shared-payload-generated-fresh"; run = "48694484983"; purpose = "Fresh generated SDK build and comparison completed using shared verification"; }
  { id = "shared-payload-replay-initial"; run = "48694879399"; purpose = "Both classic target reports and six of eight application/SDK replays exact; generated baseline predates comparator change and isolation diagnostic diff header mtimes differ; failures retained"; }
  { id = "shared-payload-replay-parity"; run = "48695125872"; purpose = "All ten replay jobs passed: two classic targets and eight application/SDK cohorts; exact result tables and JUnit, diagnostic diff header timestamps ignored only where documented"; }
  { id = "shared-payload-edge-validation"; run = "48694879371"; purpose = "All validation suites passed including tampered/missing/uncovered payload rejection, run and replica identity, and shared JUnit status fixtures"; }
  { id = "shared-source-run-verifier-parity"; run = "48695378814"; purpose = "All ten payload replay jobs passed after shared source-run verification"; }
  { id = "shared-source-run-modern-parity"; run = "48695378856"; purpose = "All five historical modern comparison and parity pairs passed"; }
  { id = "declared-comparison-contracts"; run = "48695951985"; purpose = "All existing ten payload report parity cases passed with declarative provenance requirements"; }
  { id = "expanded-minimal-comparator-parity"; run = "48696129116"; purpose = "All thirteen payload replay cases passed, including object-link report parity, iSim metadata equality, and preserved historical Objective-C failure"; }
  { id = "declared-contract-validation"; run = "48696128942"; purpose = "All configuration suites passed including named contract and extracted comparator checks"; }
  { id = "stage-plan-native-cli"; run = "48697847017"; purpose = "All configuration suites passed with native Nix plan command and stage-plan matrix checks"; }
  { id = "grouped-linker-same-commit"; run = "48697968533"; purpose = "Four separate and two grouped replica jobs, both comparison report pairs and exact original hash/byte-difference parity passed; diagnostic relinks only"; }
  { id = "consolidated-mold-uuid"; run = "48698165453"; purpose = "Four shared historical diagnostic reports passed parity including original Mold UUID report bytes"; }
  { id = "artifact-id-payload-parity"; run = "48701181093"; purpose = "All thirteen historical comparator jobs passed exact report parity with direct ID downloads and native ZIP digest checks"; }
  { id = "artifact-id-byte-parity"; run = "48701181162"; purpose = "All four historical byte diagnostics passed"; }
  { id = "artifact-id-relink-parity"; run = "48701181091"; purpose = "Eight historical-input relink executions and both original report comparisons passed"; }
  { id = "artifact-id-validation"; run = "48701181198"; purpose = "All validation suites passed with synthetic artifact verification fixtures"; }
  { id = "frozen-metadata-modern-parity"; run = "48701765077"; purpose = "All five modern comparison and report parity pairs passed, including shared verified native ZIP transport"; }
  { id = "frozen-metadata-payload-parity"; run = "48701764993"; purpose = "All thirteen historical comparator jobs passed using frozen source metadata where eligible"; }
  { id = "frozen-metadata-byte-parity"; run = "48701765090"; purpose = "All four historical byte reports passed parity"; }
  { id = "frozen-metadata-relink-parity"; run = "48701764936"; purpose = "All eight historical relink execution rows and both original report comparisons passed"; }
  { id = "frozen-metadata-validation"; run = "48701764986"; purpose = "All configuration and adapter suites passed"; }
  { id = "budget-gated-relink"; run = "48703508072"; purpose = "All eight relink rows and both report comparisons passed with admission and bounded fanout"; }
  { id = "budget-gated-payload"; run = "48703508074"; purpose = "All thirteen payload replay cases passed"; }
  { id = "budget-gated-byte"; run = "48703508195"; purpose = "All four historical byte diagnostics passed"; }
  { id = "budget-gated-modern"; run = "48703508079"; purpose = "All five comparison and report parity pairs passed with zero live historical inventory lookups"; }
  { id = "budget-gated-validation"; run = "48703508109"; purpose = "Configuration and adapter suites passed"; }
  { id = "central-historical-replay"; run = "48704325372"; purpose = "All four historical families passed coordinated replay using one admitted source manifest"; }
  { id = "full-aligned-relink-parity"; run = "48704525864"; purpose = "All fourteen relink executions and both comparisons passed, including exact combined report bytes from three original aligned cohorts; standalone aligned launcher retired"; }
  { id = "central-shared-zip-parity"; run = "48704952660"; purpose = "Complete central historical replay succeeded with bounded shared original ZIP bundle and independent digest checks"; }
  { id = "native-offline-checks"; run = "48706899382"; purpose = "Native offline Nix evidence and report checks built successfully alongside all configuration suites"; }
  { id = "complete-nix-v4-graph"; run = "48707578933"; purpose = "Complete previous/current recursive derivation graphs evaluated successfully with version-aware graph normalization"; }
  { id = "routine-validation-selection"; run = "48708375715"; purpose = "Routine configuration and adapter validation passed with explicitly unselected historical validation skipped"; }
  { id = "shared-app-packaging-generated-c"; run = "48708857545"; purpose = "All four fresh generated C builds and comparison passed using shared canonical packaging"; }
  { id = "shared-app-packaging-checks"; run = "48708857537"; purpose = "Native canonical archive parity fixture and configuration validation passed"; }
  { id = "family-selective-zip-parity"; run = "48710065573"; purpose = "Complete central historical replay passed with selective original ZIP distribution and independent digest verification"; }
  { id = "report-only-archive-transport"; run = "48709084688"; purpose = "Durable report-only archive preparation, transport and inner report verification passed"; }
  { id = "shared-probe-observed-outcomes"; run = "48708375687"; purpose = "Fourteen fresh probe executions passed; Apple SDK Gen hosted and Omarchy UIKit failures retained; additional four successful replica pairs matched"; }
  { id = "legacy-sdk-probe-retirement-parity"; run = "48715136788"; purpose = "Eight exact successful probe evidence comparisons and two preserved Apple SDK Gen hosted failures passed across legacy and shared executors; original probe launchers retired"; }
  { id = "mold-uuid-consolidated"; run = "48786260042"; purpose = "52 independent UUID and signature controls; not native payload qualification"; }
  { id = "mold-synthetic-exact"; run = "48878118585"; purpose = "Four exact synthetic-identity relinks, not genuine native linker qualification"; }
  { id = "mold-shared-classic"; run = "48873900608"; purpose = "Ten exact shared-linker and classic relinks"; }
  { id = "mold-fresh-cross-host"; run = "48875151090"; purpose = "Fresh full app comparison; macOS workers cancelled"; }
  { id = "mold-package-migration-first"; run = "48880409226"; purpose = "First Nix migration attempt; sandbox patch path failure"; }
  { id = "mold-package-migration-retry"; run = "48880769898"; purpose = "Corrected Nix package migration parity gate"; }
  { id = "llvm-synthetic-metadata"; run = "48879109771"; purpose = "Synthetic identity diagnostic, never genuine native qualification"; }
]
