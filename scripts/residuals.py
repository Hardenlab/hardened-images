#!/usr/bin/env python3
"""Reported vulnerabilities of an image, checked against the documented residuals; OpenVEX for the published image.

Reported: every known exploited vulnerability (CISA KEV) at any severity, plus every high or critical one whose
package already has a fix. Each reported finding must be fixed in the image or documented as a residual, in the
image's residuals.toml (at build time) or in its published OpenVEX document (when re-checking a published image).

    residuals.py check <grype.json> <residuals.toml | vex.json>
        exit 1 if a reported finding is not documented
    residuals.py vex <grype.json> <residuals.toml> <repository> <digest>
        prints the OpenVEX document of the documented residuals found in this scan

Standard library only (Python 3.11+).
"""

import json
import sys
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import quote

REPORTED_SEVERITIES = {"Critical", "High"}
STATUSES = {"affected", "not_affected"}
#: OpenVEX justifications for not_affected.
JUSTIFICATIONS = {
    "component_not_present",
    "vulnerable_code_not_present",
    "vulnerable_code_not_in_execute_path",
    "vulnerable_code_cannot_be_controlled_by_adversary",
    "inline_mitigations_already_exist",
}
FIELDS = ("vulnerability", "package", "version", "status", "why", "applies_when", "how_to_check", "review", "added")
OPENVEX_CONTEXT = "https://openvex.dev/ns/v0.2.0"


def reported(grype_json: Path) -> list[dict]:
    """The findings to report, one per (vulnerability, package)."""
    found = {}
    for match in json.loads(grype_json.read_text())["matches"]:
        vuln, artifact = match["vulnerability"], match["artifact"]
        kev = bool(vuln.get("knownExploited"))
        fixed = vuln.get("fix", {}).get("state") == "fixed"
        if not (kev or (vuln.get("severity") in REPORTED_SEVERITIES and fixed)):
            continue
        key = (vuln["id"], artifact["name"], artifact["version"])
        found.setdefault(key, {
            "vulnerability": vuln["id"], "package": artifact["name"], "version": artifact["version"],
            "purl": artifact.get("purl", ""), "severity": vuln.get("severity", "Unknown"), "kev": kev,
            "fix": ", ".join(vuln.get("fix", {}).get("versions", [])) or "-",
        })
    return sorted(found.values(), key=lambda f: (f["vulnerability"], f["package"]))


def load_residuals(path: Path) -> list[dict]:
    import tomllib

    residuals = tomllib.loads(path.read_text()).get("residual", [])
    for n, r in enumerate(residuals, 1):
        where = f"{path} residual #{n} ({r.get('vulnerability', '?')})"
        missing = [f for f in FIELDS if not str(r.get(f, "")).strip()]
        if missing:
            sys.exit(f"{where}: missing {', '.join(missing)}")
        if r["status"] not in STATUSES:
            sys.exit(f"{where}: status must be one of {', '.join(sorted(STATUSES))}")
        if r["status"] == "not_affected" and r.get("justification") not in JUSTIFICATIONS:
            sys.exit(f"{where}: not_affected needs justification, one of {', '.join(sorted(JUSTIFICATIONS))}")
    return residuals


def documented_keys(path: Path) -> tuple[set, str]:
    """Documented (vulnerability, package, version) or (vulnerability, purl) keys, and how they are matched."""
    if path.suffix == ".toml":
        return {(r["vulnerability"], r["package"], r["version"]) for r in load_residuals(path)}, "package"
    document = json.loads(path.read_text())
    keys = set()
    for statement in document.get("statements", []):
        for product in statement.get("products", []):
            for sub in product.get("subcomponents", []):
                keys.add((statement["vulnerability"]["name"], sub["@id"]))
    return keys, "purl"


def check(grype_json: Path, documented: Path) -> int:
    findings = reported(grype_json)
    keys, by = documented_keys(documented)
    undocumented = 0
    for f in findings:
        key = (f["vulnerability"], f["purl"]) if by == "purl" else (f["vulnerability"], f["package"], f["version"])
        state = "documented" if key in keys else "NOT DOCUMENTED"
        undocumented += key not in keys
        keys.discard(key)
        print(f"  {state:14} {f['vulnerability']:20} {f['severity']:8} {'KEV ' if f['kev'] else ''}"
              f"{f['package']} {f['version']} (fix: {f['fix']})")
    for key in sorted(keys):
        print(f"  stale          {' '.join(key)}: documented but no longer reported, remove it", file=sys.stderr)
    documented_count = len(findings) - undocumented
    print(f"reported {len(findings)}: {documented_count} documented residuals, {undocumented} not documented")
    if undocumented:
        print("fix them in the image, or document them in the image's residuals.toml", file=sys.stderr)
    return 1 if undocumented else 0


def vex(grype_json: Path, residuals_toml: Path, repository: str, digest: str) -> int:
    name = repository.rsplit("/", 1)[-1]
    product = f"pkg:oci/{name}@{quote(digest, safe='')}?repository_url={quote(repository, safe='/')}"
    residuals = {(r["vulnerability"], r["package"], r["version"]): r for r in load_residuals(residuals_toml)}
    statements = []
    for f in reported(grype_json):
        r = residuals.get((f["vulnerability"], f["package"], f["version"]))
        if r is None:
            continue
        statement = {
            "vulnerability": {"name": f["vulnerability"]},
            "products": [{"@id": product, "subcomponents": [{"@id": f["purl"]}]}],
            "status": r["status"],
            "status_notes": f"{r['why']} Review: {r['review']} (documented {r['added']})",
        }
        if r["status"] == "not_affected":
            statement["justification"] = r["justification"]
            statement["impact_statement"] = f"{r['applies_when']} How to check: {r['how_to_check']}"
        else:
            statement["action_statement"] = (f"Relevant only in this case: {r['applies_when']} "
                                             f"How to check: {r['how_to_check']}")
        statements.append(statement)
    document = {
        "@context": OPENVEX_CONTEXT,
        "@id": f"https://github.com/Hardenlab/hardened-images/vex/{name}/{digest}",
        "author": "Hardenlab hardened-images",
        "timestamp": datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "version": 1,
        "statements": statements,
    }
    print(json.dumps(document, indent=2))
    return 0


def main(argv: list[str]) -> int:
    if len(argv) == 3 and argv[0] == "check":
        return check(Path(argv[1]), Path(argv[2]))
    if len(argv) == 5 and argv[0] == "vex":
        return vex(Path(argv[1]), Path(argv[2]), argv[3], argv[4])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
