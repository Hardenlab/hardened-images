# Beszel hub, built from the release source with a current Go and current golang.org/x modules: the official image
# (henrygd/beszel) is rebuilt only with Beszel's releases, so between them it keeps the Go standard library and the
# golang.org/x modules of its build, with their vulnerabilities. Nothing else changes: the same program, its web
# interface built from the same source, on scratch with the CA certificates, the same entrypoint, user and volume
# as the official image (a drop-in replacement: it runs as root, like the original, so an existing /beszel_data
# keeps working).
# BESZEL_COMMIT is the commit the release tag v${VERSION} points to: the build stops if the tag moved.
ARG VERSION
ARG GO_IMAGE=golang:1.27-alpine
ARG NODE_IMAGE=node:24-alpine
ARG ALPINE_IMAGE=alpine:3.25
ARG BESZEL_COMMIT=c97759f0ca4badc824ab0ff43f1571cc3c8f3a72

FROM ${ALPINE_IMAGE} AS source
ARG VERSION
ARG BESZEL_COMMIT
RUN apk add --no-cache git \
 && git clone --quiet --branch "v${VERSION}" --depth 1 https://github.com/henrygd/beszel /src \
 && [ "$(git -C /src rev-parse HEAD)" = "${BESZEL_COMMIT}" ] \
 || { echo "tag v${VERSION} is not commit ${BESZEL_COMMIT}" >&2; exit 1; }

FROM ${NODE_IMAGE} AS site
COPY --from=source /src/internal/site /site
WORKDIR /site
RUN npm ci --no-audit --no-fund && npm run build && test -s dist/index.html

FROM ${GO_IMAGE} AS build
ARG VERSION
COPY --from=source /src /src
COPY --from=site /site/dist /src/internal/site/dist
WORKDIR /src
RUN go get golang.org/x/net@latest golang.org/x/crypto@latest golang.org/x/sys@latest && go mod tidy \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /beszel ./internal/cmd/hub \
 && /beszel --version | grep -qF "${VERSION}" \
 || { echo "the build is not Beszel ${VERSION}" >&2; exit 1; }

FROM ${ALPINE_IMAGE} AS certs
RUN apk upgrade --no-cache && apk add --no-cache ca-certificates

FROM scratch
ARG VERSION
COPY --from=build /beszel /
COPY --from=certs /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
LABEL org.opencontainers.image.base.name="docker.io/henrygd/beszel:${VERSION}" \
      org.opencontainers.image.title="beszel" \
      org.opencontainers.image.description="Beszel hub built from source with a current Go and golang.org/x modules"
VOLUME ["/beszel_data"]
EXPOSE 8090
ENTRYPOINT ["/beszel"]
CMD ["serve", "--http=0.0.0.0:8090"]
