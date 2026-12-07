#!/usr/bin/env bash
# Builds one version of an image in images/, scans it (scripts/scan.sh) and runs its smoke test: the same steps
# locally and in the workflow, so a green local build means a green CI build (barring a newer Grype database).
#
#   scripts/build.sh <name> <version> [image reference]     e.g. scripts/build.sh postgres 18.7
#
# An image is a folder images/<name>/ with a Dockerfile (taking the build argument VERSION), a `versions` file (one
# upstream version per line), a residuals.toml (documented vulnerabilities that can't be fixed yet, often empty) and
# an executable test.sh <image reference>.
# An image built from its upstream's sources has an executable base.sh <version> as well: it builds the upstream image
# and prints its reference, passed to the Dockerfile as the build argument BASE_IMAGE.
# The reference defaults to local/<name>:<version>. Environment:
#   NO_CACHE=1      build without the layer cache (the workflow always does: fresh Alpine packages)
#   EXTRA_LABELS    more --label arguments (the workflow adds source, revision, created...)
#   SCAN_OUT        keep the SBOM and Grype's results in this folder (the workflow makes the OpenVEX from them)
# The scan fails the build on any reported vulnerability (KEV at any severity, high/critical with a fix) that is
# neither fixed nor documented in residuals.toml.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=${1:?image name}; VERSION=${2:?upstream version}; REF=${3:-local/$NAME:$VERSION}
DIR=images/$NAME

[ -f "$DIR/Dockerfile" ] || { echo "no image $NAME (images/$NAME/Dockerfile)" >&2; exit 1; }
[ -f "$DIR/residuals.toml" ] || { echo "no $DIR/residuals.toml (it may hold only comments)" >&2; exit 1; }
grep -qx "$VERSION" "$DIR/versions" || { echo "$VERSION is not in $DIR/versions" >&2; exit 1; }

pull=(--pull); base=()
if [ -x "$DIR/base.sh" ]; then
  echo "== base $NAME $VERSION (from source)"
  ref=$("$DIR/base.sh" "$VERSION" | tail -1)
  base=(--build-arg "BASE_IMAGE=$ref")
  # --pull would look for the local base in a registry: pull the Dockerfile's other images (ARG *_IMAGE=) instead
  pull=()
  sed -n 's/^ARG [A-Z_]*_IMAGE=\(.\+\)$/\1/p' "$DIR/Dockerfile" | xargs -r -n1 docker pull -q >/dev/null
fi

echo "== build $REF"
# shellcheck disable=SC2086 # EXTRA_LABELS is a list of arguments
docker build "${pull[@]}" ${NO_CACHE:+--no-cache} --build-arg "VERSION=$VERSION" "${base[@]}" ${EXTRA_LABELS:-} \
  -t "$REF" "$DIR"

echo "== scan $REF"
scripts/scan.sh "$REF" "$DIR/residuals.toml" ${SCAN_OUT:+"$SCAN_OUT"}

echo "== smoke test $REF"
"$DIR/test.sh" "$REF"
echo "== ok $REF"
