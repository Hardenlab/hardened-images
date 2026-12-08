#!/usr/bin/env bash
# Scans an image and checks its reported vulnerabilities against the documented residuals (scripts/residuals.py):
# Syft lists the packages of the saved image; sbom-enrich adds the native code no package manager recorded (libraries
# bundled in Python wheels or linked into other libraries, programs built from source); Grype matches them all; every
# reported finding must be documented. Used by scripts/build.sh on a new image (residuals.toml) and by anyone
# re-checking a published one (its OpenVEX).
#
#   scripts/scan.sh <image reference> <residuals.toml | vex.json> [output dir]
#
# Versions in scripts/tools.env. Grype's database is kept in the Docker volume hardened-images-grype-db, sbom-enrich's
# online answers (debuginfod, Debian's indexes and security tracker) in hardened-images-cache. With an output dir, the
# SBOM (sbom.json), Grype's results (grype.json), the false positives found automatically (fixed-elsewhere.json) and
# the coverage of the image's native files (coverage.json) are kept there.
#
# To ask the libraries for their versions, the image is run once with its own Python in a container that can't do
# harm: no network, an unprivileged user, a read-only file system, limited memory, removed afterwards. SELF_REPORT=0
# skips it (images without python3 skip it anyway).
set -euo pipefail
LAB=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tools.env
. "$LAB/scripts/tools.env"
REF=${1:?image reference}; DOCUMENTED=$(realpath "${2:?residuals.toml or vex.json}"); OUT=${3:-}
[ -f "$DOCUMENTED" ] || { echo "no file $DOCUMENTED" >&2; exit 1; }

work=$(mktemp -d)
cid=""
trap 'rm -rf "$work"; [ -z "$cid" ] || docker rm -f "$cid" >/dev/null 2>&1 || true' EXIT
docker image inspect "$REF" >/dev/null 2>&1 || docker pull -q "$REF" >/dev/null
docker save "$REF" -o "$work/image.tar"

docker run --rm -q -e SYFT_CHECK_FOR_APP_UPDATE=false -v "$work:/work:ro" "$SYFT_IMAGE" \
  scan docker-archive:/work/image.tar -o syft-json -q > "$work/sbom.json"
rm "$work/image.tar"

grype=(docker run --rm -q -e GRYPE_CHECK_FOR_APP_UPDATE=false -e GRYPE_DB_CACHE_DIR=/grype-db
       -v hardened-images-grype-db:/grype-db -v "$work:/work:ro" "$GRYPE_IMAGE")
"${grype[@]}" db update -q >&2   # sbom-enrich reads NVD's product names from the same database

# sbom-enrich, the release pinned in tools.env (a pure-Python wheel, used as it is)
curl -fsSL --proto '=https' -o "$work/sbom_enrich.whl" "$SBOM_ENRICH_URL"
echo "$SBOM_ENRICH_SHA256  $work/sbom_enrich.whl" | sha256sum -c --quiet - \
  || { echo "sbom-enrich wheel: checksum mismatch" >&2; exit 1; }
enrich=(docker run --rm -i -v "$work:/work" -v hardened-images-grype-db:/grype-db:ro -v hardened-images-cache:/cache
        "$PYTHON_IMAGE" python -I -c
        'import sys; sys.path.insert(0, "/work/sbom_enrich.whl"); from sbom_enrich.__main__ import main; sys.exit(main())')

self_report=()
if [ "${SELF_REPORT:-1}" != 0 ]; then
  if "${enrich[@]}" probe | docker run --rm -i --network none --user 65534:65534 --read-only --tmpfs /tmp \
       -e HOME=/tmp --memory 4g --entrypoint python3 "$REF" -I - > "$work/self-report.json" 2>"$work/self-report.err"; then
    self_report=(--self-report /work/self-report.json)
  else
    echo "self-report skipped: $(tail -1 "$work/self-report.err")" >&2
  fi
fi

# images whose /etc/os-release names the wrong distribution say the real one in this label (as the server-side scan);
# GRYPE_DISTRO sets it for an image without the label (report.sh, for the official image ours replaces)
distro=${GRYPE_DISTRO:-$(docker inspect --format '{{index .Config.Labels "org.hardenlab.grype-distro"}}' "$REF")}
# images whose FFmpeg nothing else recognises (builds from git) name its version in this label
ffmpeg=$(docker inspect --format '{{index .Config.Labels "org.hardenlab.ffmpeg"}}' "$REF")
args=(enrich /work/sbom.json - --coverage /work/coverage.json --grype-db /grype-db/6/vulnerability.db
      --online --cache-dir /cache "${self_report[@]}")
[ -z "$distro" ] || args+=(--distro "$distro")
[ -z "$ffmpeg" ] || args+=(--add "ffmpeg=$ffmpeg")
cid=$(docker create --entrypoint /nonexistent "$REF")
docker export "$cid" | "${enrich[@]}" "${args[@]}" >&2
docker rm "$cid" >/dev/null; cid=""

"${grype[@]}" sbom:/work/sbom.json -o json -q > "$work/grype.json"
"${enrich[@]}" fixed-elsewhere /work/grype.json --cache-dir /cache > "$work/fixed-elsewhere.json"

if [ -n "$OUT" ]; then
  mkdir -p "$OUT" && cp "$work"/{sbom,grype,fixed-elsewhere,coverage}.json "$OUT/"
fi
documented=/in/documented.${DOCUMENTED##*.}       # the extension says toml or OpenVEX json
docker run --rm -q -v "$work:/in/scan:ro" -v "$DOCUMENTED:$documented:ro" \
  -v "$LAB/scripts/residuals.py:/in/residuals.py:ro" "$PYTHON_IMAGE" \
  python -I /in/residuals.py check /in/scan/grype.json "$documented"
