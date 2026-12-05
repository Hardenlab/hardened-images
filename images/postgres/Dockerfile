# PostgreSQL: the official Alpine image with Alpine's packages upgraded and without gosu, running as postgres.
# gosu only steps down from root to postgres at start, but it is a Go binary built with an old standard library:
# in the official image it carries most of the high/critical findings. This image starts directly as postgres
# (uid 70, as in the official image), so it isn't needed. Existing data volumes must belong to uid 70 (they do
# when the official image created them).
ARG VERSION
FROM docker.io/library/postgres:${VERSION}-alpine
ARG VERSION
RUN apk upgrade --no-cache \
 && rm -f /usr/local/bin/gosu
LABEL org.opencontainers.image.base.name="docker.io/library/postgres:${VERSION}-alpine" \
      org.opencontainers.image.title="postgres" \
      org.opencontainers.image.description="Official PostgreSQL Alpine image, upgraded packages, no gosu, non-root"
USER postgres
