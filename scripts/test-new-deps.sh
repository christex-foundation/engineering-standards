#!/usr/bin/env bash
# Prove scripts/check-new-deps.py against a throwaway git repo.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b main
git config user.email "ci@example.com"
git config user.name "CI"
echo '{"name":"x","dependencies":{"left-pad":"1.0.0"}}' > package.json
git add package.json
git commit -q -m base
base="$(git rev-parse HEAD)"

echo '{"name":"x","dependencies":{"left-pad":"1.0.1"}}' > package.json
git add package.json
git commit -q -m bump
head_bump="$(git rev-parse HEAD)"
GITHUB_EVENT_NAME=pull_request BASE_SHA="$base" HEAD_SHA="$head_bump" \
  REQUIRE_LABEL=deps-approved PR_LABELS='[]' \
  python3 "$root/scripts/check-new-deps.py"
echo "version bump of an existing name: ok"

git checkout -q -b adddep "$base"
echo '{"name":"x","dependencies":{"left-pad":"1.0.0","lodash":"4.17.21"}}' > package.json
git add package.json
git commit -q -m add
head_add="$(git rev-parse HEAD)"
if GITHUB_EVENT_NAME=pull_request BASE_SHA="$base" HEAD_SHA="$head_add" \
  REQUIRE_LABEL=deps-approved PR_LABELS='[]' \
  python3 "$root/scripts/check-new-deps.py"; then
  echo "expected failure without label" >&2
  exit 1
fi
echo "new dep without label: failed as required"

GITHUB_EVENT_NAME=pull_request BASE_SHA="$base" HEAD_SHA="$head_add" \
  REQUIRE_LABEL=deps-approved PR_LABELS='["deps-approved"]' \
  python3 "$root/scripts/check-new-deps.py"
echo "new dep with label: ok"

GITHUB_EVENT_NAME=push BASE_SHA="$base" HEAD_SHA="$head_add" \
  python3 "$root/scripts/check-new-deps.py"
echo "push event: skipped"

diff -q "$root/scripts/check-new-deps.py" \
  "$root/.github/actions/new-deps/check-new-deps.py"
diff -q "$root/scripts/check-definer-search-path.sh" \
  "$root/.github/actions/definer-catalog/check-definer-search-path.sh"
echo "composite-action copies match scripts/"

echo '{"dependencies":[]}' | python3 "$root/scripts/pip-audit-fail-high.py"
if echo '{"dependencies":[{"name":"x","version":"1","vulns":[{"id":"V","severity":"high"}]}]}' \
  | python3 "$root/scripts/pip-audit-fail-high.py"; then
  echo "expected pip-audit high to fail" >&2
  exit 1
fi
echo '{"dependencies":[{"name":"x","version":"1","vulns":[{"id":"V","severity":"medium"}]}]}' \
  | python3 "$root/scripts/pip-audit-fail-high.py"
echo "pip-audit-fail-high.py: ok"

MIGRATIONS_PATH= MIGRATE_COMMAND= bash "$root/scripts/check-definer-search-path.sh"
MIGRATIONS_PATH=/tmp/does-not-exist-christex-migrations \
  bash "$root/scripts/check-definer-search-path.sh"
echo "check-definer-search-path.sh skip: ok"

echo "check-new-deps.py self-test passed"
