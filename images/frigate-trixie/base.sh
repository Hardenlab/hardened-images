#!/usr/bin/env bash
# Builds Frigate <version> from source on Debian 13: Frigate's own Dockerfile (target `frigate`), with the patches in
# patches/frigate/ applied in order. scripts/build.sh runs it before the Dockerfile of this folder, which starts from
# the result. Prints the reference of the built image on its last line; everything else goes to stderr.
#
#   base.sh <version>
#
# Each version is pinned to the commit of its tag: a moved tag stops the build instead of building other sources.
set -euo pipefail
VERSION=${1:?Frigate version}
DIR=$(cd "$(dirname "$0")" && pwd)
case "$VERSION" in
  0.18.4) COMMIT=e0780014718b952771387a121e2efa1d3b6638d4 ;;
  *) echo "no pinned commit for Frigate $VERSION in $0" >&2; exit 1 ;;
esac
REF=local/frigate-trixie-base:$VERSION

src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT
{
  git clone --quiet --depth 1 --branch "v$VERSION" https://github.com/blakeblackshear/frigate "$src"
  got=$(git -C "$src" rev-parse HEAD)
  [ "$got" = "$COMMIT" ] || { echo "tag v$VERSION is $got, expected $COMMIT" >&2; exit 1; }
  for p in "$DIR"/patches/frigate/*.patch; do
    git -C "$src" apply --whitespace=nowarn "$p"
    echo "applied $(basename "$p")"
  done
  # what Frigate's `make version` writes: the API reports <version>-<commit>
  echo "VERSION = \"$VERSION-${COMMIT:0:7}\"" > "$src/frigate/version.py"
  echo "VITE_GIT_COMMIT_HASH=${COMMIT:0:7}" > "$src/web/.env"
  # shellcheck disable=SC2086 # NO_CACHE as in scripts/build.sh
  docker build --pull ${NO_CACHE:+--no-cache} --target frigate --file "$src/docker/main/Dockerfile" -t "$REF" "$src"
  # without a cache (the workflow), drop the build's intermediate stages: a runner has little disk left
  if [ -n "${NO_CACHE:-}" ]; then docker builder prune -af >/dev/null; fi
} >&2
echo "$REF"
