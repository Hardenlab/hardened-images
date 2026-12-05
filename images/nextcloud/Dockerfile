# Nextcloud: the official php-fpm Alpine image with Alpine's packages upgraded, ffmpeg for video previews (as in
# Nextcloud All-in-One), running as www-data (uid 82) instead of root.
# The official entrypoint supports a non-root user: it skips chown and su. It still writes the Redis session
# settings into PHP's conf.d at start, so that one file is created here, owned by www-data.
# No PHP settings of ours: mount your own .ini into /usr/local/etc/php/conf.d/ (and pool settings into
# /usr/local/etc/php-fpm.d/), as with the official image.
ARG VERSION
FROM docker.io/library/nextcloud:${VERSION}-fpm-alpine
ARG VERSION
RUN apk upgrade --no-cache \
 && apk add --no-cache ffmpeg \
 && install -o www-data -g www-data -m 640 /dev/null /usr/local/etc/php/conf.d/redis-session.ini
LABEL org.opencontainers.image.base.name="docker.io/library/nextcloud:${VERSION}-fpm-alpine" \
      org.opencontainers.image.title="nextcloud" \
      org.opencontainers.image.description="Official Nextcloud php-fpm Alpine image, upgraded packages, ffmpeg, non-root"
USER www-data
