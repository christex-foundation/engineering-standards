#!/bin/sh
# Prove scripts/semgrep-scan.sh:
#   (a) a push that introduces a new finding fails
#   (b) a push where only old findings exist passes
#   (c) all-zeros github.event.before falls back to merge-base
#       (unique finding on the new branch fails; unique clean commit passes)
#   (d) a full scan reports findings but does not fail
#   no resolvable base fails closed
#   baseline == HEAD fails closed
#   newline / control characters in baseline_ref are rejected
set -eu
root="$(CDPATH= cd "$(dirname "$0")/.." && pwd)"
scan="$root/scripts/semgrep-scan.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if ! command -v semgrep >/dev/null 2>&1; then
  echo "semgrep is not installed" >&2
  exit 1
fi

# upload-artifact v4.6.2 uses ACTIONS_RUNTIME_TOKEN; callers with only
# contents: read must keep working. Flag a YAML grant, not the docs that
# tell callers not to add one.
if grep -R -n --include='*.yml' --include='*.yaml' 'actions:[[:space:]]*write' \
  "$root/.github" "$root/examples"
then
  echo "do not grant actions: write; upload-artifact v4.6.2 uses ACTIONS_RUNTIME_TOKEN and a nested job that asks for more than the caller grants fails at startup" >&2
  exit 1
fi

mkdir -p "$tmp/app" "$tmp/bare.git"
cat > "$tmp/app/rule.yml" <<'EOF'
rules:
  - id: test.baseline.sink
    message: test sink
    languages: [python]
    severity: ERROR
    pattern: bad_sink(...)
EOF

cd "$tmp/app"
git init -q
git checkout -q -b main
git config user.email "ci@example.com"
git config user.name "CI"
git config advice.detachedHead false

echo "ok = 1" > app.py
git add rule.yml app.py
git commit -q -m clean
clean=$(git rev-parse HEAD)

printf 'ok = 1\nbad_sink(1)\n' > app.py
git add app.py
git commit -q -m old-finding
old=$(git rev-parse HEAD)

echo "# comment only" >> app.py
git add app.py
git commit -q -m no-new-finding
same=$(git rev-parse HEAD)

printf 'ok = 1\nbad_sink(1)\n# comment only\nbad_sink(2)\n' > app.py
git add app.py
git commit -q -m new-finding
new=$(git rev-parse HEAD)

git checkout -q -b topic-clean "$same"
echo "# topic comment" >> app.py
git add app.py
git commit -q -m topic-clean
topic_clean=$(git rev-parse HEAD)

git checkout -q -b topic-finding "$same"
printf 'ok = 1\nbad_sink(1)\n# comment only\nbad_sink(9)\n' > app.py
git add app.py
git commit -q -m topic-finding
topic_finding=$(git rev-parse HEAD)

git checkout -q main
git clone -q --bare . "$tmp/bare.git"
git remote add origin "$tmp/bare.git"
git fetch -q origin

last_out=""
scan_status=0

run_scan_in() {
  ws=$1
  rules=$2
  scan_status=0
  last_out=$(
    cd "$ws" || exit 1
    GITHUB_WORKSPACE="$ws" \
    CHRISTEX_RULES="$rules" \
    SEMGREP_PACKS="" \
    SEMGREP_FAIL=true \
    DEFAULT_BRANCH="${DEFAULT_BRANCH:-main}" \
    sh "$scan" 2>&1
  ) || scan_status=$?
  printf '%s\n' "$last_out"
}

run_scan() {
  run_scan_in "$tmp/app" "$tmp/app/rule.yml"
}

assert_nonzero_scan() {
  printf '%s\n' "$last_out" | grep -Eq 'Scanning [1-9][0-9]* file' || {
    echo "expected Semgrep to scan a non-zero number of files" >&2
    printf '%s\n' "$last_out" >&2
    exit 1
  }
}

assert_fail_closed() {
  needle=$1
  if [ "$scan_status" -eq 0 ]; then
    echo "expected fail closed, got success" >&2
    printf '%s\n' "$last_out" >&2
    exit 1
  fi
  printf '%s\n' "$last_out" | grep -q 'Fail closed' || {
    echo "expected 'Fail closed' in output" >&2
    printf '%s\n' "$last_out" >&2
    exit 1
  }
  printf '%s\n' "$last_out" | grep -q "$needle" || {
    echo "expected fail-closed reason to match: $needle" >&2
    printf '%s\n' "$last_out" >&2
    exit 1
  }
}

