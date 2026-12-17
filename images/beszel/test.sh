#!/bin/sh
# Smoke test. Usage: test.sh <image reference>
#  1. the hub starts with an empty data folder and passes its own health check (the healthcheck of the official
#     compose example);
#  2. it serves its web interface (built here from the same source) and the API.
set -eu
IMAGE=$1
HELPER_IMAGE=${HELPER_IMAGE:-alpine:3.25}
name=beszel-test-$$
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$name" "$IMAGE" >/dev/null
ok=""
for _ in $(seq 1 30); do
  if docker exec "$name" /beszel health --url http://localhost:8090 >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
[ -n "$ok" ] || { docker logs "$name" >&2; echo "hub not healthy" >&2; exit 1; }
docker run --rm --network "container:$name" "$HELPER_IMAGE" sh -c '
  wget -qO- http://localhost:8090/ | grep -qi "<div id=\"app\"\|<script" &&
  wget -qO- http://localhost:8090/api/health | grep -q "\"code\":200"' \
  || { echo "web interface or API not served" >&2; exit 1; }
echo "hub healthy, web interface and API served"
