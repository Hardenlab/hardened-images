#!/bin/sh
# Smoke test: runs as uid 999 and answers a ping. Usage: test.sh <image reference>
set -eu
[ "$(docker run --rm --entrypoint id "$1" -u)" = 999 ] || { echo "not running as uid 999" >&2; exit 1; }
docker run --rm --entrypoint sh "$1" -c 'redis-server --save "" --daemonize yes && sleep 1 && redis-cli ping'
