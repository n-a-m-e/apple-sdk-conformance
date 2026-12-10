# Apple SDK conformance

Independent, GitHub-hosted comparisons of official Apple builds and open-source SDK candidates. No CommonGround-specific code, vendored applications or SDKs. Prefer declarative Nix inputs and upstream build commands. No App Store, paid infrastructure or self-hosted runners.

## Permanent architectural rules

This repository is a declarative orchestration and verification project, not an SDK, compiler, application collection or build-system implementation. These constraints apply to all future development.

1. No vendored applications.
2. No vendored SDKs.
3. No Git submodules unless absolutely necessary.
4. No custom compiler or SDK implementations.
5. No custom binary comparison engine.
6. No manually maintained compatibility matrix.
7. No unnecessary Python or shell scripts.
8. No Docker.
9. No self-hosted runners.
10. No paid infrastructure.

Prefer declarative Nix definitions, pinned upstream sources and packages, existing upstream build systems and standard GitHub Actions workflows. Reference applications and SDKs are fetched by runners from their original repositories, not committed here. Pin immutable revisions and integrity hashes; resolve updates explicitly. Use existing comparison tools such as cmp, SHA-256, diffoscope and LLVM. Generate compatibility results from actual CI evidence, not manually assigned success statuses. Prefer a single declarative reference/SDK registry and derive job matrices from it rather than duplicate lists. Use only standard free GitHub-hosted runners for this public repository; do not enable paid runner capacity or external paid services.

Minimal shell glue within workflows is permissible when an existing declarative interface or upstream action cannot do the work; keep it small, explain why it is required, and remove it when upstream functionality replaces it. Submodule exceptions require demonstrated necessity and an explicit recorded rationale; fetching a separately pinned upstream repository is preferred. Do not circumvent any rule by introducing a fork, generated source committed to this repository, or another paid or self-hosted service.

Exact reproducibility gates remain mandatory. A reference qualifies only when independent builds and comparison evidence satisfy the declared scope; mixed-toolchain probes, incomplete builds and unexplained mismatches do not qualify. Do not weaken the gate to make CI pass. Preserve historical evidence separately from automatically generated current results.

## First milestone: source retrieval

All active sources in `flake.nix` are pinned to upstream commit IDs inspected through the GitHub API. They are source-only inputs, not locally maintained forks. The root licence files were inspected; this is not a comprehensive audit of dependencies, embedded assets or individual examples.

| Source | Root licence | Proposed use |
| --- | --- | --- |
| Day Showcase | Apache-2.0 | Official macOS reproducibility reference |
| Omarchy Apple Dev | MIT | Native examples |
| Kotlin KMP App Template | Apache-2.0 | Compose reference app |
| PeopleInSpace | Apache-2.0 | Networking and native data reference |
| isim | Apache-2.0 | Compatibility fixtures |
| graphics.gd | MIT | Graphics examples/tooling |
| PadMint | MIT | Native examples/tooling |

Not every source is a standalone app; exact build targets and fixture-specific licences must be checked separately before compilation or distribution.

### Candidates on hold

- Pinball-NS: `ReiniShari/Pinball-NS@0d69d288e0904d550a0243c5ab4db00b425e82b0`; no root licence found, no ROM needed or fetched here. Confirm permission before including in build or distribution experiments.
- xcross examples: `arxdeus/xcross_examples@c4619b8237fe58504ab8dc3c6245bbab210700ca`; examples are a separate submodule of `arxdeus/xcross` (parent commit `c9d6122f93ba64276e9d08b51d24db2a52cbcd42`). Parent licence is AGPL-3.0; no separate root licence was found in the examples repository. Verify fixture licence before enabling.

## CI

The fetch workflow uses GitHub-hosted Linux and macOS runners to resolve the source-only flake and retrieve its inputs. It executes no upstream application code and uploads only the generated lock and source-path metadata. The first run generates a candidate `flake.lock`; compare both runners' lock files and commit the reviewed lock before subsequent compilation. The workflow does not automatically write to the repository.

