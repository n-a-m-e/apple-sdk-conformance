# Source-level qualification before spending CI time rebuilding LLVM.
let
  pkgs = (builtins.getFlake (import ./sdks.nix).nixpkgs).legacyPackages.x86_64-linux;
  llvm = pkgs.llvmPackages_23.llvm;
in pkgs.runCommand "llvm23-aarch64-o0-branch-rule-source" {
  nativeBuildInputs = [ llvm llvm.dev pkgs.python3 pkgs.diffutils ];
} ''
  set -euo pipefail
  src=${llvm.src}/llvm
  if [ ! -f "$src/lib/Target/AArch64/AArch64.td" ]; then src=${llvm.src}; fi
  test -f "$src/lib/Target/AArch64/AArch64.td"
  mkdir -p "$out" work
  cp -R "$src/lib/Target/AArch64" work/
  chmod u+w work/AArch64/AArch64Combine.td
  tblgen=$(command -v llvm-tblgen)
  "$tblgen" --version > "$out/tablegen-version.txt"
  generate() {
    "$tblgen" -I "$src/include" -I "$1" -gen-global-isel-combiner -combiners=AArch64O0PreLegalizerCombiner "$1/AArch64.td" -o "$2"
  }
  generate "$src/lib/Target/AArch64" "$out/original.inc"
  python3 ${./scripts/restore-llvm23-o0-branch-rule.py} work/AArch64/AArch64Combine.td
  generate "$PWD/work/AArch64" "$out/restored.inc"
  diff -u "$src/lib/Target/AArch64/AArch64Combine.td" work/AArch64/AArch64Combine.td > "$out/source.diff" || test "$?" = 1
  python3 - "$out" <<'PY'
  import re,sys,json
  from pathlib import Path
  d=Path(sys.argv[1])
  def rules(p):
      return {name:int(i) for i,name in re.findall(r"Combiner Rule #(\d+): ([A-Za-z0-9_]+)",p.read_text())}
  a,b=rules(d/"original.inc"),rules(d/"restored.inc")
  name="opt_brcond_by_inverting_cond"
  assert a and b and name not in a and name in b,(a,b)
  assert set(b)-set(a)=={name},set(b)-set(a)
  assert set(a)<=set(b)
  result=dict(originalRules=len(a),restoredRules=len(b),restoredRuleId=b[name],addedRules=sorted(set(b)-set(a)))
  (d/"result.json").write_text(json.dumps(result,indent=2)+"\n")
  print(json.dumps(result))
  PY
''
