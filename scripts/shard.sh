#!/usr/bin/env bash
# One runner executes a disjoint shard; replica 1 and 2 never share products.
set -euo pipefail
# Apply the existing application umask consistently to all measurement routes.
umask 022
case "$REPLICA" in 1|2) ;; *) exit 2;; esac
shard=$(jq -ce --arg s "$SHARD" --arg runner "$RUNNER_LABEL" '.shards[] | select(.id==$s and .runner==$runner)' plan.json)
mkdir -p shard-evidence
# Clear inherited experiment controls once; each worker gets only its own runtime.
while IFS= read -r name; do unset "$name"; done < <(compgen -e | grep '^CG_' || true)
while IFS= read -r id; do
  # Every case receives a fresh private scratch directory and evidence tree.
  rm -rf evidence payload
  mkdir evidence
  cp run.json evidence/identity.json
  jq -ce --arg id "$id" --argjson replica "$REPLICA" \
    '(.cases[], .regressionCases[]) | select(.id==$id) | .+{replica:$replica}' plan.json > evidence/case.json
  case "$(jq -er '.suite // .appDefinition.kind' evidence/case.json)" in
    upstream-macho|upstream-llvm) entry=scripts/upstream-lit.sh;;
    compiler-suite) entry=scripts/compiler-suite.sh;;
    classic-ld64) entry=scripts/ld64-regressions.sh;;
    xcode-project) entry=scripts/project-build.sh;;
    asm|c|objc) entry=scripts/build.sh;;
    *) exit 2;;
  esac
  mapfile -t runtime < <(jq -r '.runtime // {} | to_entries[] | "\(.key)=\(.value)"' evidence/case.json)
  # Record only explicit non-secret environment fields, never a full env dump.
  {
    uname -srm
    printf 'image=%s/%s\nrunner=%s/%s\n' "${ImageOS:-unknown}" "${ImageVersion:-unknown}" "${RUNNER_OS:-unknown}" "${RUNNER_ARCH:-unknown}"
    printf 'locale=%s\ntimezone=%s\nzero_ar_date=%s\numask=%s\n' "${LC_ALL:-unset}" "${TZ:-unset}" "${ZERO_AR_DATE:-unset}" "$(umask)"
    nix --version
    if [ "$(uname -s)" = Darwin ]; then sw_vers; else cat /etc/os-release; fi
  } > evidence/host.txt
  rc=0
  # Retain diagnostics for failed preparations and builds, not just their exit code.
  scratch=$(realpath "$(mktemp -d "$RUNNER_TEMP/conformance.XXXXXX")")
  env "${runtime[@]}" CASE_TMP="$scratch" CASE_EVIDENCE="$PWD/evidence" bash -c '
    set -euo pipefail
    stage=setup
    trap "if (( \$? )); then echo \"\$stage\" > \"\$CASE_EVIDENCE/failure-stage.txt\"; fi" EXIT
    sdk=$(jq -r .sdk evidence/case.json)
    target=$(jq -r .target evidence/case.json)
    sdkname=iphoneos
    case "$target" in simulator*) sdkname=iphonesimulator;; esac
    if [ "$sdk" = apple ]; then
      policy=$(nix eval --json --file xcode-policy.nix)
      export DEVELOPER_DIR="$(jq -er .xcodePath <<< "$policy")"
      test -d "$DEVELOPER_DIR"
      xcodebuild -version > evidence/xcode.txt
      grep -Fx "Xcode $(jq -er .xcodeVersion <<< "$policy")" evidence/xcode.txt
      grep -Fx "Build version $(jq -er .xcodeBuild <<< "$policy")" evidence/xcode.txt
      xcrun --sdk "$sdkname" --show-sdk-version > evidence/sdk-version.txt
      xcrun --sdk "$sdkname" --show-sdk-build-version > evidence/sdk-build.txt
      test "$(cat evidence/sdk-version.txt)" = "$(jq -er .iosSDKVersion <<< "$policy")"
      expected=$(jq -r .iosSDKBuild <<< "$policy")
      if [ "$sdkname" = iphoneos ] && [ "$expected" != null ]; then
        test "$(cat evidence/sdk-build.txt)" = "$expected"
      fi
    fi
    source scripts/dependencies.sh
    key=$(jq -r "(.appDefinition // .source).sourceKey // empty" evidence/case.json)
    if [ -n "$key" ]; then
      src=$(dependency_package "source-$key")
      src=$(realpath "$src/source")
      test -d "$src"
      nix hash path "$src" > evidence/source.nar
    fi
    case "$1" in scripts/build.sh|scripts/compiler-suite.sh)
      if [ "$sdk" = apple ]; then
        sdk_root=$(xcrun --sdk "$sdkname" --show-sdk-path)
      else
        sdk_root=$(dependency_package "sdk-$sdk-$target")
        nix hash path "$sdk_root" > evidence/sdk.nar
      fi;;
    esac
    # Trace only the reviewed adapter commands, not the inherited environment.
    PS4="+ "
    set -x
    source "$1"
    case "$1" in scripts/build.sh|scripts/project-build.sh)
      stage=collect
      publish="$CASE_EVIDENCE/../payload"
      mkdir -p "$publish"
      cp "$exe" "$publish/executable.tmp"
      mv "$publish/executable.tmp" "$CASE_EVIDENCE/executable"
      if [ -n "${bundle_dir:-}" ]; then
        stage=package
        if [ "$1" = scripts/build.sh ]; then
          chmod 755 "$exe"
          chmod 644 "$bundle_dir/Info.plist"
        fi
        tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
          -cf "$publish/payload.tar" -C "$(dirname "$bundle_dir")" "$(basename "$bundle_dir")"
        mv "$publish/payload.tar" "$CASE_EVIDENCE/payload.tar"
      fi;;
    esac
  ' bash "$entry" </dev/null 2>&1 | tee evidence/worker.log || rc=$?
  printf '%s\n' "$rc" > evidence/worker.exit
  # Include status/failure evidence and every retained file, also for failed builds.
  (cd evidence && find . -type f ! -path ./SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS)
  mv evidence "shard-evidence/result-$id-$REPLICA"
  rm -rf "$scratch"
done < <(jq -r '.caseIds[]' <<< "$shard")
# A recorded nonzero case exit is an observation, not a transport failure.
