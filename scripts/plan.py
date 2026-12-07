"""Which images the workflow builds, as a JSON matrix on stdout: one entry per architecture,
[{"name": ..., "version": ..., "arch": "amd64", "runner": "ubuntu-24.04"}, ...].

An image is a folder images/<name>/; its `versions` file lists the upstream versions to publish, one per line, and
scripts/platforms.toml the architectures (amd64 only when not listed).

  plan.py all              every version of every image
  plan.py <name>           every version of one image
  plan.py --changed BEFORE only what a push changed: the versions added to a `versions` file, and every version of
                           an image whose other files changed. Shared files (scripts, the workflow) rebuild nothing
                           by themselves: run the workflow by hand for that. Documentation (*.md, notes.toml)
                           rebuilds nothing either.
"""

import json
import subprocess  # nosec B404 # git only
import sys
import tomllib
from pathlib import Path

IMAGES = Path("images")
PLATFORMS = Path("scripts/platforms.toml")
#: GitHub's hosted runner for each architecture (native: no emulation, the smoke test runs the real thing).
RUNNERS = {"amd64": "ubuntu-24.04", "arm64": "ubuntu-24.04-arm"}


def arches(name: str) -> list[str]:
    listed = tomllib.loads(PLATFORMS.read_text()).get(name, ["amd64"])
    unknown = set(listed) - RUNNERS.keys()
    if unknown:
        sys.exit(f"{PLATFORMS}: {name}: no runner for {', '.join(sorted(unknown))}")
    return listed


def is_documentation(file: str) -> bool:
    return file.endswith(".md") or file == "notes.toml"


def versions(name: str, ref: str | None = None) -> list[str]:
    path = IMAGES / name / "versions"
    if ref is None:
        text = path.read_text() if path.exists() else ""
    else:
        shown = subprocess.run(["git", "show", f"{ref}:{path}"], capture_output=True, text=True, check=False)
        text = shown.stdout if shown.returncode == 0 else ""
    return [line.strip() for line in text.splitlines() if line.strip() and not line.startswith("#")]


def names() -> list[str]:
    return sorted(p.parent.name for p in IMAGES.glob("*/Dockerfile"))


def changed(before: str) -> list[tuple[str, str]]:
    if set(before) == {"0"}:  # first push of the branch
        return [(n, v) for n in names() for v in versions(n)]
    diff = subprocess.run(["git", "diff", "--name-only", before, "HEAD"], capture_output=True, text=True, check=True)
    touched: dict[str, set[str]] = {}
    for path in diff.stdout.split():
        parts = path.split("/")
        if len(parts) >= 3 and parts[0] == IMAGES.name:
            file = "/".join(parts[2:])
            if not is_documentation(file):
                touched.setdefault(parts[1], set()).add(file)
    chosen = []
    for name in names():
        files = touched.get(name, set())
        if files - {"versions"}:
            chosen += [(name, v) for v in versions(name)]
        elif files:
            old = set(versions(name, before))
            chosen += [(name, v) for v in versions(name) if v not in old]
    return chosen


def main(args: list[str]) -> None:
    if args[:1] == ["--changed"]:
        chosen = changed(args[1])
    elif args == ["all"]:
        chosen = [(n, v) for n in names() for v in versions(n)]
    elif args[0] in names():
        chosen = [(args[0], v) for v in versions(args[0])]
    else:
        sys.exit(f"no image {args[0]} (images/{args[0]}/Dockerfile)")
    print(json.dumps([
        {"name": n, "version": v, "arch": a, "runner": RUNNERS[a]} for n, v in chosen for a in arches(n)
    ]))


if __name__ == "__main__":
    main(sys.argv[1:])
