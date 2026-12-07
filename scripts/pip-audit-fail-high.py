#!/usr/bin/env python3
"""Read pip-audit JSON on stdin. Fail on HIGH/CRITICAL (and unknown) only.

Medium/low are printed and do not fail the build. Rule 9, SCS v1.2.
"""
from __future__ import annotations

import json
import sys

FAIL = {"high", "critical"}


def severity_of(vuln: dict) -> str:
    for key in ("severity", "cvss_severity", "fix_severity"):
        val = vuln.get(key)
        if isinstance(val, str) and val.strip():
            return val.strip().lower()
    return "unknown"


def main() -> int:
    raw = sys.stdin.read()
    if not raw.strip():
        print("pip-audit produced no JSON.")
        return 0
    data = json.loads(raw)
    blocking: list[str] = []
    reported: list[str] = []
    deps = data.get("dependencies") or []
    for dep in deps:
        name = dep.get("name") or "?"
        version = dep.get("version") or "?"
        for vuln in dep.get("vulns") or []:
            vid = vuln.get("id") or "?"
            sev = severity_of(vuln)
            line = f"{name}=={version} {vid} severity={sev}"
            if sev in FAIL or sev == "unknown":
                blocking.append(line)
            else:
                reported.append(line)
    for line in reported:
        print(f"reported (does not fail): {line}")
    if blocking:
        print("Rule 9: high/critical (or unsevered) Python advisories:", file=sys.stderr)
        for line in blocking:
            print(f"  {line}", file=sys.stderr)
        return 1
    print("No high/critical Python advisories.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
