#!/bin/sh
# Smoke test. Usage: test.sh <image reference>
#  1. runs as nobody and refuses to start without IMAGINARY_SECRET;
#  2. with a key: /health answers, a small PNG is resized, and a request without the key is refused.
set -eu
IMAGE=$1
[ "$(docker run --rm --entrypoint id "$IMAGE" -un)" = nobody ] || { echo "not running as nobody" >&2; exit 1; }
if docker run --rm "$IMAGE" >/dev/null 2>&1; then echo "started without IMAGINARY_SECRET" >&2; exit 1; fi

name=imaginary-test-$$
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$name" -e IMAGINARY_SECRET=test "$IMAGE" >/dev/null
i=0
until docker exec "$name" wget -q -O /dev/null "http://127.0.0.1:9000/health?key=test" 2>/dev/null; do
  i=$((i + 1)); [ $i -lt 30 ] || { docker logs "$name" >&2; echo "no /health" >&2; exit 1; }; sleep 1
done
# 16x16 red PNG -> resized to 8 px wide. Raw HTTP over nc: BusyBox's wget adds its own form Content-Type to a POST
docker exec "$name" sh -c '
  echo iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR42mP4z8BAEmIY1TCqYfhqAACQ+f8B8u7oVwAAAABJRU5ErkJggg== | base64 -d > /tmp/in.png
  printf "POST /resize?width=8&type=png&key=test HTTP/1.0\r\nContent-Type: image/png\r\nContent-Length: %s\r\n\r\n" \
    "$(wc -c < /tmp/in.png)" > /tmp/request
  cat /tmp/in.png >> /tmp/request
  nc 127.0.0.1 9000 < /tmp/request > /tmp/response
  head -1 /tmp/response | grep -q " 200 " && grep -q "^Image-Width: 8" /tmp/response' \
  || { echo "resize failed" >&2; exit 1; }
if docker exec "$name" wget -q -O /dev/null "http://127.0.0.1:9000/health" 2>/dev/null; then
  echo "answered without the key" >&2; exit 1
fi
echo "resizes with the key, refuses without"
