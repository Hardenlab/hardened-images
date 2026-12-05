#!/bin/sh
# Smoke test: runs as uid 1000 and validates a configuration. Usage: test.sh <image reference>
set -eu
[ "$(docker run --rm --entrypoint id "$1" -u)" = 1000 ] || { echo "not running as uid 1000" >&2; exit 1; }
docker run --rm --entrypoint sh "$1" -c 'printf ":8080 {\n\trespond ok\n}\n" > /tmp/Caddyfile &&
  caddy validate --config /tmp/Caddyfile --adapter caddyfile'
