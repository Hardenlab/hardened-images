#!/bin/sh
# Smoke test. Usage: test.sh <image reference>
#  1. runs as uid 1000 and validates a configuration;
#  2. internal PKI and ACME server (the smallstep and go-jose code, raised in raise-modules.txt): one Caddy is a CA
#     with `tls internal` and `acme_server`, a second one gets its certificate from it over ACME, trusting only
#     that CA's root. Passes when the certificate is obtained.
set -eu
IMAGE=$1
[ "$(docker run --rm --entrypoint id "$IMAGE" -u)" = 1000 ] || { echo "not running as uid 1000" >&2; exit 1; }
docker run --rm --entrypoint sh "$IMAGE" -c 'printf ":8080 {\n\trespond ok\n}\n" > /tmp/Caddyfile &&
  caddy validate --config /tmp/Caddyfile --adapter caddyfile'

dir=$(mktemp -d); net=caddy-test-$$
cleanup() {
  docker rm -f "$net-pki" "$net-client" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
  rm -rf "$dir"
}
trap cleanup EXIT
cat > "$dir/pki.Caddyfile" <<EOF
{
	admin off
	skip_install_trust
}
https://$net-pki:9443 {
	tls internal
	acme_server
}
EOF
cat > "$dir/client.Caddyfile" <<EOF
{
	admin off
	skip_install_trust
}
https://$net-client:8443 {
	tls {
		ca https://$net-pki:9443/acme/local/directory
		ca_root /test/root.crt
	}
	respond ok
}
EOF
chmod 755 "$dir"; chmod 644 "$dir"/*.Caddyfile
run() {
  docker run -d --name "$1" --network "$net" --sysctl net.ipv4.ip_unprivileged_port_start=80 -v "$dir:/test:ro" \
    --tmpfs /data:uid=1000 --tmpfs /config:uid=1000 "$IMAGE" run --config "/test/$2" --adapter caddyfile >/dev/null
}
wait_for() { i=0; until eval "$1"; do i=$((i + 1)); [ $i -lt 60 ] || return 1; sleep 1; done; }

docker network create "$net" >/dev/null
run "$net-pki" pki.Caddyfile
wait_for "docker exec $net-pki test -s /data/caddy/pki/authorities/local/root.crt 2>/dev/null" \
  || { docker logs "$net-pki" >&2; echo "internal CA not created" >&2; exit 1; }
docker exec "$net-pki" cat /data/caddy/pki/authorities/local/root.crt > "$dir/root.crt"
chmod 644 "$dir/root.crt"
run "$net-client" client.Caddyfile
wait_for "docker logs $net-client 2>&1 | grep -q 'certificate obtained successfully\|could not get certificate'" || true
if ! docker logs "$net-client" 2>&1 | grep -q 'certificate obtained successfully'; then
  docker logs "$net-client" 2>&1 | tail -5 >&2
  docker logs "$net-pki" 2>&1 | grep '"level":"error"' | tail -5 >&2
  echo "no certificate from the internal ACME server" >&2
  exit 1
fi
echo "internal CA and ACME server ok"
