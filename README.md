# Christex engineering standards — CI security ruleset

Shared GitHub Actions and scanner config for Christex repositories. Other
repos **call** the reusable workflow here; they do not copy `reusable-*.yml`.

This is the org home for CI security, aligned with **Christex Secure Coding
Standard v1.2**. Stack we optimize for: Next.js / TypeScript apps on Vercel
(for example future-of-work, krio-voices). Some product repos are **private
on GitHub Free**, so this ruleset does not depend on GitHub Advanced
Security (no Code Scanning upload, no native secret scanning).

Do not put tokens, keys, or credentials in this repository. Use placeholders
and GitHub secrets on the consuming repo or org.

**Status (v1.2 CI):** the shared ruleset enforces the standard's "Enforced by
CI" rows, with one exception called out in the mapping below (Rule 3 header
baseline e2e, which needs the app running). `semgrep.yml` holds the custom
rules. Prove them with `./scripts/test-semgrep.sh` (`semgrep --test`).

**Do not adopt this in application repos until this repository is public, or
until `STANDARDS_READ_TOKEN` is set.** A consuming repo's `GITHUB_TOKEN` is
scoped to the caller and cannot clone this private repo, so the second
checkout of the Semgrep rules and scripts would fail. Making this repo
**public** is the preferred end state and awaits David's decision. Until then,
store a fine-grained PAT with `contents:read` on `engineering-standards` only
as `STANDARDS_READ_TOKEN` on the consuming repo (placeholder in YAML; never
commit a real token). Drop the secret once the repo is public.

**Semgrep CE licence:** Semgrep Community Edition is **LGPL-2.1**. Christex
uses it **only as a CI container image**, not vendored into product source
or shipped artifacts. The CTO accepted that use.

## Tools

| Tool | When | Default posture |
| --- | --- | --- |
| **Semgrep** (SAST) | Every PR **and** every push | Registry packs (JS/TS/React/Next.js/Node + secrets) **plus** the Christex rules in `semgrep.yml`. ERROR and WARNING only. PRs are diff-aware vs the PR base. Pushes use `--baseline-commit` (see Baselines below). Consuming repos do not copy the rules. |
| **Gitleaks** (secrets) | Every PR **and** a local pre-commit hook | MIT CLI from GitHub Releases (checksum-pinned). Default rules minus noisy `generic-api-key`. Fixtures, vendor, lockfiles allowlisted. Job failure is the signal. |
| **Dependency audit** | Every PR, when a Node or Python manifest exists | `pnpm audit --audit-level high`, or `npm audit --audit-level=high` for `package-lock.json`, or `yarn audit --level high` for `yarn.lock`. A bun lockfile without pnpm/npm lock emits a warning (does not run `bun audit`). `pip-audit` for Python, failing on high/critical only. Dependabot PRs are not a substitute. |
| **New direct deps** | Every PR | Fails if `package.json` / `pyproject.toml` / `requirements*` / `Pipfile` add a new direct name without the `deps-approved` label. Version bumps of existing names pass. |
| **SECURITY DEFINER catalog** | Opt-in `migrations-path` | Postgres service; apply `*.sql`; fail if any `SECURITY DEFINER` function lacks `search_path` in `proconfig`. Skips when the path is empty or missing. |
| **Dependabot** | Alerts + weekly version PRs | npm + GitHub Actions. Minor/patch npm grouped. Alerts/security updates are a GitHub **setting**, not this YAML. |
| **Checkov** (IaC) | **Only** if the repo has Terraform, CloudFormation, Kubernetes/Helm, Bicep, ARM, or Pulumi | Opt-in. Skips quietly if no IaC. Fails on HIGH/CRITICAL only. Image pinned by digest. |
| **Trivy** (containers) | **Only** on a built image pinned by **digest** (`@sha256:…`) | Opt-in. Rejects floating tags. Fails on HIGH/CRITICAL; ignores unfixed CVEs. |

Vercel-only Next.js apps: Semgrep + Gitleaks + audit + new-deps + Dependabot. Leave Checkov, Trivy, and `migrations-path` off unless they apply.

## Semgrep baselines, full scan, and the findings register

Develop pushes were failing the gate on findings that already existed on the branch (FoW: on the order of 181). The CTO's decision: **fail only on new findings**. Do not suppress existing ones, do not loosen rules, and do not add ignores.

**Pull requests** — unchanged. `semgrep scan --baseline-commit <PR base SHA>`. New findings vs the PR base fail the job and fail `ci`.

