#!/usr/bin/env bash
# Builds one version of an image in images/, scans it with Grype and runs its smoke test: the same steps locally
# and in the workflow, so a green local build means a green CI build (barring a newer Grype database).
#
#   scripts/build.sh <name> <version> [image reference]     e.g. scripts/build.sh postgres 18.7
#
# An image is a folder images/<name>/ with a Dockerfile (taking the build argument VERSION), a `versions` file (one
# upstream version per line) and an executable test.sh <image reference>.
# The reference defaults to local/<name>:<version>. Environment:
#   NO_CACHE=1      build without the layer cache (the workflow always does: fresh Alpine packages)
#   EXTRA_LABELS    more --label arguments (the workflow adds source, revision, created...)
# Grype fails the build on high/critical vulnerabilities that already have a fix (grype.yaml for exceptions); its
# database is kept in the Docker volume hardened-images-grype-db.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=${1:?image name}; VERSION=${2:?upstream version}; REF=${3:-local/$NAME:$VERSION}
DIR=images/$NAME
GRYPE_IMAGE=anchore/grype:v0.122.1

[ -f "$DIR/Dockerfile" ] || { echo "no image $NAME (images/$NAME/Dockerfile)" >&2; exit 1; }
grep -qx "$VERSION" "$DIR/versions" || { echo "$VERSION is not in $DIR/versions" >&2; exit 1; }

echo "== build $REF"
# shellcheck disable=SC2086 # EXTRA_LABELS is a list of arguments
docker build --pull ${NO_CACHE:+--no-cache} --build-arg "VERSION=$VERSION" ${EXTRA_LABELS:-} -t "$REF" "$DIR"

echo "== grype $REF"
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD/grype.yaml:/grype.yaml:ro" \
  -v hardened-images-grype-db:/grype-db -e GRYPE_DB_CACHE_DIR=/grype-db "$GRYPE_IMAGE" "$REF" \
  --config /grype.yaml --only-fixed --fail-on high --output table

echo "== smoke test $REF"
"$DIR/test.sh" "$REF"
echo "== ok $REF"
