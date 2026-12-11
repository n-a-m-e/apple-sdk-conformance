#!/usr/bin/env bash
# Use the archived plan's declarative environment. Clear inherited controls.
while IFS= read -r name; do unset "$name"; done < <(compgen -e | grep '^CG_' || true)
while IFS= read -r kv; do export "$kv"; done < <(jq -r '.runtime | to_entries[] | "\(.key)=\(.value)"' <<< "$CASE_JSON")
jq -S '.runtime' <<< "$CASE_JSON" > evidence/switches.json
