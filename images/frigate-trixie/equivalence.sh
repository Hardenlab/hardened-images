#!/bin/sh
# Equivalence test: does this image decode, see motion and detect objects as the image it stands in for?
#
#   equivalence.sh <image> [<reference image>]     DEVICE=GPU for OpenVINO on an Intel GPU (default CPU)
#
# The reference defaults to the official image named by the label org.opencontainers.image.base.name. A fixed video
# with people, bicycles and cars (Intel's sample videos, CC BY 4.0, pinned by commit and checksum) is decoded by each
# image's FFmpeg as Frigate does for detection (raw yuv420p at 5 fps); the frames must match. Then both images run
# Frigate's own motion detector, OpenVINO detector (SSDLite) and CPU detector (TFLite) on the reference's frames, and
# equivalence/compare.py checks that motion boxes and every detection Frigate would keep (score 0.5 or more) match,
# with small tolerances for scores and boxes, and that inference is not much slower. Separate from test.sh: it needs
# the reference image too (about 8 GB more).
set -eu
IMAGE=$1
REF=${2:-$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.base.name"}}' "$IMAGE")}
DEVICE=${DEVICE:-CPU}
HERE=$(cd "$(dirname "$0")/equivalence" && pwd)
COMMIT=57978890822836f2b4743852f04f62fc511757e4
SHA256=452b11b7e0efbd019f1d9570d0c790e90416ad4ad29eec6003872d08443140ef
cache=${XDG_CACHE_HOME:-$HOME/.cache}/hardenlab; video=$cache/person-bicycle-car-detection.mp4
mkdir -p "$cache"
if ! echo "$SHA256  $video" | sha256sum -c --status 2>/dev/null; then
  python3 -c 'import sys, urllib.request; urllib.request.urlretrieve(sys.argv[1], sys.argv[2])' \
    "https://raw.githubusercontent.com/intel-iot-devkit/sample-videos/$COMMIT/person-bicycle-car-detection.mp4" "$video"
  echo "$SHA256  $video" | sha256sum -c --status || { echo "video checksum mismatch" >&2; exit 1; }
fi
docker image inspect "$REF" >/dev/null 2>&1 || docker pull -q "$REF" >/dev/null

dir=$(mktemp -d); [ -n "${KEEP:-}" ] || trap 'rm -rf "$dir"' EXIT  # KEEP=1 keeps the results
chmod 777 "$dir"
gpu=""
if [ "$DEVICE" = GPU ]; then gpu="--device /dev/dri/renderD128 --group-add $(stat -c %g /dev/dri/renderD128)"; fi
probe() {  # probe <image> <args>
  img=$1; shift
  # shellcheck disable=SC2086 # $gpu is a list of options
  docker run --rm --network none --user "$(id -u):$(id -g)" -e HOME=/tmp --tmpfs /tmp $gpu --entrypoint python3 \
    -v "$HERE:/probe:ro" -v "$video:/video.mp4:ro" -v "$dir:/work" "$img" -I /probe/probe.py "$@"
}
probe "$REF" decode /video.mp4 5 /work/ref-frames
probe "$IMAGE" decode /video.mp4 5 /work/test-frames
probe "$REF" analyse /work/ref-frames "$DEVICE" /work/ref
probe "$IMAGE" analyse /work/ref-frames "$DEVICE" /work/test
echo "$IMAGE against $REF (OpenVINO on $DEVICE)"
python3 -I "$HERE/compare.py" "$dir/ref-frames" "$dir/test-frames" "$dir/ref.json" "$dir/test.json"
echo "ok"
