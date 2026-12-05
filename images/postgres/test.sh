#!/bin/sh
# Smoke test: runs as uid 70, initialises an empty data directory and answers a query. Usage: test.sh <image reference>
set -eu
[ "$(docker run --rm --entrypoint id "$1" -u)" = 70 ] || { echo "not running as uid 70" >&2; exit 1; }
name=smoke-postgres-$$
docker run -d --rm --name "$name" -e POSTGRES_PASSWORD=smoke "$1" >/dev/null
trap 'docker rm -f "$name" >/dev/null 2>&1' EXIT
# pg_isready can answer during the init's temporary server, which then stops: retry the query itself
i=0
until docker exec "$name" psql -U postgres -tAc "select version()" 2>/dev/null; do
  i=$((i + 1)); [ $i -lt 60 ] || { docker logs "$name" >&2; exit 1; }; sleep 1
done
