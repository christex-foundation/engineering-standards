#!/bin/sh
# Prove scripts/semgrep-scan.sh:
#   (a) a push that introduces a new finding fails
#   (b) a push where only old findings exist passes
#   (c) all-zeros github.event.before falls back to merge-base
#   (d) a full scan reports findings but does not fail
set -eu
root="$(CDPATH= cd "$(dirname "$0")/.." && pwd)"
scan="$root/scripts/semgrep-scan.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if ! command -v semgrep >/dev/null 2>&1; then
  echo "semgrep is not installed" >&2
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

git checkout -q -b develop "$same"
git checkout -q main
git clone -q --bare . "$tmp/bare.git"
git remote add origin "$tmp/bare.git"
git fetch -q origin

run_scan() {
  GITHUB_WORKSPACE="$tmp/app" \
  CHRISTEX_RULES="$tmp/app/rule.yml" \
  SEMGREP_PACKS="" \
  SEMGREP_FAIL=true \
  DEFAULT_BRANCH=main \
    sh "$scan"
}

echo "==> (b) push with only old findings passes"
git checkout -q "$same"
if GITHUB_EVENT_NAME=push PUSH_BEFORE="$old" run_scan; then
  echo "(b) ok"
else
  echo "(b) expected pass (old findings only)" >&2
  exit 1
fi

echo "==> (a) push introducing a new finding fails"
git checkout -q "$new"
if GITHUB_EVENT_NAME=push PUSH_BEFORE="$same" run_scan; then
  echo "(a) expected fail (new finding)" >&2
  exit 1
fi
echo "(a) ok"

echo "==> (c) all-zeros before falls back to merge-base"
git checkout -q develop
# develop is at $same; origin/main is at $new after the clone... wait, bare clone
# was taken after $new on main, so origin/main is $new. merge-base(develop, origin/main)
# is $same. Scanning develop vs $same should pass.
if GITHUB_EVENT_NAME=push \
  PUSH_BEFORE=0000000000000000000000000000000000000000 \
  run_scan; then
  echo "(c) ok"
else
  echo "(c) expected merge-base fallback to pass on develop (no new findings vs main ancestor)" >&2
  exit 1
fi

echo "==> (d) full scan reports but does not fail"
git checkout -q "$new"
rm -rf "$tmp/app/.semgrep-out"
if GITHUB_EVENT_NAME=schedule GITHUB_REF=refs/heads/main run_scan; then
  :
else
  echo "(d) full scan must not fail the job" >&2
  exit 1
fi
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

echo "==> invalid baseline_ref is rejected"
git checkout -q "$same"
if GITHUB_EVENT_NAME=push BASELINE_REF='main; rm -rf /' run_scan; then
  echo "expected validation failure" >&2
  exit 1
fi
echo "invalid baseline_ref: ok"

echo "semgrep-scan.sh self-test passed"
