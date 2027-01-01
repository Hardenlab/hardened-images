# Nextcloud: the official php-fpm Alpine image with Alpine's packages upgraded, FFmpeg for video previews (as in
# Nextcloud All-in-One), running as www-data (uid 82) instead of root.
# The official entrypoint supports a non-root user: it skips chown and su. It still writes the Redis session
# settings into PHP's conf.d at start, so that one file is created here, owned by www-data.
# No PHP settings of ours: mount your own .ini into /usr/local/etc/php/conf.d/ (and pool settings into
# /usr/local/etc/php-fpm.d/), as with the official image.
#
# FFmpeg is built here from the release source, with only what Nextcloud's movie preview provider runs
# (lib/private/Preview/Movie.php): ffprobe reads a video's colour transfer, ffmpeg seeks and writes one frame as
# JPEG, through zscale and tonemap for HDR videos. Alpine's FFmpeg trails the fixed releases and brings 71 packages
# (encoders, audio, network protocols, DVD/Blu-ray, Vulkan) Nextcloud never uses. Here: local files only, common
# containers and video decoders (AV1 through dav1d), the MJPEG encoder, the filters the command needs. A video in
# a format left out gets no preview; nothing else changes.
# FFMPEG_SHA256 is the release tarball's, checked against its signature (FFmpeg release signing key
# FCF9 86EA 15E6 E293 A564 4F10 B432 2F04 D676 58D8).
ARG VERSION
ARG ALPINE_IMAGE=alpine:3.25
ARG FFMPEG_VERSION=9.1
ARG FFMPEG_SHA256=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433

FROM ${ALPINE_IMAGE} AS ffmpeg
ARG FFMPEG_VERSION
ARG FFMPEG_SHA256
# The release tarball from Alpine's mirror: ffmpeg.org resets connections from GitHub's runners (2027-01-01). The
# checksum above makes it the same file wherever it comes from.
ADD --checksum=sha256:${FFMPEG_SHA256} https://distfiles.alpinelinux.org/distfiles/v3.25/ffmpeg-${FFMPEG_VERSION}.tar.xz /src/ffmpeg.tar.xz
RUN apk upgrade --no-cache \
 && apk add --no-cache build-base nasm pkgconf linux-headers dav1d-dev zimg-dev zlib-dev scanelf \
 && mkdir /src/ffmpeg && tar -xJf /src/ffmpeg.tar.xz -C /src/ffmpeg --strip-components=1 \
 && cd /src/ffmpeg \
 && ./configure --prefix=/out --disable-everything --disable-autodetect --disable-network \
      --disable-doc --disable-debug --disable-ffplay --disable-avdevice --disable-shared --enable-static \
      --enable-zlib --enable-libdav1d --enable-libzimg \
      --enable-protocol=file,pipe \
      --enable-demuxer=mov,matroska,avi,mpegts,mpegps,mpegvideo,asf,flv,ogg \
      --enable-parser=h264,hevc,vp8,vp9,av1,mpeg4video,mpegvideo,vc1,mjpeg,h263 \
      --enable-decoder=h264,hevc,vp8,vp9,libdav1d,mpeg4,mpeg1video,mpeg2video,vc1,wmv1,wmv2,wmv3,msmpeg4v1,msmpeg4v2,msmpeg4v3,h263,mjpeg,theora,prores \
      --enable-encoder=mjpeg \
      --enable-muxer=mjpeg,image2 \
      --enable-filter=buffer,buffersink,format,scale,null,trim,setpts,crop,transpose,hflip,vflip,rotate,zscale,tonemap \
 && make -j"$(nproc)" && make install \
 && /out/bin/ffmpeg -hide_banner -version | head -1 | grep -qF "ffmpeg version ${FFMPEG_VERSION} " \
 && scanelf --needed --nobanner --format '%n#p' /out/bin/ffmpeg /out/bin/ffprobe | tr ',' '\n' | sort -u \
      | sed 's/^/so:/' > /out/runtime-deps

FROM docker.io/library/nextcloud:${VERSION}-fpm-alpine
ARG VERSION
ARG FFMPEG_VERSION
COPY --from=ffmpeg /out/bin/ffmpeg /out/bin/ffprobe /usr/local/bin/
COPY --from=ffmpeg /out/runtime-deps /tmp/ffmpeg-runtime-deps
RUN apk upgrade --no-cache \
 && apk add --no-cache $(cat /tmp/ffmpeg-runtime-deps) \
 && rm /tmp/ffmpeg-runtime-deps \
 && ffmpeg -hide_banner -version | head -1 | grep -qF "ffmpeg version ${FFMPEG_VERSION} " \
 && install -o www-data -g www-data -m 640 /dev/null /usr/local/etc/php/conf.d/redis-session.ini
LABEL org.opencontainers.image.base.name="docker.io/library/nextcloud:${VERSION}-fpm-alpine" \
      org.opencontainers.image.title="nextcloud" \
      org.opencontainers.image.description="Official Nextcloud php-fpm Alpine image, upgraded packages, FFmpeg ${FFMPEG_VERSION} built for previews, non-root" \
      org.hardenlab.ffmpeg="${FFMPEG_VERSION}"
USER www-data
