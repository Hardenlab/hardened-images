# Caddy compiled from source with the dependencies pinned in go.mod (refreshed by update-dependencies.sh) and the
# latest Go patch release, on an upgraded Alpine. The image holds only the binary, the CA certificates and mailcap
# (MIME types), and runs as the unprivileged caddy user (uid 1000).
# Ports below 1024: give the container `sysctls: net.ipv4.ip_unprivileged_port_start: 80` (its own network
# namespace only), no extra capability needed.
ARG GO_IMAGE=golang:1.27-alpine
ARG ALPINE_IMAGE=alpine:3.24

FROM ${GO_IMAGE} AS build
# Must match go.mod: the build stops otherwise (it names the official image this one replaces).
ARG VERSION
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download && go mod verify
COPY main.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /caddy . \
 && /caddy version | grep -q "^v${VERSION} " \
 || { echo "go.mod does not build Caddy ${VERSION}" >&2; exit 1; }

FROM ${ALPINE_IMAGE}
ARG VERSION
RUN apk upgrade --no-cache \
 && apk add --no-cache ca-certificates mailcap \
 && addgroup -S -g 1000 caddy && adduser -S -D -H -u 1000 -G caddy caddy \
 && mkdir -p /etc/caddy /data /config && chown caddy:caddy /data /config
COPY --from=build /caddy /usr/bin/caddy
LABEL org.opencontainers.image.base.name="docker.io/library/caddy:${VERSION}-alpine" \
      org.opencontainers.image.title="caddy" \
      org.opencontainers.image.description="Caddy built from source with patched Go dependencies, non-root, upgraded Alpine"
ENV XDG_CONFIG_HOME=/config XDG_DATA_HOME=/data
USER caddy
EXPOSE 80 443
WORKDIR /srv
ENTRYPOINT ["caddy"]
CMD ["run", "--config", "/etc/caddy/Caddyfile", "--adapter", "caddyfile"]
