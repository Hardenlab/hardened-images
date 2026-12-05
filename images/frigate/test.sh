#!/bin/sh
# Smoke test: Frigate starts with a minimal configuration (CPU detector, one disabled camera, no MQTT) and its API
# answers with the expected version; go2rtc answers too. Usage: test.sh <image reference>
set -eu
IMAGE=$1
VERSION=$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.base.name"}}' "$IMAGE")
VERSION=${VERSION##*:}
dir=$(mktemp -d); name=frigate-test-$$
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$dir"; }
trap cleanup EXIT
cat > "$dir/config.yaml" <<'YAML'
mqtt:
  enabled: false
detectors:
  cpu1:
    type: cpu
cameras:
  test:
    enabled: false
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/test
          roles: [detect]
YAML
chmod 755 "$dir"; chmod 666 "$dir/config.yaml"
docker run -d --name "$name" --shm-size 128m -v "$dir:/config" "$IMAGE" >/dev/null
i=0
until docker exec "$name" curl -fsS http://127.0.0.1:5000/api/version 2>/dev/null | grep -q "^$VERSION"; do
  i=$((i + 1))
  if [ $i -ge 180 ] || [ "$(docker inspect -f '{{.State.Running}}' "$name")" != true ]; then
    docker logs "$name" 2>&1 | tail -20 >&2; echo "Frigate API not answering $VERSION" >&2; exit 1
  fi
  sleep 1
done
docker exec "$name" curl -fsS -o /dev/null http://127.0.0.1:1984/api || { echo "go2rtc not answering" >&2; exit 1; }
echo "Frigate $VERSION and go2rtc answer"