**Pushes** (including `develop`) — `semgrep scan --baseline-commit` with `github.event.before`. If that SHA is all zeros (new branch) or unreachable (force-push, or missing from a shallow clone), fall back to `git merge-base HEAD origin/<default branch>`. If no base can be found, or the resolved baseline **equals HEAD** (force-push or `workflow_dispatch` on the default branch), the job **fails closed** with a clear error; it never silently scans nothing, never compares HEAD with itself, and never silently skips the gate. The log line `Semgrep mode: gate. Baseline <sha> (source=…)` says which SHA was used. Optional `baseline_ref` input overrides the push baseline; it is validated as a whole string (40-hex SHA or a safe ref name; newlines and control characters are rejected) and passed only via `env:` — never interpolated into `run:`.

**Full tree, report-only** — on `schedule` events and on `release/*` refs. No `--error`; findings do not fail the job, so they do not turn `ci` red. JSON and SARIF upload as the `semgrep-full-scan` artifact, and the log prints a count by rule. Put the weekly `schedule:` cron on the **caller** (`examples/security.yml`); a reusable workflow cannot schedule itself. `actions/upload-artifact` v4.6.2 uploads with `ACTIONS_RUNTIME_TOKEN`, so the caller does **not** grant `actions: write` — workflow-level `contents: read` is enough, and a called job that asked for more would break existing callers. Pin the caller `uses:` to `@<pin SHA>` of this repo, never `@main`.

**Findings register** — each product repo keeps a register of known findings (ticket, owner, expiry). Compare the weekly artifact's per-rule counts to that register. Treat a new rule ID or a rising count as work, not as a reason to mute CI.

**`nosemgrep`** — only for a **confirmed false positive**, with a reason on the same line or the line above (`// nosemgrep: christex.scs.rule6.raw-json-unparsed # <why>`). Do not use it to grandfather real issues. Do not add path ignores here to make a repo green.

**`ci` aggregator** — `if: always()`, needs the ruleset, fails unless every needed result is `success`. Report-only full scans exit 0, so they do not turn `ci` red. Push and PR gates still fail `ci` on new findings.

## What CI enforces (SCS v1.2)

Rows marked **Review only** stay review-only. This table is the "Enforced by CI" list.

| Rule | How the standard says CI enforces it | What this repo runs |
| --- | --- | --- |
| 1. All database access goes through `lib/server/data/` | Semgrep fails a route handler that imports the database client | `christex.scs.rule1.no-db-in-routes` (+ Python) |
| 1. Deny by default | Semgrep fails a route not wrapped in the auth helper and not on the public-route list | `christex.scs.rule1.deny-by-default` (+ const handler + Python). **Convention:** `lib/server/public-routes.ts` exporting `PUBLIC_ROUTES` / `isPublicRoute`. Python: `app/server/public_routes.py` (underscore, so it is importable) exporting `PUBLIC_ROUTES` / `is_public_route`. A handler is treated as public iff it imports those. Auth helpers: `requireAuth` / `withAuth` / `getAuthContext` from `lib/server/auth` (Python: `require_auth` / `get_auth_context` / `Depends(get_current_user)` from `app/server/auth`). See `examples/lib/server/public-routes.ts`. |
| 2. Outbound fetch through `safe-fetch` | Semgrep fails server-side fetch with a non-literal URL outside `lib/server/safe-fetch` | `christex.scs.rule2.fetch-non-literal` (+ Python) |
| 2. Safe content types, nosniff, no inline SVG or HTML | Semgrep fails a response that copies the upstream content type | `christex.scs.rule2.copy-upstream-content-type` (+ Python) |
| 3. `script-src` nonce + `strict-dynamic` (or SHA-256 for static exports), no `unsafe-inline` / `unsafe-eval` | Semgrep fails `'unsafe-inline'` or `'unsafe-eval'` in `script-src`. `style-src` is not checked | `christex.scs.rule3.script-src-unsafe` |
| 3. Header baseline and CORS | One e2e test asserts the headers, and CORS for a listed and an unlisted origin | **Not run by the shared ruleset** — it needs the app serving. Copy `examples/e2e/header-baseline.spec.ts` into the app's Playwright (or equivalent) suite and gate the app's own test job on it. Semgrep does enforce closed CORS: no Origin reflection (`christex.scs.rule3.cors-reflect-origin`) and no wildcard + credentials (`christex.scs.rule3.cors-wildcard-credentials`). |
| 4. No secrets in code or history | Gitleaks in CI, plus a pre-commit hook | `reusable-gitleaks.yml` + `.pre-commit-config.yaml` (`rev` pinned to the v8.30.1 commit SHA) |
| 4. No secrets in URLs, logs masked | Semgrep fails secret env vars in URL strings and loggers not built from `lib/server/log` | `christex.scs.rule4.secret-in-url` (+ Python), `christex.scs.rule4.logger-not-from-helper` (+ Python) |
| 4. No secrets in client code | Semgrep fails a server-only secret read in client code. Gitleaks scans the repo | `christex.scs.rule4.secret-in-client` + Gitleaks |
| 5. Paid calls through the vendor wrapper | Semgrep fails vendor SDK imports outside `lib/server/vendors/` | `christex.scs.rule5.vendor-sdk-outside-wrapper` (+ Python). Dashboard caps stay review-only. Add a new paid SDK to the import list via a PR here. |
| 6. Schema validation at the boundary | Semgrep fails raw `req.json()` or `searchParams` use without a schema parse | `christex.scs.rule6.raw-json-destructure`, `raw-json-unparsed`, `raw-search-params` (Python: Pydantic `model_validate` wrapping `await request.json()`) |
| 7. SECURITY DEFINER `search_path` in migrations | Semgrep fails a migration with `SECURITY DEFINER` and no `SET search_path = pg_catalog, pg_temp` | `christex.scs.rule7.definer-search-path` |
| 7. Every definer function keeps `search_path` set | Catalog test on the migrated test database | `scripts/check-definer-search-path.sh`, opt-in `migrations-path` |
| 9. New direct dependency approved | Fails when a new direct dependency has no `deps-approved` label | `.github/actions/new-deps` (`require-label` input, default `deps-approved`) |
| 9. No high or critical advisories | Dependency audit | `pnpm audit --audit-level high` / `npm audit --audit-level=high` / `pip-audit` (high/critical only) |

