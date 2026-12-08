#!/bin/sh
# Semgrep CI entrypoint (POSIX sh: the Semgrep image is Alpine).
# Gate: PR uses the PR base SHA; push uses github.event.before, then
# merge-base with origin/<default branch>. Full tree (report-only) on
# schedule and release/* refs. Fail closed if a gate has no baseline,
# or if the resolved baseline equals HEAD (empty self-comparison).
#
# Inputs via env only (never interpolate workflow expressions into run:):
#   GITHUB_EVENT_NAME GITHUB_REF PUSH_BEFORE PR_BASE_SHA DEFAULT_BRANCH
#   BASELINE_REF SEMGREP_FAIL SEMGREP_PACKS SEMGREP_EXTRA_CONFIG CHRISTEX_RULES
set -eu

zeros="0000000000000000000000000000000000000000"
workspace="${GITHUB_WORKSPACE:-$(pwd)}"
artifact_dir="${workspace}/.semgrep-out"
event_name="${GITHUB_EVENT_NAME:-}"
git_ref="${GITHUB_REF:-}"
push_before="${PUSH_BEFORE:-}"
pr_base="${PR_BASE_SHA:-}"
default_branch="${DEFAULT_BRANCH:-main}"
baseline_ref="${BASELINE_REF:-}"
fail_on="${SEMGREP_FAIL:-true}"
christex_rules="${CHRISTEX_RULES:-}"
extra_config="${SEMGREP_EXTRA_CONFIG:-}"
packs="${SEMGREP_PACKS:-}"
output_file="${GITHUB_OUTPUT:-/dev/null}"
baseline=""
baseline_source=""

# Exact checkout paths only. Git matches the full path, not a prefix, so
# do not use '*'. Semgrep --baseline-commit worktrees are created by this
# process and inherit its owner, so they do not need a catch-all.
git config --global --add safe.directory "$workspace" 2>/dev/null || true
git config --global --add safe.directory "$(pwd)" 2>/dev/null || true

is_full_scan() {
  if [ "$event_name" = "schedule" ]; then
    return 0
  fi
  case "$git_ref" in
    refs/heads/release/*|refs/tags/release/*) return 0 ;;
  esac
  return 1
}

# 40-hex SHA, or a git ref name with no metacharacters / path tricks.
# Whole-string `case` (not line-by-line grep): a value with an embedded
# newline, CR, or any other control character is rejected.
is_safe_ref() {
  val=$1
  [ -n "$val" ] || return 1
  case "$val" in
    *[!A-Za-z0-9._/-]*) return 1 ;;
    -*|*/|*..*|*//*|*.lock|*@{*) return 1 ;;
  esac
  case "$val" in
    [A-Za-z0-9]*) return 0 ;;
  esac
  return 1
}

commit_exists() {
  git cat-file -e "${1}^{commit}" 2>/dev/null
}

fail_closed() {
  echo "Semgrep: no usable baseline ($1). Fail closed — not scanning, not suppressing." >&2
  echo "mode=gate" >> "$output_file"
  exit 1
}

resolve_push_baseline() {
  if [ -n "$baseline_ref" ]; then
    if ! is_safe_ref "$baseline_ref"; then
      fail_closed "baseline_ref failed validation (need 40-hex SHA or a safe ref name)"
    fi
    if commit_exists "$baseline_ref"; then
      baseline=$baseline_ref
      baseline_source="push-baseline_ref"
      return
    fi
    resolved=$(git rev-parse --verify "${baseline_ref}^{commit}" 2>/dev/null || true)
    if [ -n "$resolved" ] && commit_exists "$resolved"; then
      baseline=$resolved
      baseline_source="push-baseline_ref"
      return
    fi
    fail_closed "baseline_ref is not a reachable commit"
  fi

  if [ -n "$push_before" ] && [ "$push_before" != "$zeros" ]; then
    if commit_exists "$push_before"; then
      baseline=$push_before
      baseline_source="push-before"
      return
    fi
    echo "Push before SHA ${push_before} is unreachable (force-push or shallow history)."
  elif [ "$push_before" = "$zeros" ]; then
    echo "Push before SHA is all zeros (new branch)."
  else
    echo "Push before SHA is empty."
  fi

  if ! is_safe_ref "$default_branch"; then
    fail_closed "DEFAULT_BRANCH failed validation"
  fi
  git fetch --no-tags origin "$default_branch" 2>/dev/null || true
  mb=$(git merge-base HEAD "origin/${default_branch}" 2>/dev/null || true)
  if [ -z "$mb" ]; then
    mb=$(git merge-base HEAD "$default_branch" 2>/dev/null || true)
  fi
  if [ -n "$mb" ] && commit_exists "$mb"; then
    baseline=$mb
    baseline_source="merge-base"
    return
  fi
  fail_closed "push before unreachable and merge-base with origin/${default_branch} failed"
}

