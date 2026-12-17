#!/bin/sh
# Smoke test. Usage: test.sh <image reference>
#  1. the agent prints its version;
#  2. given a hub public key, it starts listening and passes its own health check (the healthcheck of the official
#     compose example).
set -eu
IMAGE=$1
HELPER_IMAGE=${HELPER_IMAGE:-alpine:3.25}
name=beszel-agent-test-$$
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
docker run --rm "$IMAGE" --version
key=$(docker run --rm "$HELPER_IMAGE" sh -c 'apk add -q --no-cache openssh-keygen >/dev/null &&
  ssh-keygen -q -t ed25519 -N "" -f /tmp/k >/dev/null && cat /tmp/k.pub')
docker run -d --name "$name" -e KEY="$key" -e LISTEN=45876 "$IMAGE" >/dev/null
ok=""
for _ in $(seq 1 30); do
  if docker exec "$name" /agent health >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
[ -n "$ok" ] || { docker logs "$name" >&2; echo "agent not healthy" >&2; exit 1; }
echo "agent healthy"
