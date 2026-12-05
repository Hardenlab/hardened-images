#!/bin/sh
# Smoke test. Usage: test.sh <image reference>
#  1. runs as uid 82 (www-data); FFmpeg is the version named by the label org.hardenlab.ffmpeg, reads local files
#     only, and Alpine's FFmpeg (with the packages it brings, ALSA included) is not installed;
#  2. video previews: test videos in the common formats (made with Alpine's full FFmpeg in a separate container)
#     go through the exact commands of Nextcloud's movie preview provider: ffprobe's colour transfer check, one
#     JPEG frame, the zscale/tonemap chain for HDR, a phone video's rotation applied;
#  3. a real installation as www-data (SQLite, with Redis for sessions, cache and locks): the entrypoint copies
#     Nextcloud, writes the Redis session settings and installs; then occ reports it installed and php-fpm listens;
#     Nextcloud finds ffmpeg and makes the preview of an uploaded video.
set -eu
IMAGE=$1
REDIS_IMAGE=${REDIS_IMAGE:-ghcr.io/hardenlab/redis:8.12}
SAMPLES_IMAGE=${SAMPLES_IMAGE:-alpine:3.24}
FFMPEG=$(docker inspect --format '{{index .Config.Labels "org.hardenlab.ffmpeg"}}' "$IMAGE")
[ "$(docker run --rm --entrypoint id "$IMAGE" -u)" = 82 ] || { echo "not running as uid 82" >&2; exit 1; }

net=nextcloud-test-$$
videos=$(mktemp -d)
cleanup() {
  docker rm -f "$net-nc" "$net-redis" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
  rm -rf "$videos"
}
trap cleanup EXIT
run() { docker run --rm --network none --entrypoint sh -v "$videos:/videos:ro" "$IMAGE" -c "$1"; }

run "ffmpeg -hide_banner -version | head -1 | grep -qF 'ffmpeg version $FFMPEG '" || { echo "FFmpeg is not $FFMPEG" >&2; exit 1; }
[ "$(run 'ffmpeg -hide_banner -protocols | sed -n "/Input:/,/Output:/p" | grep -v :' | tr -d ' \n')" = filepipe ] \
  || { echo "FFmpeg reads more than local files and pipes" >&2; exit 1; }
[ -z "$(run 'apk info -e ffmpeg ffmpeg-libavcodec alsa-lib 2>/dev/null')" ] || { echo "Alpine's FFmpeg installed" >&2; exit 1; }
echo "FFmpeg $FFMPEG, local files only, without Alpine's FFmpeg"

# test videos: 2 s, 320x180 (the phone one stored 320x180 with a 90 degree rotation, shown 180x320)
chmod 777 "$videos"
docker run --rm -v "$videos:/v" "$SAMPLES_IMAGE" sh -c '
set -e
apk add --no-cache -q ffmpeg >/dev/null
src="-f lavfi -i testsrc2=size=320x180:rate=10:duration=2"
enc() { out=$1; shift; ffmpeg -nostdin -loglevel error -y $src "$@" "/v/$out"; }
enc h264.mp4 -c:v libx264 -pix_fmt yuv420p
enc hevc.mp4 -c:v libx265 -pix_fmt yuv420p -tag:v hvc1 -x265-params log-level=error
enc hdr.mp4 -c:v libx265 -pix_fmt yuv420p10le -tag:v hvc1 \
  -x265-params log-level=error:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc
enc vp9.webm -c:v libvpx-vp9 -pix_fmt yuv420p
enc av1.mkv -c:v libaom-av1 -cpu-used 8 -pix_fmt yuv420p
enc mpeg4.avi -c:v mpeg4
enc wmv.wmv -c:v wmv2
enc mpeg2.mpg -c:v mpeg2video
enc mjpeg.mov -c:v mjpeg
ffmpeg -nostdin -loglevel error -y -display_rotation 90 -i /v/h264.mp4 -c copy /v/phone.mp4
chmod 644 /v/*'

# Nextcloud's commands (lib/private/Preview/Movie.php): colour transfer, then one frame as JPEG at second 1
hdr='zscale=min=2020_ncl:t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p'
run '
set -e
size() { php -r "\$s = getimagesize(\$argv[1]); echo \$s ? \"\$s[0]x\$s[1] \$s[2]\" : \"none\";" "$1"; }
[ "$(ffprobe -select_streams v:0 -show_entries stream=color_transfer -of default=noprint_wrappers=1:nokey=1 \
     /videos/hdr.mp4 2>/dev/null)" = smpte2084 ] || { echo "hdr.mp4 not seen as HDR" >&2; exit 1; }
for v in h264.mp4 hevc.mp4 hdr.mp4 vp9.webm av1.mkv mpeg4.avi wmv.wmv mpeg2.mpg mjpeg.mov phone.mp4; do
  trc=$(ffprobe -select_streams v:0 -show_entries stream=color_transfer -of default=noprint_wrappers=1:nokey=1 \
        "/videos/$v" 2>/tmp/probe.err) || { cat /tmp/probe.err >&2; echo "$v: ffprobe failed" >&2; exit 1; }
  if [ "$trc" = smpte2084 ]; then
    grep -q -- --enable-libzimg /tmp/probe.err || { echo "$v: HDR, but no libzimg in the build" >&2; exit 1; }
    set -- -vf "'"$hdr"'"
  else
    set --
  fi
  # stderr shown only on failure: after a seek, MPEG-2 logs errors until the next sequence header (as upstream)
  ffmpeg -nostdin -loglevel error -y -ss 1 -i "/videos/$v" -f mjpeg -vframes 1 "$@" /tmp/frame.jpg 2>/tmp/ff.err \
    || { cat /tmp/ff.err >&2; echo "$v: no frame" >&2; exit 1; }
  got=$(size /tmp/frame.jpg)
  want="320x180 2"; [ "$v" = phone.mp4 ] && want="180x320 2"
  [ "$got" = "$want" ] || { echo "$v: frame is $got, expected $want (JPEG)" >&2; exit 1; }
  echo "  $v: ${trc:-no colour transfer}, JPEG ${got% 2}"
done'
echo "video previews made by Nextcloud's commands"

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

# a video uploaded to admin's files gets its preview from the movie provider (registered only if ffmpeg is found)
docker exec "$net-nc" php occ config:system:set enabledPreviewProviders 0 --value='OC\Preview\Movie' >/dev/null
docker exec -i "$net-nc" sh -c 'cat > data/admin/files/phone.mp4' < "$videos/phone.mp4"
docker exec "$net-nc" php occ files:scan admin >/dev/null
docker exec -i "$net-nc" php <<'PHP' || { echo "no preview for the uploaded video" >&2; exit 1; }
<?php
require '/var/www/html/lib/base.php';
$file = \OCP\Server::get(\OCP\Files\IRootFolder::class)->getUserFolder('admin')->get('phone.mp4');
$preview = \OCP\Server::get(\OCP\IPreview::class)->getPreview($file, 256, 256);
$size = getimagesizefromstring($preview->getContent());
if ($size === false || $size[0] >= $size[1]) {
    fwrite(STDERR, "preview not a portrait image\n");
    exit(1);
}
echo "preview of an uploaded video: {$preview->getMimeType()} {$size[0]}x{$size[1]}\n";
PHP
