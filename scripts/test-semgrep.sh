#!/usr/bin/env bash
# Prove the Christex Semgrep rules. SQL fixtures live in tests/sql/ because
# `semgrep --test` applies every rule in a config to every sibling test file,
# and the JS parser errors on .sql.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
export PATH="${HOME}/.local/bin:${PATH}"

if ! command -v semgrep >/dev/null 2>&1; then
  echo "semgrep is not installed. pip install 'semgrep==1.188.0'" >&2
  exit 1
fi

python3 - <<'PY'
from pathlib import Path
root = Path(".")
root_yml = (root / "semgrep.yml").read_text()
sql_yml = (root / "tests/sql/semgrep.yml").read_text()
needle = "SECURITY[ \\t]+DEFINER(?![^;]{0,300}SET"
if needle not in root_yml or needle not in sql_yml:
    raise SystemExit("tests/sql/semgrep.yml is out of sync with semgrep.yml Rule 7")
print("Rule 7 regex in tests/sql/semgrep.yml matches semgrep.yml")
PY

echo "==> semgrep --test (JS/TS/Python rules)"
semgrep --test .
echo "==> semgrep --test tests/sql (Rule 7 SECURITY DEFINER)"
semgrep --test tests/sql
echo "semgrep --test: all fixtures passed"
