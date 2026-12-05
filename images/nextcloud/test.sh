#!/bin/sh
# Smoke test. Usage: test.sh <image reference>
#  1. runs as uid 82 (www-data) and has ffmpeg;
#  2. a real installation as www-data (SQLite, with Redis for sessions, cache and locks): the entrypoint copies
#     Nextcloud, writes the Redis session settings and installs; then occ reports it installed and php-fpm listens.
set -eu
IMAGE=$1
REDIS_IMAGE=${REDIS_IMAGE:-ghcr.io/hardenlab/redis:8.12}
[ "$(docker run --rm --entrypoint id "$IMAGE" -u)" = 82 ] || { echo "not running as uid 82" >&2; exit 1; }
docker run --rm --entrypoint ffmpeg "$IMAGE" -hide_banner -version | head -1

net=nextcloud-test-$$
cleanup() {
  docker rm -f "$net-nc" "$net-redis" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
}
trap cleanup EXIT
docker network create "$net" >/dev/null
docker run -d --name "$net-redis" --network "$net" "$REDIS_IMAGE" redis-server --save '' --requirepass test >/dev/null
docker run -d --name "$net-nc" --network "$net" \
  -e SQLITE_DATABASE=nextcloud -e NEXTCLOUD_ADMIN_USER=admin -e NEXTCLOUD_ADMIN_PASSWORD=test-password-123 \
  -e NEXTCLOUD_TRUSTED_DOMAINS=localhost -e REDIS_HOST="$net-redis" -e REDIS_HOST_PASSWORD=test "$IMAGE" >/dev/null
i=0
until docker exec "$net-nc" nc -z 127.0.0.1 9000 2>/dev/null; do
  i=$((i + 1))
  if [ $i -ge 300 ] || [ "$(docker inspect -f '{{.State.Running}}' "$net-nc")" != true ]; then
    docker logs "$net-nc" 2>&1 | tail -20 >&2; echo "php-fpm not listening" >&2; exit 1
  fi
  sleep 1
done
docker exec "$net-nc" php occ status --output=json | grep -q '"installed":true' \
  || { docker exec "$net-nc" php occ status >&2; echo "not installed" >&2; exit 1; }
docker exec "$net-nc" grep -q 'session.save_handler = redis' /usr/local/etc/php/conf.d/redis-session.ini \
  || { echo "Redis session settings not written" >&2; exit 1; }
docker exec "$net-nc" ps -o user,comm | grep php-fpm | grep -qv www-data && { echo "php-fpm running as root" >&2; exit 1; }
echo "installed and serving as www-data"
