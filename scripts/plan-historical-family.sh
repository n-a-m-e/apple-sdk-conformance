#!/usr/bin/env bash
# Sourced by the family planner and central coordinator. Preserve existing
# family matrices and source request contracts; no API calls in this file.
case "$1" in
  relink)
    nix eval --impure --json --expr 'import ./ci/relink-routes.nix { scope = builtins.getEnv "SCOPE"; }' > plan.json
    jq '[.matrix.include[].inputs[]|{run,commit,mode:"name",selector:.name}] + [.compare.include[]|select(.baseline!="")|{run:.baseline,commit:.baselineCommit,mode:"name",selector:.artifact}] + [.compare.include[]|.artifact as $artifact|(.baselines // [])[]|{run,commit,mode:"name",selector:$artifact}]' plan.json > source-requests.json
    ;;
  byte)
    jq -ce --arg scope "$SCOPE" '{include:[.[]|select($scope=="all" or .id==$scope)]}|select(.include|length>0)' ci/historical-byte-diagnostics.json > matrix.json
    jq '[.include[].inputs[]|{run,commit,mode:"pattern",selector:.pattern}] + [.include[]|{run:.baseline,commit:.baselineCommit,mode:"name",selector:.artifact}]' matrix.json > source-requests.json
    ;;
  payload)
    jq '[.[].inputs[]|{run,commit,mode:"pattern",selector:.pattern}] + [.[]|select(.artifact!=null)|{run,commit,mode:"name",selector:.artifact}] + (["arm64-apple-ios17.0","x86_64-apple-ios17.0-simulator"]|map(. as $target | [{mode:"pattern",selector:("classic-all-"+$target+"-*")},{mode:"name",selector:("classic-all-comparison-"+$target)}][])|map(.+{run:"48649629603",commit:"9cff58f43b66d5f39fbd0c7ebfcb48619c0850fe"}))' ci/comparator-replays.json > source-requests.json
    ;;
  modern)
    matrix=$(nix eval --impure --json --expr '(import ./ci/historical-linker-replays.nix { scope = builtins.getEnv "SCOPE"; }).matrix')
    if [ -n "$SNAPSHOT_RUN" ]; then
      test "$SCOPE" = snapshot
      [[ "$SNAPSHOT_RUN" =~ ^[0-9]+$ ]]
      matrix=$(jq --arg run "$SNAPSHOT_RUN" '.include[0] |= (.run=$run | .commit="" | .parity=false)' <<< "$matrix")
    fi
    jq '[.include[]|{run,commit,mode:"pattern",selector:.pattern,allowInProgress:(.parity|not)} + (if .parity then {} else {workflowPath:".github/workflows/handmade-c-alternative-linkers.yml"} end)] + [.include[]|select(.parity)|{run:.baseline,commit:.baselineCommit,mode:"name",selector:(if .cohort=="snapshot" then "recovered-modern-versions" else .artifact end)}] + [.include[]|{run:"48550211021",commit:"f88000286d5e81fb15c8dac8ee1765d3c2fec4c5",mode:"pattern",selector:"native-tools-*"}]' <<< "$matrix" > source-requests.json
    ;;
  *) echo "Unknown historical family" >&2; exit 2;;
esac
