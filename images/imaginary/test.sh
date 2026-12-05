#!/bin/sh
# Smoke test. Usage: test.sh <image reference>
#  1. runs as nobody and refuses to start without IMAGINARY_SECRET;
#  2. with a key: /health answers, a small PNG is resized, and a request without the key is refused;
#  3. the formats Nextcloud sends to imaginary (lib/private/Preview/Imaginary.php and ImaginaryPDF.php) are resized:
#     JPEG, PNG, GIF, TIFF, WebP, HEIC, SVG, PDF (samples made with ImageMagick and libheif in a separate container;
#     BMP and XBM are on Nextcloud's list but imaginary doesn't take them, as in AIO). An OpenEXR image named .png is
#     refused: libvips reads OpenEXR only from files and imaginary only from memory, so the OpenEXR library in the
#     image can't be reached through it.
set -eu
IMAGE=$1
[ "$(docker run --rm --entrypoint id "$IMAGE" -un)" = nobody ] || { echo "not running as nobody" >&2; exit 1; }
if docker run --rm "$IMAGE" >/dev/null 2>&1; then echo "started without IMAGINARY_SECRET" >&2; exit 1; fi

SAMPLES_IMAGE=${SAMPLES_IMAGE:-alpine:3.24}
name=imaginary-test-$$
samples=$(mktemp -d)
trap 'docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$samples"' EXIT
chmod 777 "$samples"
docker run --rm -v "$samples:/s" "$SAMPLES_IMAGE" sh -c '
set -e
apk add --no-cache -q imagemagick imagemagick-jpeg imagemagick-tiff imagemagick-webp imagemagick-pdf imagemagick-heic \
  libheif-tools libheif-x265 ffmpeg >/dev/null 2>&1
for f in jpg png gif tiff webp pdf; do magick -size 32x24 gradient:red-blue "/s/sample.$f"; done
# like a phone photo: 8 bit, 4:2:0, brand heic (imaginary tells HEIC by brand: heic, mif1, msf1, heis, hevc)
magick -size 32x24 gradient:red-blue -depth 8 PNG24:/tmp/h.png && heif-enc -q 50 -p chroma=420 -o /s/sample.heic /tmp/h.png >/dev/null
printf "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"32\" height=\"24\"><rect width=\"32\" height=\"24\" fill=\"red\"/></svg>" > /s/sample.svg
ffmpeg -loglevel error -y -f lavfi -i testsrc=size=32x24 -frames:v 1 -c:v exr -pix_fmt gbrpf32le /s/exr-named.png
for f in jpg png gif tiff webp heic svg pdf; do [ -s /s/sample.$f ]; done
chmod 644 /s/*' || { echo "could not make the samples" >&2; exit 1; }
docker run -d --name "$name" -e IMAGINARY_SECRET=test -v "$samples:/samples:ro" "$IMAGE" >/dev/null
i=0
until docker exec "$name" wget -q -O /dev/null "http://127.0.0.1:9000/health?key=test" 2>/dev/null; do
  i=$((i + 1)); [ $i -lt 30 ] || { docker logs "$name" >&2; echo "no /health" >&2; exit 1; }; sleep 1
done
# 16x16 red PNG -> resized to 8 px wide. Raw HTTP over nc: BusyBox's wget adds its own form Content-Type to a POST
docker exec "$name" sh -c '
  echo iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR42mP4z8BAEmIY1TCqYfhqAACQ+f8B8u7oVwAAAABJRU5ErkJggg== | base64 -d > /tmp/in.png
  printf "POST /resize?width=8&type=png&key=test HTTP/1.0\r\nContent-Type: image/png\r\nContent-Length: %s\r\n\r\n" \
    "$(wc -c < /tmp/in.png)" > /tmp/request
  cat /tmp/in.png >> /tmp/request
  nc 127.0.0.1 9000 < /tmp/request > /tmp/response
  head -1 /tmp/response | grep -q " 200 " && grep -q "^Image-Width: 8" /tmp/response' \
  || { echo "resize failed" >&2; exit 1; }
if docker exec "$name" wget -q -O /dev/null "http://127.0.0.1:9000/health" 2>/dev/null; then
  echo "answered without the key" >&2; exit 1
fi
echo "resizes with the key, refuses without"

# every format Nextcloud sends, resized to 8 px wide; the disguised OpenEXR refused
docker exec "$name" sh -c '
resize() {
  printf "POST /resize?width=8&type=png&key=test HTTP/1.0\r\nContent-Type: application/octet-stream\r\nContent-Length: %s\r\n\r\n" \
    "$(wc -c < "$1")" > /tmp/request
  cat "$1" >> /tmp/request
  nc 127.0.0.1 9000 < /tmp/request > /tmp/response
  head -1 /tmp/response | grep -q " 200 " && grep -q "^Image-Width: 8" /tmp/response
}
for f in jpg png gif tiff webp heic svg pdf; do
  resize "/samples/sample.$f" || { head -c 300 /tmp/response >&2; echo; echo "$f not resized" >&2; exit 1; }
done
if resize /samples/exr-named.png; then echo "OpenEXR loaded" >&2; exit 1; fi' \
  || { docker logs "$name" 2>&1 | tail -5 >&2; exit 1; }
echo "resizes JPEG, PNG, GIF, TIFF, WebP, HEIC, SVG, PDF; refuses OpenEXR"