The reviewed source lock is committed. `official-xcode.yml` builds PadMint, KMP App Template and PeopleInSpace twice independently with official Xcode 26.3 and compares the canonical unsigned application payloads (and PadMint's original IPA). Exact byte comparison and recorded build-environment equality are required; no differences are waived.

`investigate-differences.yml` automatically runs after each completed official conformance run on main, including failures, without rebuilding. It verifies the originating run, downloads its existing evidence with a read-only token, checks hashes and records failed or missing builds. On archive mismatches it invokes pinned Nixpkgs diffoscopeMinimal and LLVM, publishing text/HTML reports, environment and file-list diffs, SHA-256 digests and tool exit statuses. Reports are bounded; unsupported formats or a diagnostic timeout may leave differences unexplained. A manual run accepts a completed official workflow run ID while its artifacts remain available. No application code or uploaded executable is executed by the diagnostics workflow. Diagnostic results cannot override the exact comparison gate.

## Qualified official Apple reference: PadMint

On 10 December 2026, two independent GitHub-hosted ARM64 macOS jobs built the pinned PadMint source with its upstream unsigned IPA script. The comparison job succeeded: both SHA-256 checks passed, recorded environments matched, canonical application archives matched byte-for-byte, and original upstream IPAs matched byte-for-byte.

- Source: `chrissotraidis/padmint@2b97cc091e591e18c2c853534196490f9013ed2c`
- Source NAR hash: `sha256-174clqHJ9sdm3CbE3XdfxBM13HdRL9Ks+9RIpArfoak=`
- Experiment commit: `22d43a30a437e69bda6b6eccf1ea8f2dc42d999f`
- [Official workflow run](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48441059461)
- [Replica 1](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48441059461/job/148792551956), [replica 2](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48441059461/job/148792551913), [successful comparison](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48441059461/job/148794573172)
- Runner image: `macos26/20261130.0538.1`; ARM64; macOS 26.7.2 (25G332)
- Xcode 26.3 (17C529); iPhoneOS SDK 26.2 (23C57); XcodeGen 2.44.1
- Nixpkgs: `300bae71132bafa9129482de1f63f66e7dd22543`
- Canonical payload.tar SHA-256: `240c829933472f25dd61077df63566758edc27381af1e64e2d0dc8e62e4ba597`
- Original PadMint-ios-unsigned.ipa SHA-256: `24cdbf15e6bb1ecc60664470cc05af04abe39048577cee7159eac8908dcbacdc`

The machine-readable historical baseline is in `references/padmint-official.json`. It records evidence rather than vendoring the built app. CI artifacts expire; the pinned sources, build definition, digests and linked run provide the reference for independent rebuilding. This establishes repeatability for this source and tested environment, not for every Xcode version, different absolute build paths, or the Kotlin reference apps. The same-path policy intentionally follows the upstream packaging script. No runtime, alternative SDK, or production release qualification is implied. Kotlin builds in the initial run failed on an Xcode argument conflict; the corrected experiment is tracked separately.

Next: reproduce this reference again, then investigate alternative SDKs against the qualified PadMint baseline; qualify Kotlin and other fixtures independently.

The second official experiment ([run 48441536197](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48441536197)) produced two more successful PadMint builds whose individual payload and IPA hashes match the qualified baseline. The historical record distinguishes these log observations from the completed original exact comparison gate. No additional qualification is claimed for other references until their independent comparisons complete.

### Verified PadMint cross-image discrepancy (10 December 2026)

The [third experiment](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48442536157) used different macOS runner images (26.7.3 / 25G342 versus 26.7.2 / 25G332), despite the same Xcode 26.3 and SDK 26.2. Direct inspection of artifacts 16353354076 and 16353412214 found precisely one changed byte in the 3,225,600-byte canonical payload archive: `PadMint.app/Info.plist`, key `BuildMachineOSBuild`, value `25G342` versus `25G332`. All six other regular files, including the 2,577,664-byte Mach-O executable (SHA-256 `8eab22c4ca89390923aa282b26e66be97f288dfe53336f54d7c01c893a7c0761`), were byte-identical, as were member ordering, paths, modes, types and link targets. The original IPA also differs, with Info.plist its only differing uncompressed member. The earlier two same-environment comparison runs passed. The new pair fails strict complete-payload equality; the earlier qualification is scoped to its exact recorded environment. Keep host-build metadata and original outputs intact. A normalized comparison could aid diagnosis, but cannot establish strict reproducibility. Do not assume that a GitHub-hosted runner label pins an immutable image. Historical evidence is preserved in `references/padmint-official.json`.

## Expanded reference suite

All seven source repositories now have explicit experimental build entries. Day Showcase uses its published Cargo.lock and the matching Day CLI 0.7.20, with no signing; any dependency lock mutation is a failure. Omarchy's upstream HelloApp.swift and isim's upstream HelloCounter Objective-C sample use small XcodeGen project specifications (no copied application source). The graphics.gd Hello World example is fetched at pinned samples-branch commit cb9adea684265b53f7eabb6bb5d1d6d616649197; its own go.mod/go.sum lock the graph, including the graphics.gd library revision (which differs from the repository's separately pinned release input). Its normal export uses Zig/LLD and its own SDK even on macOS. The experimental job tries the generated Godot Xcode project using Apple's final linker, but cannot qualify as an official Apple-only reference until the Go/native archives have an audited official-SDK route. The existing diagnostic job reports that distinction. No additional reproducibility results are claimed until pairs complete.

## Alternative SDK experiments on Linux

The declarative candidate registry is `sdks.nix`. The first executable experiment uses upstream isim 0.36.0 and its existing `isim cc` compiler frontend for the original HelloCounter Objective-C sample, alongside two independent official Xcode x86_64 iOS simulator builds. The Linux release is checked against its published GitHub asset SHA-256, recorded independently by each job; this digest is not yet committed as a fixed-output Nix hash. The existing pinned sample source is identical; the Apple build uses XcodeGen and the Linux build uses the upstream compiler frontend with the upstream plist. These packaging and compiler differences are deliberately reported, not normalized away. Both hosts target the simulator at iOS 17.0. This is not a comparison with the verified ARM64 PadMint device IPA, and an isim simulator result cannot qualify a physical iPhone SDK. The separate workflow compares each pair and the cross-SDK payload, and preserves diffoscope diagnostics. Other candidates remain disabled until provenance, licences and matching official targets are established. No SDK sources are copied to this repository and no Apple SDK is downloaded on Linux.

### Additional Linux-only SDK probes

`sdk-probes.yml` derives its paired experiment matrix from `sdks.nix`. graphics.gd exposes handwritten API declarations and existing upstream ABI-test generators; we use those unchanged with Zig from pinned Nixpkgs. apple-sdk-gen is an Apache-2.0 generator whose public documentation and header inputs need further provenance/locking review; the restricted generation and Objective-C syntax probe avoids Xcode and Swift runtime downloads. Neither probe qualifies a complete application nor claims equivalence to Apple's SDK. Generated SDK files are temporary; only test evidence is uploaded. OpenUIKit and OneiOS are recorded as further candidates, not enabled. The original isim attempt retrieved the release successfully but failed to find UIKit headers using Nix's wrapped Linux compiler; the workflow now explicitly uses the unwrapped LLVM compiler and framework search path. That workflow is manual-dispatch only to avoid duplicating its outstanding Apple builds when the candidate registry changes. The new Linux-only probes run automatically.

### Further open SDK experiments

The Linux probe matrix includes PadMint's ARM64 C/C++ native game-module SDK pipeline (`scripts/ios-module-probe.py`), reusing upstream digest-pinned dependencies and its public unsigned test fixture. Only module hashes and diagnostic metadata are retained. This is not a build of PadMint's SwiftUI library app. touchHLE's common-3.0-sdk v0.3.7 is tested with its upstream CI zlib fixture, pinning both source repositories separately and checking the published SDK asset digest at retrieval. It targets legacy ARM32, not current ARM64 iOS; the release digest must be permanently pinned before qualification. TinyGo macos-minimal-sdk, PureDarwin, OSXCross and Scalino are registered as Darwin/macOS controls only. Prior graphics.gd and apple-sdk-gen probes failed on a missing Darwin sys/types.h and Python httpx, respectively; the revised jobs explicitly provide those dependencies. Probe results do not establish complete application reproducibility or official Apple equivalence.

## Declarative Xcode reproducibility profile

`xcode-policy.nix` defines the experimental unsigned device-build inputs. It generates a standard `.xcconfig` with `nix eval --raw --file xcode-policy.nix xcconfig` and supplies it through Xcode's native `XCODE_XCCONFIG_FILE`. No upstream source, Xcode binary, generated plist or finished app is patched. The default push experiment is two independent PadMint builds; manual dispatch can exercise all seven or retain the historical baseline-all mode.

The profile explicitly selects the previously qualified host metadata (25G332, 26.7.2), including the related actual, major, minor and macOS-target macro values. It checks the exact Xcode and iPhone SDK version/build, uses fixed source/derived/cache paths, source-locked timestamps via SOURCE_DATE_EPOCH where upstream respects it, fixed locale/time zone, deterministic archive/Python/Swift environment settings, neutral Git config, umask, architecture and unsigned/no-index-store settings. Nix pins git, Python, zip, unzip, GNU tar and XcodeGen; exact observed Zulu versions are declared for the Kotlin applications. Upstream product identifiers, deployment targets and dependency locks are not overridden. The macOS target macro is SDK-conditional rather than changing iOS deployment settings. Rust and Go toolchain resolution and complete transitive dependency locking remain separate work; resolved compiler versions are recorded, not falsely claimed hermetic. Host-only utilities and asset/Swift/linker behaviour may still vary. The selected metadata is an experimental canonical value, not a statement about the real machine; the real OS, runner image and host tool hashes remain evidence. No App Store submission is attempted.

Sources: [Chromium build settings](https://chromium.googlesource.com/chromium/src/+/refs/tags/147.0.7683.0/ios/third_party/webkit/BUILD.gn), [Native Aerials reproducibility](https://github.com/JasonLNG/native-aerials-support-26/blob/30a57b813ae195d1e67e755e7cb1c3b4cb62f3d3/REPRODUCIBILITY.md), [rules_applecross metadata](https://github.com/apple-cross-toolchain/rules_applecross/blob/1db4d17f85e9771cc45ba807a0c2d6fc5b4ddcf6/toolchain/stubs/sw_vers.sh), and [Apple Swift Build settings](https://github.com/swiftlang/swift-build/blob/699778aebe865b080d2b5c4eab6d1c64a46fe0b1/Sources/SWBCore/Settings/Settings.swift).

The historical baseline requires identical actual recorded environments and bytes as before. The separately labelled controlled experiment requires identical declared inputs, verified generated metadata, and exact original unsigned IPA (where applicable) and canonical complete payload bytes. Actual host differences are deliberately the variable under test, never removed from provenance. Matching outputs on two runners with the same OS image cannot establish cross-OS independence. Diagnostics derive the reference list from the actual run's build jobs and distinguish controlled from baseline evidence. The controlled profile is not qualified until CI passes; no diagnostic normalization is accepted.

## Deterministic linker and dependency evidence

The [controlled PadMint comparison](https://github.com/n-a-m-e/apple-sdk-conformance/actions/runs/48449010589) passed exact complete payload and original IPA comparisons across macOS builds 25G342 and 25G332. Historical evidence is retained separately in references/padmint-controlled.json. The next controlled profile explicitly enables LD_DETERMINISTIC_MODE and LD_GENERATE_MAP_FILE and verifies effective settings in PadMint. Separate manual day-flags and link-diagnostics profiles exercise Day's selector/debug-path flags and Apple's debug snapshot option; no assumption is made that they improve outputs. Link maps are collected for successful and failed builds; SDK-containing snapshots are not published. Nix additionally pins coreutils, findutils, diffutils, file and libarchive. Original upstream scripts and Apple-specific tools are preserved. dependency-policy.nix describes recording for all seven references: immutable source lock, candidate resolved Maven artifact hashes, Konan dependency NAR hash, Cargo/SwiftPM locks and Go sample locks. These are discovery evidence, not a completed trusted fixed-output dependency lock or offline build. No changes to upstream application source are required.

### Independent resource, linker, environmental and signing probes

`tool-probes.nix` pins the two alternative actool sources and common upstream rules_applecross CleanRoom resource fixture. `tool-probes.yml` schedules two clean Apple and two Linux builds per alternative, builds the Rust tools with their committed Cargo locks, records a candidate vendor NAR hash, and compares original resource outputs with cmp/SHA-256 and diffoscope. The official tool is pinned to Xcode 26.3; the alternative implementation's documented Xcode 27 reference may differ. Additional AppleCross ibtool and pngcrush compilation is a capability probe only. The linker job compares Apple ld and LLD using the same actual object and official SDK on macOS, not on Linux, without redistributing SDK files. The Linux reprotest control varies path, timezone and umask for an existing upstream C fixture. The rcodesign job checks the pinned tool's capabilities; it does not sign, notarize or qualify an app. No relaxed compatibility, vendor directories or compiler implementation is added. All probes are experimental, and a mismatch or missing output is a failed comparison, not a qualified Apple reference.

### Continued testing

Run 48451238876 reproduced both controlled PadMint outputs exactly, including the prior profile's hashes, after explicit linker determinism and map settings. The official actool pair in 48451427219 also matched. The viraptor compiler built successfully but emitted only the partial plist for the universal icon fixture; preserve incomplete resource archives for diagnosis and require Assets.car rather than treating matching incomplete outputs as success. AppleCross Cargo rejected its committed lock, so the next attempt uses upstream Bazel 9.3.2 via Nix bazelisk and native targets, retaining any resolved module lock as candidate evidence. Reprotest is absent from pinned Nixpkgs; this exploratory job uses Ubuntu's packaged version and records the installed version (not a pinned Nix dependency). The Apple/LLD object link succeeded on both but binaries differed, so add load-command and disassembly diffs. The rcodesign capability probe succeeded; follow up with ad-hoc sign and verify of the previously verified unsigned PadMint artifact, with two signing invocations on one Linux machine (not independent signing hosts or App Store qualification). Add missing h2 for apple-sdk-gen. The next automatic official run exercises all seven references under the controlled profile. Original upstream Day and graphics.gd blockers are not assumed resolved. Git config isolation applies during builds and is released for checkout cleanup.

### Targeted retest after the controlled suite

Run 48452435907 passed strict comparisons for PadMint, KMP App Template, isim and Omarchy; Omarchy canonical payload SHA-256 is 0ea9d0f9d0f041dc7c347072192df7680e02eb6a26eecd97a6e207c5019065d5. PeopleInSpace still differs in its executable despite identical declared inputs and host evidence, including UUID and instruction operands (diagnostic run 48455561230). Collect intermediate archive/object hashes and Kotlin symbol tables to locate the earliest difference; no post-build normalization. Day's current upstream source explicitly requires Xcode 27's project.xcproj format, so select the standard xcode-27 hosted runner and exact documented Xcode 27.0 (27A266a), record its SDK build and compare it between replicas, separately from the Xcode 26.3 reference set. The graphics.gd tool must itself compile for the host before targeting iOS; the route remains mixed-toolchain and cannot qualify as official. Default push scope now retests only these three unresolved references; controlled-all remains available. AppleCross's Bazel compilation succeeded but the hash utility invocation failed; explicitly use system sha256sum for that probe. rcodesign's own verifier warns it is buggy and rejects its ad-hoc output with a CMS parsing error. Preserve that failure in evidence, compare two signed copies and independently use Apple codesign on a Mac. No real certificate, signing key, or notarization is involved. The reprotest Linux control already passed; it does not demonstrate iOS reproducibility. Git config isolation now uses a writable private file, with normal HOME Git config restored during cleanup.

### Six successful official reference pairs; next targeted controls

Run 48472388843 verified PeopleInSpace and Day Showcase, recorded in references/controlled-suite-20261210.json. PeopleInSpace's two artifacts have identical 51 intermediate object/archive/interface hashes, Kotlin symbol table, Gradle artifact hashes and Konan dependency hash. This is a matching pair, not a resolution of previous nondeterminism. Repeat PeopleInSpace; do not rerun the four previously successful applications by default. Day's original IPA matched under Xcode 27.0. graphics.gd now reaches Godot export and linking but fails export icon validation and lacks the host GDExtension library; test the upstream macOS run/import path before the iOS export. The graphics.gd path is still mixed-toolchain. AppleCross's two Linux resource outputs match; diffoscope identified Xcode 27 vs 26.3 CoreUI/compiler identity metadata in Assets.car. Compare AppleCross against two official Xcode 27.0 builds, keeping Xcode 26.3 for viraptor. Viraptor does not emit the required universal icon assets, so its incomplete outputs remain failed. Both Apple ld and LLD link the same object but generate different load commands and ARM64 instructions (including address relaxation and symbol stub layout). No binary equivalence is claimed. rcodesign produced matching signed copies and Apple codesign accepted both; now test signing on independent Linux runners. Its own verifier's CMS error is preserved, not waived by claiming that verifier passed. Previous Linux graphics.gd ABI probes and touchHLE zlib probe pairs have matching result hashes and recorded source/toolchain evidence; these are narrow probes, not complete applications.

### Linux SDK diagnostic retest

Retest the previously untested isim correction on two standard Ubuntu runners and two official simulator references. The SDK header layout and Clang search paths are retained as evidence even when compilation fails. Apple simulator builds now receive the existing Nix Xcode configuration (the device-only architecture setting does not apply). The strict simulator payload and environment comparisons remain in place. apple-sdk-gen's last generated sysroot failed hosted compilation in stdint.h; preserve that failure and separately diagnose with Clang's freestanding header mode, which is not a successful hosted application compilation. PadMint's latest failure was a connection reset downloading its digest-pinned upstream LLVM archive, so retry the original upstream command with the same working directory rather than substituting SDK files. No generated SDK is uploaded.

### Direct cross-platform evidence

In run 48477739530, direct artifact comparison confirms that official Xcode 27.0 (27A266a, iOS SDK 27.0 / 24A430) and Linux AppleCross produce exactly identical complete resource archives for the upstream CleanRoom catalogue, with matching fixture-source evidence. This is one cross-platform pair; the full independent-pair comparison remains pending. Separate Linux signing jobs produced byte-identical ad-hoc-signed archives. Both rcodesign verification exit codes remain 1; official Apple verification of this new pair was queued when this evidence was recorded. Exact evidence is in references/resource-signing-20261210.json. No broader resource or production signing qualification is inferred.