## Adopt in a Christex repo

1. **Allow other org repos to call these workflows** (this repo is private).
   Post-merge (David): **Settings → Actions → General → Access** → *Accessible from repositories in the `christex-foundation` organization*. Preferred: make this repo **public** so `STANDARDS_READ_TOKEN` is unnecessary.
2. **Org settings (once, David):** **Settings → Code security and analysis** → enable **Dependabot alerts** and **Dependabot security updates** for all repositories.
3. **Call the reusable workflow** only after the repo is public **or** `STANDARDS_READ_TOKEN` is set on the consuming repo. Add a thin caller that matches [`examples/security.yml`](examples/security.yml). Do **not** copy `reusable-*.yml`. Pin every `uses:` ref to `@<pin SHA>` (a commit from this repo), never `@main`. Require the job named exactly `ci` in branch protection. Pass `STANDARDS_READ_TOKEN` while this repo is private (placeholder in YAML).
4. **Copy config files** (keep them in sync when this repo changes):
   - `.gitleaks.toml`, `.semgrepignore`, `.pre-commit-config.yaml`
   - `.github/dependabot.yml` ← from [`.github/dependabot.yml`](.github/dependabot.yml) (drop the `npm` block if the repo has no `package.json`)
   - optional: `scripts/gitleaks-pre-commit.sh`, `scripts/install-gitleaks-hook.sh`
   - Do **not** copy `semgrep.yml`. The reusable workflow loads the Christex rules from this repo at the pinned SHA.
5. **Create the `deps-approved` label** on the consuming repo (or org). Tech leads apply it when they OK a new direct dependency.
6. **Opt in only if they apply** (uncomment / set `with:` on the ruleset call):
   - SQL migrations → `migrations-path: prisma/migrations` (or similar) so the catalog test runs.
   - IaC present → `run-checkov: true`.
   - You build a container → `run-trivy: true` and `image-ref: <registry>/<image>@sha256:<64 hex>` of the image **you just built**. Do not scan `:latest`.
7. **Private / GitHub Free — install the local Gitleaks hook** (below). Native GitHub secret scanning and push protection are not available on private Free repos; the hook is the control that runs before `git push`.
8. **Header baseline e2e** — copy [`examples/e2e/header-baseline.spec.ts`](examples/e2e/header-baseline.spec.ts) into the app's e2e suite.

### Secrets a consuming repo may set

| Secret | Required | Purpose |
| --- | --- | --- |
| `STANDARDS_READ_TOKEN` | While this repo is private | Fine-grained PAT, `contents:read` on `engineering-standards` only. Fallback is `GITHUB_TOKEN` (works only when caller and callee are the same repo). Drop when this repo is public. Placeholder in YAML; never commit a real token. |
| `SEMGREP_APP_TOKEN` | No | Not used. Scans are Semgrep Community Edition (`semgrep scan`). |
| `REGISTRY_USERNAME` / `REGISTRY_PASSWORD` | Only with Trivy on a private registry | Registry auth. Use `${{ secrets.GITHUB_TOKEN }}` for GHCR if the job has `packages: read`. |

Placeholders only in YAML. Real values live in GitHub secrets.

### Local Gitleaks (pre-commit)

