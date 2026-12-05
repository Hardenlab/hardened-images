#!/usr/bin/env bash
# Regenerates go.mod/go.sum: the versions Caddy picks, plus only the modules in raise-modules.txt.
# Usage: ./caddy/update-dependencies.sh [Caddy version, e.g. v2.11.9]
# Then put the same version in versions, build with ./scripts/build.sh caddy 2.11.9, commit.
set -euo pipefail
cd "$(dirname "$0")"
VERSION=${1:-$(sed -n 's#^\s*github.com/caddyserver/caddy/v2 \(v[0-9.]*\).*#\1#p' go.mod 2>/dev/null || true)}
VERSION=${VERSION:?give the Caddy version, e.g. v2.11.9}
MODULES=$(sed 's/#.*//' raise-modules.txt | xargs)
GO_IMAGE=$(sed -n 's/^ARG GO_IMAGE=//p' Dockerfile)
rm -f go.mod go.sum
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD":/src -w /src "$GO_IMAGE" sh -c "
  set -e
  go mod init hardened-images/caddy 2>/dev/null
  go get github.com/caddyserver/caddy/v2@$VERSION
  [ -z '$MODULES' ] || go get $MODULES
  go mod tidy
  CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o /tmp/caddy . && /tmp/caddy version
"
echo "now put ${VERSION#v} in versions (in place of the old one)"
