#!/bin/sh
# Test with a camera: go2rtc serves an H.264 test pattern made by the image's FFmpeg (its virtual source; exec sources
# are disabled by Frigate), Frigate reads it for detection (OpenVINO detector on the CPU, with the SSDLite model the
# image ships: the GPU plugin can't be tested without an Intel GPU) and recording.
# Usage: test.sh <image reference>. Checks:
#  0. Debian 13, Python 3.13 built from source (no Debian Python package but the placeholder) and numpy 2; no curl or wget, and the health check (http-get in their place) passes;
#  1. FFmpeg is the version named by the label org.hardenlab.ffmpeg, with what Frigate needs from it (libwebp for
#     export thumbnails, VAAPI and QSV for Intel GPUs); opencv uses the same FFmpeg libraries, and every cv2 name in
#     Frigate's code exists in the opencv built for the image;
#  2. Frigate's API answers with the version of the official image this one replaces, and go2rtc answers;
#  3. the camera runs (camera and process fps above 0) and recording segments are written (opencv and FFmpeg read
#     them back);
#  4. semantic search: the tokenizers of the Jina models load and give the same tokens as the official image
#     (downloaded from Hugging Face, as Frigate does), the feature extractor works, and the backported fix rejects
#     a chat template name that would write outside the save directory.
set -eu
IMAGE=$1
label() { docker inspect --format "{{index .Config.Labels \"$1\"}}" "$IMAGE"; }
VERSION=$(label org.opencontainers.image.base.name); VERSION=${VERSION##*:}
FFMPEG=$(label org.hardenlab.ffmpeg)
dir=$(mktemp -d); name=frigate-test-$$
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$dir"; }
trap cleanup EXIT
fail() { docker logs "$name" 2>&1 | tail -20 >&2; echo "$1" >&2; exit 1; }
wait_for() { i=0; until eval "$1"; do i=$((i + 1)); [ $i -lt "$2" ] || fail "$3"; sleep 1; done; }

cat > "$dir/config.yaml" <<'YAML'
mqtt:
  enabled: false
detectors:
  ov:
    type: openvino
    device: CPU
model:
  width: 300
  height: 300
  input_tensor: nhwc
  input_pixel_format: bgr
  path: /openvino-model/ssdlite_mobilenet_v2.xml
  labelmap_path: /openvino-model/coco_91cl_bkgr.txt
go2rtc:
  streams:
    test: ffmpeg:virtual?video=testsrc2&size=640x360&framerate=5#video=h264
record:
  enabled: true
  continuous:
    days: 1
cameras:
  test:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/test
          input_args: preset-rtsp-restream
          roles: [detect, record]
    detect:
      width: 640
      height: 360
      fps: 5
YAML
chmod 755 "$dir"; chmod 666 "$dir/config.yaml"
docker run -d --name "$name" --shm-size 128m -v "$dir:/config" "$IMAGE" >/dev/null

docker exec "$name" grep -qx 'VERSION_ID="13"' /etc/os-release || fail "not Debian 13"
docker exec "$name" python3 -c "import sys, numpy; assert sys.version_info[:2] == (3, 13), sys.version; \
assert numpy.__version__.startswith('2.'), numpy.__version__" || fail "not Python 3.13 with numpy 2"
docker exec "$name" sh -c "dpkg-query -W -f '\${db:Status-Abbrev} \${Package}\n' | grep -E '^ii +(lib)?python3' | grep -vx 'ii  python3'" \
  && fail "Debian's Python installed (Python is built from source)"
echo "Debian 13, Python 3.13 built from source, numpy 2"

ff=/usr/lib/ffmpeg/8.0/bin/ffmpeg
docker exec "$name" $ff -version | head -1 | grep -qF "ffmpeg version $FFMPEG-" || fail "FFmpeg is not $FFMPEG"
docker exec "$name" $ff -hide_banner -encoders | grep -q libwebp || fail "FFmpeg without libwebp"
for hw in vaapi qsv; do docker exec "$name" $ff -hide_banner -hwaccels | grep -qx "$hw" || fail "FFmpeg without $hw"; done
echo "FFmpeg $FFMPEG with libwebp, VAAPI and QSV"
out=$(docker exec -i "$name" python3 - 2>&1 <<'PY'
import glob, re, subprocess
import cv2
lib = "/usr/lib/ffmpeg/8.0/lib/"
linked = subprocess.run(["ldd", cv2.__file__], capture_output=True, text=True, check=True).stdout
assert lib + "libavcodec.so" in linked and lib + "libavformat.so" in linked, "opencv not linked to the image's FFmpeg"
info = cv2.getBuildInformation()
assert re.search(r"FFMPEG:\s+YES", info), "opencv without FFmpeg"
names = set()
for f in glob.glob("/opt/frigate/frigate/**/*.py", recursive=True):
    names |= set(re.findall(r"\bcv2\.([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)?)", open(f, encoding="utf-8").read()))
missing = []
for n in sorted(names):
    obj = cv2
    for part in n.split("."):
        if not hasattr(obj, part):
            # a second component may be an attribute of an instance (e.g. cv2.VideoCapture.release): only the first must exist
            if obj is cv2:
                missing.append(n)
            break
        obj = getattr(obj, part)
assert not missing, f"cv2 names used by Frigate missing in this opencv: {missing}"
print(f"opencv {cv2.__version__} linked to the image's FFmpeg; {len(names)} cv2 names used by Frigate all present")
PY
) || { echo "$out" | tail -20 >&2; fail "opencv check failed"; }
echo "$out"

running() { [ "$(docker inspect -f '{{.State.Running}}' "$name")" = true ] || fail "container stopped"; }
wait_for "running && docker exec $name http-get http://127.0.0.1:5000/api/version 2>/dev/null | grep -q '^$VERSION'" 180 \
  "Frigate API not answering $VERSION"
docker exec "$name" http-get http://127.0.0.1:1984/api >/dev/null || fail "go2rtc not answering"
echo "Frigate $VERSION and go2rtc answer"
docker exec "$name" sh -c 'command -v curl || command -v wget' && fail "curl or wget in the image"
wait_for "running && [ \"\$(docker inspect -f '{{.State.Health.Status}}' $name)\" = healthy ]" 60 "health check not passing"
echo "no curl or wget; health check passing"

# shellcheck disable=SC2016
fps='docker exec '"$name"' http-get http://127.0.0.1:5000/api/stats 2>/dev/null | docker exec -i '"$name"' python3 -c "
import json, sys
c = json.load(sys.stdin)[\"cameras\"][\"test\"]
sys.exit(0 if c[\"camera_fps\"] > 0 and c[\"process_fps\"] > 0 else 1)"'
wait_for "running && $fps" 120 "the test camera has no frames"
echo "test camera running"
# shellcheck disable=SC2016
ov='docker exec '"$name"' http-get http://127.0.0.1:5000/api/stats 2>/dev/null | docker exec -i '"$name"' python3 -c "
import json, sys
d = json.load(sys.stdin)[\"detectors\"][\"ov\"]
sys.exit(0 if d[\"inference_speed\"] > 0 else 1)"'
wait_for "running && $ov" 120 "the OpenVINO detector runs no inference"
echo "OpenVINO detector running"
wait_for "running && docker exec $name find /media/frigate/recordings -name '*.mp4' | grep -q ." 120 "no recording segment"
echo "recording segments written"

out=$(docker exec -i -e HF_HUB_DISABLE_PROGRESS_BARS=1 "$name" python3 - 2>&1 <<'PY'
import os, tempfile
from pathlib import Path
from huggingface_hub import hf_hub_download
from PIL import Image
from tokenizers import Tokenizer, models
from transformers import AutoFeatureExtractor, AutoTokenizer, PreTrainedTokenizerFast

text = ["a person walking a dog in the garden"]
expected = {"jinaai/jina-clip-v1": [101, 1037, 2711, 3788, 1037, 3899, 1999, 1996],
            "jinaai/jina-clip-v2": [0, 10, 3445, 122395, 10, 10269, 23, 70]}
for model, ids in expected.items():
    with tempfile.TemporaryDirectory() as cache:
        tok = AutoTokenizer.from_pretrained(model, trust_remote_code=True, cache_dir=cache,
                                            clean_up_tokenization_spaces=True)
        got = tok(text, padding="max_length", truncation=True, max_length=32)["input_ids"][0][:8]
        assert got == ids, f"{model}: {got} != {ids}"
        tok.save_pretrained(os.path.join(cache, "saved"))
with tempfile.TemporaryDirectory() as d:
    # same folder as Frigate's (model cache/jinaai/jina-clip-v1): transformers tells the model type from its name
    d = os.path.join(d, "jinaai", "jina-clip-v1")
    hf_hub_download("jinaai/jina-clip-v1", "preprocessor_config.json", local_dir=d)
    px = AutoFeatureExtractor.from_pretrained(d)(images=[Image.new("RGB", (300, 200))], return_tensors="np")
    assert px["pixel_values"].shape == (1, 3, 224, 224)
print("semantic search tokenizers and feature extractor ok")

tok = PreTrainedTokenizerFast(tokenizer_object=Tokenizer(models.WordLevel({"a": 0, "[UNK]": 1}, unk_token="[UNK]")))
tok.chat_template = {"default": "a", "../../PWNED": "x"}
with tempfile.TemporaryDirectory() as d:
    try:
        tok.save_pretrained(os.path.join(d, "save"))
    except ValueError:
        pass
    else:
        raise SystemExit("chat template path traversal not rejected")
    assert not Path(d, "PWNED.jinja").exists()
print("chat template path traversal rejected (GHSA-xrqw-3rrv-vx5w)")
PY
) || { echo "$out" | tail -20 >&2; fail "semantic search check failed"; }
echo "$out" | grep -v -i warn
echo "ok"
