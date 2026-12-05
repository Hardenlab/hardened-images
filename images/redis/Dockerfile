# Redis: the official Alpine image with Alpine's packages upgraded, running as redis (uid 999) from the start
# (the official image steps down from root only when the command is `redis-server`).
ARG VERSION
FROM docker.io/library/redis:${VERSION}-alpine
ARG VERSION
RUN apk upgrade --no-cache
LABEL org.opencontainers.image.base.name="docker.io/library/redis:${VERSION}-alpine" \
      org.opencontainers.image.title="redis" \
      org.opencontainers.image.description="Official Redis Alpine image, upgraded packages, non-root"
USER redis
