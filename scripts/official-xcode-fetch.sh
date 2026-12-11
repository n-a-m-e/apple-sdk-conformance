#!/usr/bin/env bash
# Original Fetch and verify immutable reference source implementation; environment supplied by caller.
test -f flake.lock
mkdir -p "$BUILD_ROOT/reference" "$BUILD_ROOT/evidence"
if [ "$EXPANDED" = true ]; then
  nix eval --json --file references.nix "$REFERENCE" > "$BUILD_ROOT/evidence/reference.json"
  url=$(jq -er .sourceUrl "$BUILD_ROOT/evidence/reference.json")
  nix flake prefetch --json "$url" > "$BUILD_ROOT/evidence/reference-source.json"
  test -n "$EXPECTED_SOURCE_HASH"
  test "$(jq -er .hash "$BUILD_ROOT/evidence/reference-source.json")" = "$EXPECTED_SOURCE_HASH"
  source=$(jq -er .storePath "$BUILD_ROOT/evidence/reference-source.json")
  { jq -er .source.rev "$BUILD_ROOT/evidence/reference.json"; echo "$EXPECTED_SOURCE_HASH"; } > "$BUILD_ROOT/evidence/source-identity.txt"
  if [ "$PROFILE" != baseline ]; then
    shasum -a 256 references.nix kotlin-references.nix >> "$BUILD_ROOT/evidence/declared-inputs.txt"
  fi
else
  nix flake archive --json --no-update-lock-file > "$BUILD_ROOT/sources.json"
  source=$(jq -er --arg ref "$REFERENCE" '.inputs[$ref].path' "$BUILD_ROOT/sources.json")
  jq -r --arg ref "$REFERENCE" '.nodes[.nodes.root.inputs[$ref]].locked | .rev, .narHash' flake.lock > "$BUILD_ROOT/evidence/source-identity.txt"
fi
cp -R "$source/." "$BUILD_ROOT/reference/"
chmod -R u+w "$BUILD_ROOT/reference"
echo "SOURCE_DIR=$BUILD_ROOT/reference" >> "$GITHUB_ENV"
echo "EVIDENCE=$BUILD_ROOT/evidence" >> "$GITHUB_ENV"
echo "GRADLE_USER_HOME=$BUILD_ROOT/gradle" >> "$GITHUB_ENV"
echo "KONAN_DATA_DIR=$BUILD_ROOT/konan" >> "$GITHUB_ENV"
