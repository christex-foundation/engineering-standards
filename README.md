# Christex engineering standards — CI security ruleset

Shared GitHub Actions and scanner config for Christex repositories. Other
repos **call** the reusable workflows here; they do not copy `reusable-*.yml`.

This is the org home for CI security, aligned with **Christex Secure Coding
Standard v1.2**. Stack we optimize for: Next.js / TypeScript apps on Vercel
(for example future-of-work, krio-voices). Some product repos are **private
on GitHub Free**, so this ruleset does not depend on GitHub Advanced
Security (no Code Scanning upload, no native secret scanning).

Do not put tokens, keys, or credentials in this repository. Use placeholders
and GitHub secrets on the consuming repo or org.

**This PR is scanner plumbing only. It does not complete the Secure Coding
Standard v1.2 CI ruleset.** Registry packs run, but `semgrep.yml` is
`rules: []`, so most “Enforced by CI” rows in the standard are **not**
enforced yet. Follow-up work is listed below.

**Semgrep CE licence:** Semgrep Community Edition is **LGPL-2.1**. Christex
uses it **only as a CI container image**, not vendored into product source
or shipped artifacts. The CTO accepted that use.

## Tools

| Tool | When | Default posture |
| --- | --- | --- |
| **Semgrep** (SAST) | Every PR | JS/TS/React/Next.js/Node + secrets packs. ERROR and WARNING only. Diff-aware vs the PR base. |
| **Gitleaks** (secrets) | Every PR **and** a local pre-commit hook | MIT CLI from GitHub Releases (checksum-pinned). Default rules minus noisy `generic-api-key`. Fixtures, vendor, lockfiles allowlisted. Job failure is the signal. |
| **Dependabot** | Alerts + weekly version PRs | npm + GitHub Actions. Minor/patch npm grouped. Alerts/security updates are a GitHub **setting**, not this YAML. |
| **Checkov** (IaC) | **Only** if the repo has Terraform, CloudFormation, Kubernetes/Helm, Bicep, ARM, or Pulumi | Opt-in job. Skips quietly if no IaC files. Fails on HIGH/CRITICAL only. |
| **Trivy** (containers) | **Only** on a built image pinned by **digest** (`@sha256:…`) | Opt-in job. Rejects floating tags (`:latest`, `:main`). Fails on HIGH/CRITICAL; ignores unfixed CVEs. |

Vercel-only Next.js apps: Semgrep + Gitleaks + Dependabot. Leave Checkov and Trivy commented out.

## Adopt in a Christex repo

1. **Allow other org repos to call these workflows** (this repo is private).
   Post-merge (David): **Settings → Actions → General → Access** → *Accessible from repositories in the `christex-foundation` organization*.
2. **Org settings (once, David):** **Settings → Code security and analysis** → enable **Dependabot alerts** and **Dependabot security updates** for all repositories.
3. **Call the reusable workflows.** Add a thin caller in the app repo that matches [`examples/security.yml`](examples/security.yml). Do **not** copy `reusable-*.yml`. Pin every `uses:` ref to `@<pin SHA>` (a commit from this repo), never `@main`. Require the job named exactly `ci` in branch protection.
4. **Copy config files** (keep them in sync when this repo changes):
   - `.gitleaks.toml`, `.semgrepignore`, `.pre-commit-config.yaml`
   - `.github/dependabot.yml` ← from [`.github/dependabot.yml`](.github/dependabot.yml) (drop the `npm` block if the repo has no `package.json`)
   - optional: `semgrep.yml`, `scripts/gitleaks-pre-commit.sh`, `scripts/install-gitleaks-hook.sh`
5. **Opt in only if they apply**
   - IaC present → uncomment the `checkov` job and add `checkov` to `ci.needs`.
   - You build a container → uncomment `trivy`, pass `image-ref: <registry>/<image>@sha256:<64 hex>` of the image **you just built**, and add `trivy` to `ci.needs`. Do not scan `:latest`.
6. **Private / GitHub Free — install the local Gitleaks hook** (below). Native GitHub secret scanning and push protection are not available on private Free repos; the hook is the control that runs before `git push`.

### Secrets a consuming repo may set

| Secret | Required | Purpose |
| --- | --- | --- |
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

## What each reusable workflow accepts

| Workflow | Important inputs | Safe defaults |
| --- | --- | --- |
| [`reusable-semgrep.yml`](.github/workflows/reusable-semgrep.yml) | `configs`, `extra-config`, `working-directory` | Packs above; fail on ERROR/WARNING; runs on Dependabot PRs too |
| [`reusable-gitleaks.yml`](.github/workflows/reusable-gitleaks.yml) | `gitleaks-version` | CLI `8.30.1` with a per-arch sha256 map; job failure is the signal |
| [`reusable-checkov.yml`](.github/workflows/reusable-checkov.yml) | `directory`, `framework`, `skip-if-no-iac` | Skip if no IaC; HIGH/CRITICAL; no secrets framework |
| [`reusable-trivy.yml`](.github/workflows/reusable-trivy.yml) | **`image-ref` (required, digest)** | HIGH/CRITICAL; `ignore-unfixed: true` |

Third-party **actions** are pinned to commit SHAs, not tags. The Semgrep image is pinned to `semgrep/semgrep:1.188.0@sha256:6b9720fe4840fd9469f9189ce61a8cfa5ff6200c786e7ef5a822c3ec58f880c8` (multi-arch index digest, Docker Hub, 7 Dec 2026).

## Still to come (follow-up PR)

This plumbing does **not** complete SCS v1.2 CI. Next PR should add:

- Custom Semgrep rules for the standard’s paths (`semgrep.yml` is currently `rules: []`, so most “Enforced by CI” rows are not enforced yet)
- A `pnpm audit --audit-level high` / `pip-audit` job
- `.github/actions/new-deps` (`deps-approved`)
- The database catalog test for `SECURITY DEFINER` `search_path`
- A **single** reusable workflow that runs all of it, called from `ci` and pinned to a SHA

Known follow-ups (also not this PR):

- Checkov currently pulls a **floating** image `docker://ghcr.io/bridgecrewio/checkov:3.4.14` (via checkov-action); digest-pin it
- Pre-commit `rev` should be pinned to a **SHA**, not `v8.30.1`

## Files

```
.github/workflows/reusable-*.yml   # called by other repos (workflow_call)
.github/dependabot.yml             # npm + github-actions template
examples/security.yml              # example caller (call; do not copy reusable-*.yml)
.gitleaks.toml                     # org Gitleaks config
.semgrepignore / semgrep.yml       # path suppressions + pack list
.pre-commit-config.yaml
scripts/gitleaks-pre-commit.sh
scripts/install-gitleaks-hook.sh
```
