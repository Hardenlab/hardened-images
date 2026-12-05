# imaginary (fast image processing over HTTP, used by Nextcloud for previews, HEIC included), built the way
# Nextcloud All-in-One builds it (github.com/nextcloud/all-in-one, Containers/imaginary): h2non/imaginary no
# longer publishes releases, so a pinned commit is compiled on an up-to-date Alpine. VERSION is that commit (a
# prefix of its hash); follow AIO's IMAGINARY_HASH. Runs as nobody.
# IMAGINARY_SECRET is required: only clients that know it (Nextcloud) can use the service, /health included.
ARG GO_IMAGE=golang:1.27-alpine3.24
ARG ALPINE_IMAGE=alpine:3.24

FROM ${GO_IMAGE} AS build
ARG VERSION
RUN apk upgrade --no-cache \
 && apk add --no-cache vips-dev vips-magick vips-heif vips-jxl vips-poppler build-base \
 && go install -trimpath -ldflags "-s -w" github.com/h2non/imaginary@"$VERSION"

FROM ${ALPINE_IMAGE}
ARG VERSION
RUN apk upgrade --no-cache \
 && apk add --no-cache tzdata ca-certificates vips vips-magick vips-heif vips-jxl vips-poppler ttf-dejavu
COPY --from=build /go/bin/imaginary /usr/local/bin/imaginary
# https://github.com/h2non/imaginary#memory-issues
ENV MALLOC_ARENA_MAX=2 PORT=9000
LABEL org.opencontainers.image.base.name="ghcr.io/nextcloud-releases/aio-imaginary:latest" \
      org.opencontainers.image.title="imaginary" \
      org.opencontainers.image.description="imaginary at commit ${VERSION}, built as in Nextcloud AIO, upgraded Alpine, non-root"
USER nobody:nobody
EXPOSE 9000
# same limits as AIO; refuses to start without a key
ENTRYPOINT ["/bin/sh", "-c", "[ -n \"$IMAGINARY_SECRET\" ] || { echo 'IMAGINARY_SECRET is required' >&2; exit 1; }; exec imaginary -return-size -max-allowed-resolution 222.2 -key \"$IMAGINARY_SECRET\" \"$@\"", "--"]