set --
for pack in $packs; do
  set -- "$@" --config "$pack"
done
if [ -n "$christex_rules" ]; then
  if [ ! -f "$christex_rules" ]; then
    echo "Christex semgrep.yml missing at $christex_rules" >&2
    exit 1
  fi
  set -- "$@" --config "$christex_rules"
fi
if [ -n "$extra_config" ] && [ -f "$extra_config" ]; then
  set -- "$@" --config "$extra_config"
fi

if is_full_scan; then
  echo "Semgrep mode: full-scan (report-only). Event=${event_name} ref=${git_ref}"
  echo "mode=full" >> "$output_file"
  mkdir -p "$artifact_dir"
  # No --error: findings are reported, they do not fail the job.
  semgrep scan --metrics=off --severity ERROR --severity WARNING \
    --exclude .christex-standards \
    --json-output "$artifact_dir/semgrep.json" \
    --sarif-output "$artifact_dir/semgrep.sarif" \
    "$@" .
  status=$?
  if [ "$status" -ne 0 ]; then
    echo "Semgrep full scan failed with status ${status}" >&2
    exit "$status"
  fi
  python3 - "$artifact_dir/semgrep.json" <<'PY'
import collections
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text())
results = data.get("results") or []
counts = collections.Counter(r.get("check_id") or "?" for r in results)
print("Full scan (report-only): %d findings" % len(results))
for rule, n in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0])):
    print("  %s: %d" % (rule, n))
print("Compare this list to the project's findings register.")
PY
  exit 0
fi

# Gate: PR keeps diff-aware vs the PR base. Push uses before / merge-base.
if [ "$event_name" = "pull_request_target" ]; then
  echo "pull_request_target is not used by this ruleset." >&2
  exit 1
fi

if [ "$event_name" = "pull_request" ]; then
  if [ -n "$pr_base" ]; then
    if ! commit_exists "$pr_base"; then
      fail_closed "PR base SHA is not a reachable commit"
    fi
    baseline=$pr_base
    baseline_source="pr-base"
  else
    # Same as the previous workflow: no --baseline-commit when PR base is empty.
    baseline=""
    baseline_source="pr-none"
  fi
else
  resolve_push_baseline
fi

head_sha=$(git rev-parse HEAD)

if [ -n "$baseline" ]; then
  baseline_sha=$(git rev-parse --verify "${baseline}^{commit}" 2>/dev/null || true)
  if [ -z "$baseline_sha" ]; then
    fail_closed "baseline is not a reachable commit"
  fi
  if [ "$baseline_sha" = "$head_sha" ]; then
    fail_closed "resolved baseline ${baseline_sha} equals HEAD; refusing to compare HEAD with itself"
  fi
  baseline=$baseline_sha
  echo "Semgrep mode: gate. Baseline ${baseline} (source=${baseline_source})"
  set -- "$@" --baseline-commit "$baseline"
else
  echo "Semgrep mode: gate. No baseline (source=${baseline_source}); scanning HEAD without --baseline-commit"
fi
echo "mode=gate" >> "$output_file"

if [ "$fail_on" = "true" ]; then
  set -- "$@" --error
fi

semgrep scan --metrics=off --severity ERROR --severity WARNING \
  --exclude .christex-standards \
  "$@" .
