#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/evidence-common.sh"
mkdir report
cp runs.txt report/source-runs.txt
printf 'app\ttarget\tsdk\treplica\tstatus\tpayload-sha256\texecutable-sha256\trun\tsource-hash\n' > report/builds.tsv
while read -r run; do
plan="evidence/$run/minimal-linux-plan/plan.json"
if [ ! -s "$plan" ]; then continue; fi
while IFS=$'\t' read -r sdk target id scope; do
  for replica in 1 2; do
    while IFS= read -r app; do
      p="evidence/$run/linux-minimal-$id-$replica/$app"
      state=missing-or-failed; payload=-; executable=-; source=-
      if verified_build "$p"; then
        state=complete-bundle
        payload=$(sha256sum "$p/payload.tar" | cut -d' ' -f1)
        executable=$(head -n 1 "$p/files.sha256" | cut -d' ' -f1)
        source=$(cat "$p/source-hash.txt")
      elif [ -s "$p/object.sha256" ]; then
        state=object-only
      fi
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$app" "$target" "$sdk" "$replica" "$state" "$payload" "$executable" "$run" "$source" >> report/builds.tsv
    done < <(jq -r '.order[]' "$plan")
  done
done < <(jq -r '.lanes[] | [.sdk,.target,.id,.scope] | @tsv' "$plan")
done < runs.txt
printf 'app\ttarget1\tsdk1\treplica1\ttarget2\tsdk2\treplica2\tcomparison-scope\tpayload\texecutable\trun1\trun2\n' > report/all-pairs.tsv
# Hash equality is descriptive; only the main matrix may qualify
# reproducibility after checking both replicas and provenance.
awk -F '\t' 'BEGIN {OFS="\t"} NR>1 && $5=="complete-bundle" {rows[++n]=$0} END {
  for(i=1;i<=n;i++) for(j=i+1;j<=n;j++){
    split(rows[i],a,"\t"); split(rows[j],b,"\t");
    if(a[1]!=b[1] || a[9]!=b[9]) continue;
    print a[1],a[2],a[3],a[4],b[2],b[3],b[4],
      (a[2]==b[2]?"same-target":"different-target-not-equivalent"),
      (a[6]==b[6]?"identical":"different"),
      (a[7]==b[7]?"identical":"different"),a[8],b[8]
  }
}' report/builds.tsv >> report/all-pairs.tsv
{
  echo "Triggering run: $SOURCE_RUN; compared available evidence from $(wc -l < runs.txt) runs"
  echo
  echo "Complete application builds: $(awk -F '\t' '$5=="complete-bundle"{n++} END {print n+0}' report/builds.tsv)"
  echo "All original same-app pair comparisons: $(($(wc -l < report/all-pairs.tsv)-1))"
  echo
  echo '### Matching bundles across different SDKs on the same target'
  echo '~~~'
  awk -F '\t' 'NR==1 || ($3!=$6 && $8=="same-target" && $9=="identical")' report/all-pairs.tsv
  echo '~~~'
} | tee -a "$GITHUB_STEP_SUMMARY"
