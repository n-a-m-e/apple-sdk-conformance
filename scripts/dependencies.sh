#!/usr/bin/env bash
# Keep only dependency derivations rooted during Linux cache GC. No app products.
dependency_build() {
  local name="$1"
  shift
  if [ "$(uname -s)" = Linux ]; then
    mkdir -p "$RUNNER_TEMP/nix-dependency-roots"
    nix build --out-link "$RUNNER_TEMP/nix-dependency-roots/$name" --print-out-paths "$@"
  else
    nix build --no-link --print-out-paths "$@"
  fi
}

# Use exactly the locked flake packages prepared by Hestia.
dependency_package() {
  # Workers consume one explicit native Nix output, not a default
  # installation set (which may contain several paths).
  local name="$1" package="$2" output="${3:-out}"
  [[ "$package" =~ ^[a-z0-9][a-z0-9-]*$ && "$output" =~ ^[A-Za-z0-9_+-]+$ ]] || return 2
  local records="$RUNNER_TEMP/dependency-evaluation/jobs.jsonl" row drv expected actual
  if [ "$(uname -s)" = Linux ] && [ -f "$records" ]; then
    row=$(jq -ces --arg package "$package" '
      map(select(.attrPath == ["x86_64-linux", $package])) |
      if length == 1 then .[0] else error("missing or duplicate evaluated dependency") end
    ' "$records") || return
    drv=$(jq -er .drvPath <<< "$row") || return
    expected=$(jq -er --arg output "$output" '.outputs[$output] | strings' <<< "$row") || return
    [[ "$drv" =~ ^/nix/store/[a-z0-9]{32}-[^[:space:]]+\.drv$ && "$expected" =~ ^/nix/store/[a-z0-9]{32}-[^[:space:]]+$ ]] || return 2
    # Hestia 3.1.0 accepts a bare store path or ^*, not ^out/^dev.
    if ! nix-store --check-validity "$drv" >/dev/null 2>&1; then
      "$HESTIA_BIN" prefetch "$drv" >&2 || return
    fi
    actual=$(dependency_build "$name" "$drv^$output") || return
    test "$actual" = "$expected" || return
    printf '%s\n' "$actual"
    return
  fi
  dependency_build "$name" --no-update-lock-file "path:$PWD#$package^$output"
}

# Source closure is a native Nix dependency. Retain the actual source NAR hash,
# not the linkFarm wrapper hash, and never copy the source into evidence.
dependency_source() {
  local key="$1" uri="$2" record="$3" root hash
  root=$(dependency_package "source-$key" "source-$key") || return
  root=$(realpath "$root/source") || return
  test -d "$root" || return
  hash=$(nix hash path "$root") || return
  jq -n --arg storePath "$root" --arg hash "$hash" --arg uri "$uri" \
    '{storePath:$storePath,hash:$hash,uri:$uri}' > "$record" || return
  printf '%s\n' "$root"
}
