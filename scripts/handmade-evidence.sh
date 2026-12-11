#!/usr/bin/env bash
# Shared pinned reference retrieval and public stub version-alignment adapter.
source scripts/evidence-common.sh
handmade_native() {
  local lane=$1 replica=$2 dest=$3 run commit
  case "$lane" in device|simulator) ;; *) return 2;; esac
  run=$(jq -er --arg lane "$lane" '.reference[$lane].run' ci/apple-metadata-compatibility.json)
  commit=$(jq -er --arg lane "$lane" '.reference[$lane].commit' ci/apple-metadata-compatibility.json)
  download_pinned_artifact "$run" "$commit" name "modern-native-$replica" "$dest"
}
handmade_prepared() {
  local target=$1 replica=$2 dest=$3 run commit prefix
  run=$(jq -er .prepared.run ci/handmade-evidence.json)
  commit=$(jq -er .prepared.commit ci/handmade-evidence.json)
  prefix=$(jq -er .prepared.artifactPrefix ci/handmade-evidence.json)
  download_pinned_artifact "$run" "$commit" name "$prefix-$target-$replica" "$dest"
}
handmade_align_stub() {
  local macho=$1 input=$2 output=$3 current compat
  current=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /current version/{print $NF;exit}' "$macho")
  compat=$(awk '/name \/usr\/lib\/libSystem.B.dylib /{found=1;next} found && /compatibility version/{print $NF;exit}' "$macho")
  test -n "$current" && test -n "$compat" || return 1
  python3 scripts/align-libsystem-version.py "$input" "$output" "$current" "$compat"
}
