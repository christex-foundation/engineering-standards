#!/usr/bin/env bash
# Fail if any SECURITY DEFINER function lacks search_path in proconfig.
# Rule 7, Christex Secure Coding Standard v1.2.
#
# Opt-in: pass MIGRATIONS_PATH (directory of *.sql) and/or MIGRATE_COMMAND.
# Skips cleanly when the path is empty or missing, or when no SQL files exist.
set -euo pipefail

migrations_path="${MIGRATIONS_PATH:-}"
migrate_command="${MIGRATE_COMMAND:-}"
database_url="${DATABASE_URL:-postgres://postgres:postgres@127.0.0.1:5432/app_db}"

if [ -z "$migrations_path" ] && [ -z "$migrate_command" ]; then
  echo "No migrations-path or migrate-command; skipping SECURITY DEFINER catalog test."
  exit 0
fi

if [ -n "$migrations_path" ] && [ ! -d "$migrations_path" ]; then
  echo "migrations-path ${migrations_path} does not exist; skipping catalog test."
  exit 0
fi

if ! command -v psql >/dev/null 2>&1; then
  echo "psql is required for the catalog test." >&2
  exit 1
fi

export PSQLRC=/dev/null
psql_base=(psql "$database_url" -v ON_ERROR_STOP=1 -X -q)

if [ -n "$migrate_command" ]; then
  echo "Running migrate-command"
  export DATABASE_URL="$database_url"
  # Trusted workflow input only — never interpolate the PR title or body.
  # shellcheck disable=SC2086
  eval "$migrate_command"
elif [ -n "$migrations_path" ]; then
  mapfile -t sql_files < <(
    find "$migrations_path" -type f -name '*.sql' \
      ! -name '*seed*' \
      ! -path '*/seed/*' \
      ! -path '*/seeds/*' \
      | sort
  )
  if [ "${#sql_files[@]}" -eq 0 ]; then
    echo "No *.sql files under ${migrations_path}; skipping catalog test."
    exit 0
  fi
  echo "Applying ${#sql_files[@]} SQL files from ${migrations_path}"
  for f in "${sql_files[@]}"; do
    echo "  $f"
    "${psql_base[@]}" -f "$f"
  done
fi

# Catalog query from SCS v1.2 Rule 7. Fails if this returns any row.
offenders="$("${psql_base[@]}" -Atc "
SELECT p.oid::regprocedure
FROM pg_catalog.pg_proc p
JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
WHERE p.prosecdef
  AND n.nspname NOT IN ('pg_catalog', 'information_schema')
  AND NOT EXISTS (
    SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%'
  );
")"

if [ -n "$offenders" ]; then
  echo "Rule 7: SECURITY DEFINER function(s) without search_path in proconfig:" >&2
  printf '%s\n' "$offenders" >&2
  echo "SET search_path = pg_catalog, pg_temp on each definer function." >&2
  exit 1
fi

echo "All SECURITY DEFINER functions have search_path pinned in proconfig."
