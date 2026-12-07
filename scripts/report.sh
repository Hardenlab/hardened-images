#!/usr/bin/env bash
# Writes images/<name>/VULNERABILITIES.md: every known vulnerability, at any severity, of the published images of
# <name> (one section per version in its `versions` file, the build the moving tag points to), next to the official
# image each one replaces. Residuals come from residuals.toml, notes on the other findings from notes.toml.
#
#   scripts/report.sh <name>          e.g. scripts/report.sh postgres
#
# Run it after the workflow has published a new build, and commit the file: neither the report nor notes.toml
# trigger a build.
set -euo pipefail
LAB=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tools.env
. "$LAB/scripts/tools.env"
NAME=${1:?image name}; DIR=$LAB/images/$NAME
[ -f "$DIR/versions" ] || { echo "no image $NAME" >&2; exit 1; }
REPO=ghcr.io/hardenlab/$NAME

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
dirs=()
for version in $(grep -v '^#' "$DIR/versions"); do
  digest=$(docker buildx imagetools inspect "$REPO:$version" | sed -n 's/^Digest:\s*\(sha256:[0-9a-f]\{64\}\)\s*$/\1/p')
  [ -n "$digest" ] || { echo "$REPO:$version is not published" >&2; exit 1; }
  ref=$REPO@$digest
  out=$work/$version
  echo "== $NAME $version ($ref)" >&2
  # the scan fails when a reported finding is not documented: the report shows it, so go on
  "$LAB/scripts/scan.sh" "$ref" "$DIR/residuals.toml" "$out" >/dev/null || true
  [ -f "$out/grype.json" ] || { echo "scan of $ref failed" >&2; exit 1; }
  label() { docker inspect --format "{{index .Config.Labels \"$1\"}}" "$ref"; }
  tag=$(label org.opencontainers.image.version); base=$(label org.opencontainers.image.base.name)
  if [ -n "$base" ]; then
    echo "== official $base" >&2
    docker pull -q "$base" >/dev/null
    # scanned with our image's distribution label, if any, so the two are matched against the same data; an image on
    # another distribution than the official one names the official one's in org.hardenlab.base-grype-distro
    base_distro=$(label org.hardenlab.base-grype-distro)
    GRYPE_DISTRO=${base_distro:-$(label org.hardenlab.grype-distro)} \
      "$LAB/scripts/scan.sh" "$base" "$DIR/residuals.toml" "$out/base" >/dev/null 2>&1 || true
  fi
  printf '{"version": "%s", "image": "%s", "digest": "%s", "base": "%s", "date": "%s", "syft": "%s"}\n' \
    "$version" "$REPO:${tag:-$version}" "$digest" "$base" "$(date -u +%F)" "${SYFT_IMAGE##*:v}" > "$out/meta.json"
  dirs+=("/work/$version")
done

[ -f "$DIR/notes.toml" ] || { echo "no $DIR/notes.toml (it may hold only comments)" >&2; exit 1; }
docker run --rm -q -v "$work:/work:ro" -v "$DIR:/image:ro" -v "$LAB/scripts/residuals.py:/residuals.py:ro" \
  "$PYTHON_IMAGE" python -I /residuals.py report "$NAME" /image/residuals.toml /image/notes.toml "${dirs[@]}" \
  > "$DIR/VULNERABILITIES.md.new"
mv "$DIR/VULNERABILITIES.md.new" "$DIR/VULNERABILITIES.md"
echo "written $DIR/VULNERABILITIES.md" >&2
