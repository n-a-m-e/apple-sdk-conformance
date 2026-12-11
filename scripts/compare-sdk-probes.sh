#!/usr/bin/env bash
# Keep original family-specific failure behavior and exact byte comparisons.
set -e
case "$FAMILY" in
  sdk)
    status=0
    for sdk in $(jq -r '.include[].sdk' <<< "$MATRIX" | sort -u); do
      a="evidence/sdk-probe-$sdk-1"
      b="evidence/sdk-probe-$sdk-2"
      if [ -s "$a/result.sha256" ] && [ -s "$b/result.sha256" ] && cmp -s "$a/result.sha256" "$b/result.sha256" && cmp -s "$a/source.json" "$b/source.json" && { [ "$sdk" != touchhle ] || { cmp -s "$a/sdk-release.txt" "$b/sdk-release.txt" && cmp -s "$a/fixture.json" "$b/fixture.json" && cmp -s "$a/fixture-dependency.json" "$b/fixture-dependency.json"; }; }; then
        echo "$sdk: identical recorded probe result; not full application qualification" | tee -a "$GITHUB_STEP_SUMMARY"
      else
        echo "$sdk: missing or differing probe evidence" | tee -a "$GITHUB_STEP_SUMMARY"
        status=1
      fi
    done
    test "$status" = 0
    ;;
  additional)
    status=0
    for sdk in $(jq -r '.include[].sdk' <<< "$MATRIX" | sort -u); do
      a="evidence/additional-$sdk-1"
      b="evidence/additional-$sdk-2"
      scope=$(jq -r --arg sdk "$sdk" '.include[] | select(.sdk == $sdk) | .scope' <<< "$MATRIX" | sort -u)
      if (cd "$a" && sha256sum -c SHA256SUMS) && (cd "$b" && sha256sum -c SHA256SUMS) && cmp -s "$a/fixture.json" "$b/fixture.json" && cmp -s "$a/candidate.json" "$b/candidate.json" && cmp -s "$a/compiler.txt" "$b/compiler.txt" && cmp -s "$a/outputs.tar" "$b/outputs.tar"; then
        if [ "$sdk" = zig-darwin ]; then cmp -s "$a/package.txt" "$b/package.txt" || { status=1; continue; }; else cmp -s "$a/source.json" "$b/source.json" || { status=1; continue; }; fi
        echo "$sdk ($scope): original probe outputs match" | tee -a "$GITHUB_STEP_SUMMARY"
      else
        echo "$sdk ($scope): missing or differing outputs" | tee -a "$GITHUB_STEP_SUMMARY"
        status=1
      fi
      for file in sysroot.narHash headers.narHash objc4-source.json objects.sha256 object-mtimes.txt host-clang-package.txt; do
        if [ -e "$a/$file" ] || [ -e "$b/$file" ]; then
          if ! cmp -s "$a/$file" "$b/$file"; then
            echo "$sdk: $file differs or is missing" | tee -a "$GITHUB_STEP_SUMMARY"
            status=1
          fi
        fi
      done
    done
    test "$status" = 0
    ;;
  *) exit 2;;
esac
