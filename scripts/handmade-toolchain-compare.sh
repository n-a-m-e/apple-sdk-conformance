#!/usr/bin/env bash
set -euo pipefail
mkdir -p report
printf 'tool\ttarget\tcompiler-pair\tcompiler-vs-apple\tsdk\tclassification\tvariant\treplicas\tvs-native\tvs-classic\n' > report/results.tsv
echo '[]' > report/winners.json
printf 'target\troute\treplicas\tvs-native-default\tsha256\n' > report/native.tsv
same() { if [ ! -f "$1" ] || [ ! -f "$2" ]; then echo missing; elif cmp -s "$1" "$2"; then echo identical; else echo different; fi; }
while IFS= read -r row; do
  tool=$(jq -er .tool.id <<< "$row"); target=$(jq -er .target <<< "$row")
  a="evidence/sweep-$tool--$target-1"; b="evidence/sweep-$tool--$target-2"
  x="evidence/native-tools-$target-1"; y="evidence/native-tools-$target-2"
  if [ "$tool" = llvm17 ]; then
    for route in default classic modern prime open-ld64; do
      pair=$(same "$x/$route/payload.tar" "$y/$route/payload.tar")
      match=not-comparable; hash=-
      if [ "$pair" = identical ]; then
        for d in "$x" "$y"; do (cd "$d/$route" && sha256sum -c SHA256SUMS); done
        match=$(same "$x/$route/payload.tar" "$x/default/payload.tar")
        hash=$(sha256sum "$x/$route/payload.tar" | cut -d' ' -f1)
      fi
      printf '%s\t%s\t%s\t%s\t%s\n' "$target" "$route" "$pair" "$match" "$hash" >> report/native.tsv
    done
  fi
  if [ ! -f "$a/report.tsv" ] || [ ! -f "$b/report.tsv" ]; then
    printf '%s\t%s\tmissing\tmissing\t-\t-\t-\tmissing\tnot-comparable\tnot-comparable\n' "$tool" "$target" >> report/results.tsv; continue
  fi
  # Verify the native control is independently reproducible, not just one hash.
  native_ok=yes
  for f in profile.json source-hash.txt xcode.txt sdk.txt compiler.txt linker.txt main.o default/payload.tar; do
    if [ "$(same "$x/$f" "$y/$f")" != identical ]; then native_ok=no; fi
  done
  for d in "$x" "$y"; do (cd "$d/default" && sha256sum -c SHA256SUMS); done
  cp=$(same "$a/compiled.o" "$b/compiled.o")
  ca=not-comparable
  if [ "$native_ok" = yes ] && [ "$cp" = identical ]; then ca=$(same "$a/compiled.o" "$x/main.o"); fi
  while IFS=$'\t' read -r sdk class variant object apple classic hash; do
    [ "$sdk" != sdk ] || continue
    p="$a/$sdk/$variant"; q="$b/$sdk/$variant"
    pair=$(same "$p/payload.tar" "$q/payload.tar"); match=not-comparable; cm=not-comparable
    if [ "$pair" = identical ]; then
      for d in "$p" "$q"; do (cd "$d" && sha256sum -c SHA256SUMS); done
      if [ "$(same "$a/$sdk/input.sha256" "$b/$sdk/input.sha256")" != identical ] || [ "$(same "$a/$sdk/main.o" "$b/$sdk/main.o")" != identical ] || [ "$(same "$a/compiler.txt" "$b/compiler.txt")" != identical ] || [ "$(same "$a/linker.txt" "$b/linker.txt")" != identical ] || [ "$(same "$a/profile.json" "$b/profile.json")" != identical ] || [ "$(same "$a/source-hash.txt" "$b/source-hash.txt")" != identical ]; then
        pair=inputs-differ
      elif [ "$native_ok" = yes ]; then
        match=$(same "$p/payload.tar" "$x/default/payload.tar")
        if [ "$(same "$x/classic/payload.tar" "$y/classic/payload.tar")" = identical ]; then cm=$(same "$p/payload.tar" "$x/classic/payload.tar"); fi
      fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$tool" "$target" "$cp" "$ca" "$sdk" "$class" "$variant" "$pair" "$match" "$cm" >> report/results.tsv
    if [ "$match" = identical ] && [ "$class" = candidate-object ] && [ "$variant" != no-uuid-control ]; then
      jq --arg sdk "$sdk" --arg variant "$variant" --argjson row "$row" '.+[$row|{sdk:$sdk,target,variant,tool:.tool.id,version:.tool.version,nixpkgs:.tool.nixpkgs,kind:.tool.kind}]' report/winners.json > report/winners.tmp
      mv report/winners.tmp report/winners.json
    fi
  done < "$a/report.tsv"
done < <(jq -c '.include[]|select(.replica==1)' <<< "$SWEEP_MATRIX")
# The clean source adapters currently support TinyGo and iSim on both hosts.
# Any other native match remains a diagnostic until its clean adapter exists.
jq -c '{include:[.[]|select(.kind=="lld" and (.sdk=="tinygo-macos" or .sdk=="isim"))|. as $w|["ubuntu-24.04","macos-26"][] as $h|[1,2][] as $r|$w+{host:$h,replica:$r}]}' report/winners.json > report/verification.json
echo "verification=$(cat report/verification.json)" >> "$GITHUB_OUTPUT"
echo "has_winner=$(jq -r '.include|length>0' report/verification.json)" >> "$GITHUB_OUTPUT"
{ echo '## Native linker controls'; echo '~~~'; cat report/native.tsv; echo '~~~'; echo '## Alternative toolchains'; echo 'Raw payload comparison; no binary rewriting. Shared-object linker controls are not independently compiling SDKs.'; echo '~~~'; cat report/results.tsv; echo '~~~'; echo 'Native matching candidate/variant combinations:'; cat report/winners.json; } >> "$GITHUB_STEP_SUMMARY"