**Preferred — [pre-commit](https://pre-commit.com) framework**

```bash
pipx install pre-commit    # or: brew install pre-commit
pre-commit install
pre-commit run gitleaks --all-files
```

**Alternative — git hook, no Python**

```bash
brew install gitleaks      # or install from GitHub Releases
./scripts/install-gitleaks-hook.sh
```

`SKIP=gitleaks git commit …` skips one commit. Do not make that the default.

## What the reusable workflow accepts

[`reusable-ruleset.yml`](.github/workflows/reusable-ruleset.yml) is the one `workflow_call` a consuming repo needs. It runs Semgrep (packs + Christex rules), Gitleaks, the dependency audit, the new-deps label gate, and — when opted in — the definer catalog test, Checkov, and Trivy.

| Input | Default | Notes |
| --- | --- | --- |
| `require-label` | `deps-approved` | Label name for Rule 9 |
| `migrations-path` | `""` (skip) | Directory of `*.sql`. Missing/empty skips cleanly |
| `migrate-command` | `""` | Optional; `DATABASE_URL` is set to the test Postgres. **Trusted workflow input only** — never interpolate the PR title or body into this command. |
| `run-checkov` / `run-trivy` | `false` | Opt-in |
| `image-ref` | `""` | Required if `run-trivy` is true; must be digest-pinned |
| `configs` / `extra-config` | JS/TS packs; extra file in the caller if present | Christex `semgrep.yml` is always loaded from this repo |
| `baseline_ref` | `""` | Optional push-baseline override. 40-hex SHA or a safe git ref. Ignored on pull_request. |

Standalone `reusable-semgrep.yml` / `reusable-gitleaks.yml` / `reusable-checkov.yml` / `reusable-trivy.yml` remain for a repo that needs a single scanner. New callers should use `reusable-ruleset.yml`.

The composite action for Rule 9, if a workflow wants it outside the ruleset:

```yaml
- uses: christex-foundation/engineering-standards/.github/actions/new-deps@<pin SHA>
  with:
    require-label: deps-approved
```

Third-party **actions** are pinned to commit SHAs, not tags (`actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02` is v4.6.2). Container images are pinned by digest:

- Semgrep CE `semgrep/semgrep:1.188.0@sha256:6b9720fe4840fd9469f9189ce61a8cfa5ff6200c786e7ef5a822c3ec58f880c8` (multi-arch index, Docker Hub, 7 Dec 2026)
- Checkov `ghcr.io/bridgecrewio/checkov:3.4.14@sha256:3f1d4443b31f76a125764803a786f1370a0fe84627d531e8890b7b5d35f73511` (multi-arch index, GHCR `docker-content-digest`, 7 Dec 2026)
- Postgres `postgres:16.6@sha256:557fea37a744d5f4c8faab304b0a90858b53ab119735a88c131fd19dab802f36` (Docker Hub, 7 Dec 2026)

Gitleaks pre-commit `rev` is `83d9cd684c87d95d656c1458ef04895a7f1cbd8e`, the commit the `v8.30.1` tag points at (GitHub git/ref + commits API, 7 Dec 2026).

## Prove the Semgrep rules

```bash
pip install 'semgrep==1.188.0'   # or use the CI image
./scripts/test-semgrep.sh
./scripts/test-semgrep-baseline.sh
```

SQL fixtures live under `tests/sql/` because `semgrep --test` applies every rule in a config to every sibling test file, and the JS parser errors on `.sql`. The baseline script proves: a push with a new finding fails; a push with only old findings passes; all-zeros `before` falls back to merge-base (unique finding on the new branch fails; no resolvable base fails closed); baseline equal to HEAD fails closed; a newline in `baseline_ref` is rejected; a full scan reports and does not fail.

## Files

```
.github/workflows/reusable-ruleset.yml   # the one workflow_call consuming repos need
.github/workflows/reusable-*.yml         # standalone scanners (ruleset inlines them)
.github/actions/new-deps                 # Rule 9 composite action
.github/actions/definer-catalog          # Rule 7 catalog action
.github/dependabot.yml
.github/workflows/ci.yml                 # this repo's own ci (semgrep --test + ruleset)
examples/security.yml                    # example caller (pin @<pin SHA>)
examples/e2e/header-baseline.spec.ts     # Rule 3 e2e for the app repo
examples/lib/server/public-routes.ts     # Rule 1 public-route list convention
semgrep.yml / semgrep.ts / semgrep.py    # Christex rules + JS/TS/Python fixtures
tests/sql/                               # Rule 7 fixtures
scripts/check-new-deps.py
scripts/check-definer-search-path.sh
scripts/semgrep-scan.sh              # PR/push baseline + report-only full scan
scripts/test-semgrep.sh
scripts/test-semgrep-baseline.sh
.gitleaks.toml
.pre-commit-config.yaml
```
