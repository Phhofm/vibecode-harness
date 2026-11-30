"""CI release gate: parse `bootstrap.sh --health --json` and fail on any
issue. Runs inside the e2e-container fresh-machine simulation, but works
anywhere: the only input is the health report path.

    ./bootstrap.sh --health --json > health-report.json
    python3 scripts/health_gate.py health-report.json
"""
from __future__ import annotations

import json
import sys


def main() -> int:
    path = sys.argv[1] if len(sys.argv) > 1 else "health-report.json"
    with open(path, encoding="utf-8") as fh:
        report = json.load(fh)
    ok = bool(report.get("ok"))
    issues = report.get("issues", [])
    print(f"health gate: ok={ok} issues={len(issues)}")
    for issue in issues:
        print(f"  - {issue.get('message', '')}")
    if not ok:
        print("HEALTH-JSON-GATE-FAILED")
        return 1
    print("HEALTH-JSON-GATE-PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
