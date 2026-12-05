#!/usr/bin/env bash
# Scans an image and checks its reported vulnerabilities against the documented residuals (scripts/residuals.py):
# Syft lists the packages of the saved image, Grype matches them, every reported finding must be documented.
# Used by scripts/build.sh on a new image (residuals.toml) and by anyone re-checking a published one (its OpenVEX).
#
#   scripts/scan.sh <image reference> <residuals.toml | vex.json> [output dir]
#
# Versions in scripts/tools.env; Grype's database is kept in the Docker volume hardened-images-grype-db. With an
# output dir, the SBOM (sbom.json) and Grype's results (grype.json) are kept there.
set -euo pipefail
LAB=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tools.env
. "$LAB/scripts/tools.env"
REF=${1:?image reference}; DOCUMENTED=$(realpath "${2:?residuals.toml or vex.json}"); OUT=${3:-}
[ -f "$DOCUMENTED" ] || { echo "no file $DOCUMENTED" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
docker image inspect "$REF" >/dev/null 2>&1 || docker pull -q "$REF" >/dev/null
docker save "$REF" -o "$work/image.tar"

docker run --rm -q -e SYFT_CHECK_FOR_APP_UPDATE=false -v "$work:/work:ro" "$SYFT_IMAGE" \
  scan docker-archive:/work/image.tar -o syft-json -q > "$work/sbom.json"
rm "$work/image.tar"
# images whose /etc/os-release names the wrong distribution say the real one in this label (as the server-side scan);
# GRYPE_DISTRO sets it for an image without the label (report.sh, for the official image ours replaces)
distro=${GRYPE_DISTRO:-$(docker inspect --format '{{index .Config.Labels "org.hardenlab.grype-distro"}}' "$REF")}
if [ -n "$distro" ]; then
  docker run --rm -q -v "$work:/work" -v "$LAB/scripts/residuals.py:/in/residuals.py:ro" "$PYTHON_IMAGE" \
    python -I /in/residuals.py distro /work/sbom.json "$distro" >&2
fi
# images whose FFmpeg Syft can't recognise (builds from git) name its version in this label (as the server-side scan)
ffmpeg=$(docker inspect --format '{{index .Config.Labels "org.hardenlab.ffmpeg"}}' "$REF")
if [ -n "$ffmpeg" ]; then
  docker run --rm -q -v "$work:/work" -v "$LAB/scripts/residuals.py:/in/residuals.py:ro" "$PYTHON_IMAGE" \
    python -I /in/residuals.py ffmpeg /work/sbom.json "$ffmpeg" >&2
fi
docker run --rm -q -e GRYPE_CHECK_FOR_APP_UPDATE=false -e GRYPE_DB_CACHE_DIR=/grype-db \
  -v hardened-images-grype-db:/grype-db -v "$work:/work:ro" "$GRYPE_IMAGE" \
  sbom:/work/sbom.json -o json -q > "$work/grype.json"

if [ -n "$OUT" ]; then mkdir -p "$OUT" && cp "$work/sbom.json" "$work/grype.json" "$OUT/"; fi
documented=/in/documented.${DOCUMENTED##*.}       # the extension says toml or OpenVEX json
docker run --rm -q -v "$work/grype.json:/in/grype.json:ro" -v "$DOCUMENTED:$documented:ro" \
  -v "$LAB/scripts/residuals.py:/in/residuals.py:ro" "$PYTHON_IMAGE" \
  python -I /in/residuals.py check /in/grype.json "$documented"