echo "==> (b) push with only old findings passes"
git checkout -q "$same"
GITHUB_EVENT_NAME=push PUSH_BEFORE="$old" run_scan
if [ "$scan_status" -ne 0 ]; then
  echo "(b) expected pass (old findings only)" >&2
  exit 1
fi
assert_nonzero_scan
echo "(b) ok"

echo "==> (a) push introducing a new finding fails"
git checkout -q "$new"
GITHUB_EVENT_NAME=push PUSH_BEFORE="$same" run_scan
if [ "$scan_status" -eq 0 ]; then
  echo "(a) expected fail (new finding)" >&2
  exit 1
fi
assert_nonzero_scan
echo "(a) ok"

echo "==> (c) all-zeros before falls back to merge-base (unique clean commit passes)"
git checkout -q "$topic_clean"
GITHUB_EVENT_NAME=push \
  PUSH_BEFORE=0000000000000000000000000000000000000000 \
  run_scan
if [ "$scan_status" -ne 0 ]; then
  echo "(c) expected merge-base fallback to pass on a unique clean commit" >&2
  exit 1
fi
printf '%s\n' "$last_out" | grep -q 'source=merge-base' || {
  echo "(c) expected source=merge-base" >&2
  printf '%s\n' "$last_out" >&2
  exit 1
}
assert_nonzero_scan
echo "(c) ok"

echo "==> (c2) all-zeros before + unique finding on the new branch fails"
git checkout -q "$topic_finding"
GITHUB_EVENT_NAME=push \
  PUSH_BEFORE=0000000000000000000000000000000000000000 \
  run_scan
if [ "$scan_status" -eq 0 ]; then
  echo "(c2) expected fail (new finding vs merge-base)" >&2
  exit 1
fi
printf '%s\n' "$last_out" | grep -q 'source=merge-base' || {
  echo "(c2) expected source=merge-base" >&2
  printf '%s\n' "$last_out" >&2
  exit 1
}
assert_nonzero_scan
echo "(c2) ok"

echo "==> (d) full scan reports but does not fail"
git checkout -q "$new"
rm -rf "$tmp/app/.semgrep-out"
GITHUB_EVENT_NAME=schedule GITHUB_REF=refs/heads/main run_scan
if [ "$scan_status" -ne 0 ]; then
  echo "(d) full scan must not fail the job" >&2
  exit 1
fi
assert_nonzero_scan
if [ ! -f "$tmp/app/.semgrep-out/semgrep.json" ] || [ ! -f "$tmp/app/.semgrep-out/semgrep.sarif" ]; then
  echo "(d) expected JSON and SARIF artifacts" >&2
  exit 1
fi
python3 - "$tmp/app/.semgrep-out/semgrep.json" <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path(sys.argv[1]).read_text())
n = len(data.get("results") or [])
if n < 1:
    raise SystemExit("(d) expected at least one finding in the full scan JSON")
print("(d) ok (%d findings, report-only)" % n)
PY

echo "==> no resolvable base fails closed"
mkdir -p "$tmp/orphan"
cp "$tmp/app/rule.yml" "$tmp/orphan/rule.yml"
cd "$tmp/orphan"
git init -q
git checkout -q -b feature
git config user.email "ci@example.com"
git config user.name "CI"
echo "ok = 1" > app.py
git add rule.yml app.py
git commit -q -m only
cd "$tmp/app"
GITHUB_EVENT_NAME=push \
  PUSH_BEFORE=0000000000000000000000000000000000000000 \
  DEFAULT_BRANCH=main \
  run_scan_in "$tmp/orphan" "$tmp/orphan/rule.yml"
assert_fail_closed "merge-base"
echo "no resolvable base: ok"

echo "==> baseline == HEAD fails closed (unreachable before on default branch)"
git checkout -q main
GITHUB_EVENT_NAME=push \
  PUSH_BEFORE=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa \
  run_scan
assert_fail_closed "equals HEAD"
echo "baseline == HEAD: ok"

echo "==> invalid baseline_ref is rejected"
git checkout -q "$same"
GITHUB_EVENT_NAME=push BASELINE_REF='main; rm -rf /' run_scan
assert_fail_closed "failed validation"
echo "invalid baseline_ref: ok"

echo "==> newline in baseline_ref is rejected"
nl_ref=$(printf 'main\n; touch x')
GITHUB_EVENT_NAME=push BASELINE_REF="$nl_ref" run_scan
assert_fail_closed "failed validation"
echo "newline baseline_ref: ok"

echo "semgrep-scan.sh self-test passed"
