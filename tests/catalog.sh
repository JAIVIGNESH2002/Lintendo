#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
catalog="$(./lintendo list)"
count=0
for manifest in scenarios/*/*/quest.yaml; do
  scenario="${manifest#scenarios/}"
  scenario="${scenario%/quest.yaml}"
  grep -Fq "$scenario" <<< "$catalog"
  description="$(./lintendo describe "$scenario")"
  grep -Fq MISSION <<< "$description"
  for script in "${manifest%/*}"/{guest,host}/*.sh; do
    bash -n "$script"
  done
  for script in "${manifest%/*}"/assets/*.sh; do
    [ -f "$script" ] || continue
    bash -n "$script"
  done
  ((count+=1))
done
[ "$count" -ge 8 ]
grep -Fq 'The Unreachable Database [needs-incus-test]' <<< "$catalog"
grep -Fq 'The Stalled Timer [needs-incus-test]' <<< "$catalog"
grep -Fq 'The Misdirected Proxy [needs-incus-test]' <<< "$catalog"
grep -Fq 'The Read-Only Reports [needs-incus-test]' <<< "$catalog"
grep -Fq 'The Unresolved Service [needs-incus-test]' <<< "$catalog"
python3 - <<'PY'
from pathlib import Path
for path in Path("scenarios").glob("*/*/assets/*.py"):
    compile(path.read_text(), str(path), "exec")
PY
echo "Catalogue tests passed ($count scenarios)."
