#!/usr/bin/env python3
"""Reported vulnerabilities of an image, checked against the documented residuals; OpenVEX for the published image.

Reported: every known exploited vulnerability (CISA KEV) at any severity, plus every high or critical one whose
package already has a fix. Each reported finding must be fixed in the image or documented as a residual, in the
image's residuals.toml (at build time) or in its published OpenVEX document (when re-checking a published image).
residuals.toml also declares false positives ([[false_positive]]): findings at any severity, reported or not, that
don't apply to the package at all (a wrong match by the scanner or its data). They go into the OpenVEX document as
not_affected too, so a scan that applies it no longer shows them.

    residuals.py check <grype.json> <residuals.toml | vex.json>
        exit 1 if a reported finding is not documented
    residuals.py vex <grype.json> <residuals.toml> <repository> <digest>
        prints the OpenVEX document of the documented residuals found in this scan
    residuals.py distro <sbom.json> <distro, e.g. debian:12>
        rewrites the SBOM's distribution, for images whose /etc/os-release is wrong (label org.hardenlab.grype-distro)
    residuals.py ffmpeg <sbom.json> <FFmpeg version, e.g. n9.1-10-g918444b930>
        adds FFmpeg to the SBOM, for images whose FFmpeg Syft can't recognise (label org.hardenlab.ffmpeg)
    residuals.py report <name> <residuals.toml> <notes.toml> <scan dir>...
        prints images/<name>/VULNERABILITIES.md: every finding at any severity, one section per scan dir
        (made by scripts/report.sh: grype.json, base/grype.json, meta.json)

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
SEVERITY_ORDER = ("Critical", "High", "Medium", "Low", "Negligible", "Unknown")
FIELDS = ("vulnerability", "package", "version", "status", "why", "applies_when", "how_to_check", "review", "added")
FALSE_POSITIVE_FIELDS = ("packages", "version", "justification", "why", "added")
OPENVEX_CONTEXT = "https://openvex.dev/ns/v0.2.0"


def matches(grype_json: Path) -> dict[tuple, str]:
    """Every finding at any severity: (vulnerability, package, version) -> purl."""
    return {(m["vulnerability"]["id"], m["artifact"]["name"], m["artifact"]["version"]): m["artifact"].get("purl", "")
            for m in json.loads(grype_json.read_text())["matches"]}


def load_false_positives(path: Path) -> list[dict]:
    """[[false_positive]] entries of residuals.toml: vulnerability or vulnerabilities, packages, version (exact, or
    "*" when the mistake doesn't depend on it, e.g. advisory data without a version range), justification, why."""
    import tomllib

    if not path.exists() or path.suffix != ".toml":
        return []
    entries = []
    for n, entry in enumerate(tomllib.loads(path.read_text()).get("false_positive", []), 1):
        where = f"{path} false_positive #{n}"
        vulns = entry.get("vulnerabilities") or ([entry["vulnerability"]] if entry.get("vulnerability") else [])
        missing = [f for f in FALSE_POSITIVE_FIELDS if not entry.get(f)] + ([] if vulns else ["vulnerability"])
        if missing:
            sys.exit(f"{where}: missing {', '.join(missing)}")
        if entry["justification"] not in JUSTIFICATIONS:
            sys.exit(f"{where}: justification must be one of {', '.join(sorted(JUSTIFICATIONS))}")
        entries.append({"vulns": set(vulns), "packages": set(entry["packages"]), "version": str(entry["version"]),
                        "justification": entry["justification"], "why": " ".join(entry["why"].split()),
                        "added": entry["added"], "label": f"{','.join(sorted(vulns))} {entry['version']}"})
    return entries


def false_positive(entries: list[dict], vulnerability: str, package: str, version: str) -> dict | None:
    return next((e for e in entries if vulnerability in e["vulns"] and package in e["packages"]
                 and e["version"] in ("*", version)), None)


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

    residuals = []
    for n, entry in enumerate(tomllib.loads(path.read_text()).get("residual", []), 1):
        # one entry may list several ids of the same package version, with the same text: one residual each
        ids = entry.get("vulnerabilities")
        if ids is not None and ("vulnerability" in entry or not isinstance(ids, list) or not ids):
            sys.exit(f"{path} residual #{n}: give either vulnerability or a non-empty vulnerabilities list")
        group = {k: v for k, v in entry.items() if k != "vulnerabilities"}
        residuals += [dict(group, vulnerability=i) for i in ids] if ids else [group]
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
    false_positives = load_false_positives(documented)
    found = matches(grype_json)
    undocumented = 0
    for f in findings:
        key = (f["vulnerability"], f["purl"]) if by == "purl" else (f["vulnerability"], f["package"], f["version"])
        fp = false_positive(false_positives, f["vulnerability"], f["package"], f["version"])
        state = "documented" if key in keys else "false positive" if fp else "NOT DOCUMENTED"
        undocumented += state == "NOT DOCUMENTED"
        keys.discard(key)
        print(f"  {state:14} {f['vulnerability']:20} {f['severity']:8} {'KEV ' if f['kev'] else ''}"
              f"{f['package']} {f['version']} (fix: {f['fix']})")
    if by == "purl":
        # a published OpenVEX also holds the false positives, found at any severity
        keys -= {(v, purl) for (v, _, _), purl in found.items()}
    for key in sorted(keys):
        print(f"  stale          {' '.join(key)}: documented but no longer reported, remove it", file=sys.stderr)
    for e in false_positives:
        if not any(false_positive([e], *k) for k in found):
            print(f"  stale          false positive {e['label']}: no longer found, remove it", file=sys.stderr)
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
    false_positives = load_false_positives(residuals_toml)
    declared = set()
    for (vulnerability, package, version), purl in sorted(matches(grype_json).items()):
        e = false_positive(false_positives, vulnerability, package, version)
        if e is None or (vulnerability, purl) in declared:
            continue
        declared.add((vulnerability, purl))
        statements.append({
            "vulnerability": {"name": vulnerability},
            "products": [{"@id": product, "subcomponents": [{"@id": purl}]}],
            "status": "not_affected",
            "justification": e["justification"],
            "impact_statement": f"False positive: {e['why']}",
            "status_notes": f"False positive (documented {e['added']})",
        })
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


def all_findings(grype_json: Path) -> list[dict]:
    """Every finding at any severity, one per (vulnerability, package, version), most severe first."""
    found = {}
    for match in json.loads(grype_json.read_text())["matches"]:
        vuln, artifact = match["vulnerability"], match["artifact"]
        fix = vuln.get("fix", {})
        severity = vuln.get("severity") if vuln.get("severity") in SEVERITY_ORDER else "Unknown"
        found.setdefault((vuln["id"], artifact["name"], artifact["version"]), {
            "vulnerability": vuln["id"], "package": artifact["name"], "version": artifact["version"],
            "severity": severity, "kev": bool(vuln.get("knownExploited")), "url": vuln.get("dataSource", ""),
            "fixed": fix.get("state") == "fixed",
            "source": next((u["name"] for u in artifact.get("upstreams") or [] if u.get("name")), artifact["name"]),
            "fix": ", ".join(fix.get("versions", [])) if fix.get("state") == "fixed"
            else {"not-fixed": "none", "wont-fix": "won't fix"}.get(fix.get("state"), "none known"),
        })
    return sorted(found.values(), key=lambda f: (SEVERITY_ORDER.index(f["severity"]), f["vulnerability"], f["package"]))


def is_reported(f: dict) -> bool:
    return f["kev"] or (f["severity"] in REPORTED_SEVERITIES and f["fixed"])


def load_notes(path: Path) -> list[dict]:
    """Notes from notes.toml. Each note covers one version of one or more packages (package or packages) and one
    or more vulnerabilities (vulnerability or vulnerabilities; "*" for all of them)."""
    import tomllib

    if not path.exists():
        return []
    notes = []
    for n, note in enumerate(tomllib.loads(path.read_text()).get("note", []), 1):
        vulns = note.get("vulnerabilities") or ([note["vulnerability"]] if note.get("vulnerability") else [])
        packages = note.get("packages") or ([note["package"]] if note.get("package") else [])
        if not (vulns and packages and str(note.get("version", "")).strip() and str(note.get("note", "")).strip()):
            sys.exit(f"{path} note #{n}: needs vulnerability(ies), package(s), version and note")
        notes.append({"vulns": set(vulns), "packages": set(packages), "version": note["version"],
                      "text": note["note"], "label": f"{','.join(sorted(vulns))} {','.join(sorted(packages))} "
                                                   f"{note['version']}"})
    return notes


def load_limits(path: Path) -> str:
    """The image's limits (top-level `limits` in notes.toml): what is left that this lab can't fix, and why."""
    import tomllib

    return tomllib.loads(path.read_text()).get("limits", "").strip() if path.exists() else ""


def notes_for(notes: list[dict], f: dict) -> list[dict]:
    return [n for n in notes if f["package"] in n["packages"] and f["version"] == n["version"]
            and ("*" in n["vulns"] or f["vulnerability"] in n["vulns"])]


def grouped(findings: list[dict]) -> list[list[dict]]:
    """Findings grouped by (vulnerability, source package, version): one source package often ships several binary
    packages (Alpine's ffmpeg: ffmpeg-libavcodec, ffmpeg-libavformat...; Debian's curl: curl, libcurl4), and Grype
    reports the same vulnerability once for each. The report counts and lists each group once."""
    groups: dict[tuple, list[dict]] = {}
    for f in findings:
        groups.setdefault((f["vulnerability"], f["source"], f["version"]), []).append(f)
    return sorted(groups.values(), key=lambda g: (min(SEVERITY_ORDER.index(f["severity"]) for f in g),
                                                  g[0]["vulnerability"], g[0]["source"]))


def severity(group: list[dict]) -> str:
    return min((f["severity"] for f in group), key=SEVERITY_ORDER.index)


def counts(findings: list[dict]) -> str:
    groups = grouped(findings)
    cells = [str(sum(severity(g) == s for g in groups)) for s in SEVERITY_ORDER]
    return " | ".join(cells + [str(sum(any(is_reported(f) for f in g) for g in groups))])


def cell(text: str) -> str:
    return " ".join(text.split()).replace("|", "\\|")


def report(name: str, residuals_toml: Path, notes_toml: Path, scan_dirs: list[Path]) -> int:
    residuals = {(r["vulnerability"], r["package"], r["version"]): r for r in load_residuals(residuals_toml)}
    false_positives = load_false_positives(residuals_toml)
    notes = load_notes(notes_toml)
    used: set[int] = set()
    first = json.loads((scan_dirs[0] / "grype.json").read_text())["descriptor"]
    built = first.get("db", {}).get("status", {}).get("built", "")[:10]
    meta0 = json.loads((scan_dirs[0] / "meta.json").read_text())
    out = [
        f"# {name}: vulnerabilities",
        "",
        f"Every known vulnerability of the published `{name}` images, at any severity, generated by "
        f"`scripts/report.sh {name}` on {meta0['date']} (Syft {meta0['syft']}, Grype {first['version']}, "
        f"vulnerability database of {built}). Regenerated when the image is worked on: newer vulnerabilities may "
        "exist, re-check with `scripts/scan.sh` (see the README).",
        "",
        "**Reported** findings (known exploited at any severity, or high/critical with a fix) are fixed or "
        "documented as residuals (`residuals.toml`, published with the image as signed OpenVEX). The others are "
        "listed for completeness; notes on them come from `notes.toml`. False positives (findings that don't apply "
        "to the package at all) are declared in `residuals.toml` and published in the same OpenVEX as not affected.",
        "",
        "Counts and rows are per vulnerability and source package: Grype reports a vulnerability once for every "
        "binary package built from the same source (e.g. `curl` and `libcurl4`), here they are one row.",
    ]
    limits = load_limits(notes_toml)
    if limits:
        out += ["", "## Limits", "", limits]
    for scan_dir in scan_dirs:
        meta = json.loads((scan_dir / "meta.json").read_text())
        findings = all_findings(scan_dir / "grype.json")
        base = all_findings(scan_dir / "base" / "grype.json") if (scan_dir / "base" / "grype.json").exists() else None
        out += ["", f"## {meta['version']}: `{meta['image']}`", "", f"Digest `{meta['digest']}`.", ""]
        def real(fs: list[dict]) -> list[dict]:
            return [f for f in fs if not false_positive(false_positives, f["vulnerability"], f["package"], f["version"])]

        out += ["| | " + " | ".join(SEVERITY_ORDER) + " | Reported |", "|---|" + "---|" * (len(SEVERITY_ORDER) + 1)]
        if base is not None:
            out.append(f"| official `{meta['base']}` | {counts(real(base))} |")
        out.append(f"| **this image** | {counts(real(findings))} |")
        dropped = len(grouped(findings)) - len(grouped(real(findings)))
        if dropped:
            out += ["", f"Counts leave out the {dropped} false positives declared in `residuals.toml` (in both rows: "
                        "the official image has the same packages); they are listed below, marked."]
        out.append("")
        if not findings:
            out.append("No known vulnerabilities.")
            continue
        out += ["| Severity | Vulnerability | Packages | Version | Fix | Status and notes |", "|---|---|---|---|---|---|"]
        for g in grouped(findings):
            f = g[0]
            status = []
            fp = next((e for m in g if (e := false_positive(false_positives, m["vulnerability"], m["package"],
                                                             m["version"]))), None)
            if fp:
                status.append(f"**False positive** (not affected in the image's OpenVEX). {fp['why']}")
            for member in g:
                if not is_reported(member) or fp:
                    continue
                r = residuals.get((member["vulnerability"], member["package"], member["version"]))
                if r is None:
                    text = (f"**Reported, not documented** (`{member['package']}`): rebuild, or document it in "
                            "`residuals.toml`.")
                else:
                    text = (f"**Residual, {r['status'].replace('_', ' ')}.** {r['why']} When it matters: "
                            f"{r['applies_when']} How to check: {r['how_to_check']} Review: {r['review']}")
                if text not in status:
                    status.append(text)
            for member in g:
                for note in notes_for(notes, member):
                    used.add(id(note))
                    if note["text"] not in status:
                        status.append(note["text"])
            kev = any(m["kev"] for m in g)
            fixes = ", ".join(dict.fromkeys(m["fix"] for m in g))
            packages = ", ".join(f"`{m['package']}`" for m in sorted(g, key=lambda m: m["package"]))
            vuln = f"[{f['vulnerability']}]({f['url']})" if f["url"].startswith("https://") else f["vulnerability"]
            out.append(f"| {severity(g)}{' (KEV)' if kev else ''} | {vuln} | {packages} | "
                       f"{f['version']} | {cell(fixes)} | {cell(' '.join(status))} |")
    for note in notes:
        if id(note) not in used:
            print(f"stale note {note['label']}: no longer found, remove it from {notes_toml}", file=sys.stderr)
    print("\n".join(out))
    return 0


#: Codenames for the distributions an image may declare in org.hardenlab.grype-distro.
CODENAMES = {"debian:11": "bullseye", "debian:12": "bookworm", "debian:13": "trixie"}


def set_distro(sbom_json: Path, distro: str) -> int:
    """Grype matches packages against the data of the SBOM's distribution: set the real one."""
    if distro not in CODENAMES:
        sys.exit(f"unknown distro {distro!r}: one of {', '.join(CODENAMES)}")
    name, _, version = distro.partition(":")
    codename = CODENAMES[distro]
    data = json.loads(sbom_json.read_text())
    data["distro"] = {**data.get("distro", {}), "id": name, "versionID": version, "versionCodename": codename,
                      "version": f"{version} ({codename})", "prettyName": f"{name} {version} (from label)"}
    sbom_json.write_text(json.dumps(data))
    print(f"distribution set to {distro} (label org.hardenlab.grype-distro)")
    return 0


def add_ffmpeg(sbom_json: Path, label: str) -> int:
    """Syft recognises FFmpeg by "FFmpeg version X.Y[.Z]", what release builds say. Builds from git (BtbN's, which
    Frigate uses) say "FFmpeg version nX.Y-<commits>-g<hash>" and are missed. The label names the version: add FFmpeg
    as Syft's own classifier would (same purl and CPE), with the release the build comes from."""
    import re

    found = re.fullmatch(r"n?(\d+\.\d+(?:\.\d+)?)(?:-.*)?", label)
    if not found:
        sys.exit(f"FFmpeg version {label!r} not understood (expected e.g. n9.1-10-g918444b930 or 9.1)")
    version = found.group(1)
    data = json.loads(sbom_json.read_text())
    if any(a.get("name") == "ffmpeg" and a.get("version") == version for a in data.get("artifacts", [])):
        print(f"FFmpeg {version} already in the SBOM")
        return 0
    where = {"path": "/", "accessPath": f"label org.hardenlab.ffmpeg={label}", "annotations": {"evidence": "primary"}}
    data.setdefault("artifacts", []).append({
        "id": f"hardenlab-ffmpeg-{version}", "name": "ffmpeg", "version": version, "type": "binary",
        "foundBy": "org.hardenlab.ffmpeg label", "locations": [where], "licenses": [], "language": "",
        "cpes": [{"cpe": f"cpe:2.3:a:ffmpeg:ffmpeg:{version}:*:*:*:*:*:*:*", "source": "nvd-cpe-dictionary"}],
        "purl": f"pkg:generic/ffmpeg@{version}",
    })
    sbom_json.write_text(json.dumps(data))
    print(f"FFmpeg {version} added to the SBOM (label org.hardenlab.ffmpeg={label})")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) == 3 and argv[0] == "check":
        return check(Path(argv[1]), Path(argv[2]))
    if len(argv) == 5 and argv[0] == "vex":
        return vex(Path(argv[1]), Path(argv[2]), argv[3], argv[4])
    if len(argv) == 3 and argv[0] == "distro":
        return set_distro(Path(argv[1]), argv[2])
    if len(argv) == 3 and argv[0] == "ffmpeg":
        return add_ffmpeg(Path(argv[1]), argv[2])
    if len(argv) >= 5 and argv[0] == "report":
        return report(argv[1], Path(argv[2]), Path(argv[3]), [Path(a) for a in argv[4:]])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
