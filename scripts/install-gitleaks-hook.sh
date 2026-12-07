#!/usr/bin/env bash
# Install scripts/gitleaks-pre-commit.sh as .git/hooks/pre-commit.
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "Run this from inside a git clone." >&2
  exit 1
}

src="${root}/scripts/gitleaks-pre-commit.sh"
dst="${root}/.git/hooks/pre-commit"

if [ ! -f "$src" ]; then
  echo "Missing ${src}. Copy scripts/ and .gitleaks.toml from engineering-standards." >&2
  exit 1
fi

if [ -e "$dst" ] && ! grep -q 'gitleaks protect --staged' "$dst" 2>/dev/null; then
  echo "A different pre-commit hook already exists at ${dst}." >&2
  echo "Install the pre-commit framework instead, or merge the Gitleaks call by hand." >&2
  exit 1
fi

cp "$src" "$dst"
chmod +x "$dst"
echo "Installed Gitleaks pre-commit hook at ${dst}"
echo "Requires the gitleaks binary on PATH (brew install gitleaks)."
