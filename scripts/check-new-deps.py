#!/usr/bin/env python3
"""Fail a PR that adds a new direct dependency without the required label.

Compares package.json / pyproject.toml / requirements*.txt against the PR
base. Version bumps of existing names are allowed. Transitive lockfile-only
changes are ignored. Rule 9, Christex Secure Coding Standard v1.2.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

try:
    import tomllib
except ImportError:  # pragma: no cover
    tomllib = None  # type: ignore[assignment]

REQ_NAME = re.compile(r"^\s*([A-Za-z0-9_.-]+)")
MANIFESTS = (
    "package.json",
    "pyproject.toml",
    "Pipfile",
)
REQ_GLOB = ("requirements.txt", "requirements.in", "requirements-*.txt")


def git_show(sha: str, path: str) -> str | None:
    r = subprocess.run(
        ["git", "show", f"{sha}:{path}"],
        check=False,
        capture_output=True,
        text=True,
    )
    if r.returncode != 0:
        return None
    return r.stdout


def git_ls(sha: str) -> set[str]:
    r = subprocess.run(
        ["git", "ls-tree", "-r", "--name-only", sha],
        check=True,
        capture_output=True,
        text=True,
    )
    return {line for line in r.stdout.splitlines() if line}


def npm_direct_names(text: str) -> set[str]:
    data = json.loads(text)
    names: set[str] = set()
    for key in ("dependencies", "devDependencies", "optionalDependencies", "peerDependencies"):
        block = data.get(key) or {}
        if isinstance(block, dict):
            names.update(block)
    return names


def req_names(text: str) -> set[str]:
    names: set[str] = set()
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith("-"):
            continue
        line = line.split(";", 1)[0].strip()
        m = REQ_NAME.match(line)
        if m:
            names.add(m.group(1).lower())
    return names


def pyproject_names(text: str) -> set[str]:
    if tomllib is None:
        raise SystemExit("tomllib is required to parse pyproject.toml")
    data = tomllib.loads(text)
    names: set[str] = set()

    def add_list(items) -> None:
        if not items:
            return
        for item in items:
            if isinstance(item, str):
                m = REQ_NAME.match(item)
                if m:
                    names.add(m.group(1).lower())

    project = data.get("project") or {}
    add_list(project.get("dependencies"))
    optional = project.get("optional-dependencies") or {}
    if isinstance(optional, dict):
        for items in optional.values():
            add_list(items)
    groups = data.get("dependency-groups") or {}
    if isinstance(groups, dict):
        for items in groups.values():
            add_list(items)

    poetry = (data.get("tool") or {}).get("poetry") or {}
    deps = poetry.get("dependencies") or {}
    if isinstance(deps, dict):
        names.update(k.lower() for k in deps if k.lower() != "python")
    for group in (poetry.get("group") or {}).values():
        if isinstance(group, dict):
            gdeps = group.get("dependencies") or {}
            if isinstance(gdeps, dict):
                names.update(k.lower() for k in gdeps)
    return names


def pipfile_names(text: str) -> set[str]:
    if tomllib is None:
        raise SystemExit("tomllib is required to parse Pipfile")
    # Pipfile is TOML-like; tomllib accepts it for the packages tables.
    data = tomllib.loads(text)
    names: set[str] = set()
    for table in ("packages", "dev-packages"):
        block = data.get(table) or {}
        if isinstance(block, dict):
            names.update(k.lower() for k in block)
    return names


def names_for(path: str, text: str) -> set[str]:
    base = Path(path).name
    if base == "package.json":
        return npm_direct_names(text)
    if base == "pyproject.toml":
        return pyproject_names(text)
    if base == "Pipfile":
        return pipfile_names(text)
    if base.startswith("requirements"):
        return req_names(text)
    return set()


def is_manifest(path: str) -> bool:
    base = Path(path).name
    if base in MANIFESTS:
        return True
    if base.startswith("requirements") and base.endswith((".txt", ".in")):
        return True
    return False


def main() -> int:
    if os.environ.get("GITHUB_EVENT_NAME") not in {"pull_request", "pull_request_target"}:
        print("Not a pull_request event; skipping new-direct-dependency check.")
        return 0
    if os.environ.get("GITHUB_EVENT_NAME") == "pull_request_target":
        print("pull_request_target is not used by this ruleset.", file=sys.stderr)
        return 1

    base = os.environ.get("BASE_SHA") or ""
    head = os.environ.get("HEAD_SHA") or ""
    label = os.environ.get("REQUIRE_LABEL") or "deps-approved"
    labels_raw = os.environ.get("PR_LABELS") or "[]"
    if not base or not head:
        print("BASE_SHA and HEAD_SHA are required.", file=sys.stderr)
        return 1

    try:
        labels = json.loads(labels_raw)
        if labels is None:
            labels = []
        if not isinstance(labels, list):
            labels = []
        labels = [x for x in labels if isinstance(x, str)]
    except json.JSONDecodeError:
        labels = [s.strip() for s in labels_raw.split(",") if s.strip()]
    has_label = label in labels

    base_files = {p for p in git_ls(base) if is_manifest(p)}
    head_files = {p for p in git_ls(head) if is_manifest(p)}
    added: dict[str, set[str]] = {}

    for path in sorted(base_files | head_files):
        before = git_show(base, path)
        after = git_show(head, path)
        if after is None:
            continue
        try:
            old = names_for(path, before) if before is not None else set()
            new = names_for(path, after)
        except (json.JSONDecodeError, ValueError) as exc:
            print(f"Could not parse {path}: {exc}", file=sys.stderr)
            return 1
        delta = new - old
        if delta:
            added[path] = delta

    if not added:
        print("No new direct dependencies.")
        return 0

    print("New direct dependencies:")
    for path, names in added.items():
        print(f"  {path}: {', '.join(sorted(names))}")

    if has_label:
        print(f"PR has label {label!r}; allowing.")
        return 0

    print(
        f"Rule 9: new direct dependencies require the {label!r} label "
        "(tech lead OK). Add the label, or remove the new packages.",
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main())
