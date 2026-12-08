"""Runs inside a Frigate image (python3 -I probe.py ..., with /opt/frigate on sys.path) for equivalence.sh.

    probe.py decode VIDEO FPS OUT        decode VIDEO with the FFmpeg Frigate uses, as Frigate does for detection
                                         (raw yuv420p at FPS); OUT.yuv and OUT.json (width, height, frames)
    probe.py analyse FRAMES DEVICE OUT   run Frigate's motion detector and its OpenVINO (on DEVICE) and CPU (TFLite)
                                         detectors on FRAMES.yuv; OUT.json

Frigate's own classes do the work (config parsing, ImprovedMotionDetector, LocalObjectDetector, create_tensor_input),
so what differs between two images is what their libraries do with the same code.
"""
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, "/opt/frigate")

import numpy as np  # noqa: E402

from frigate.config import FrigateConfig  # noqa: E402

THRESHOLD = 0.3  # below Frigate's own (0.4 to keep a detection, 0.5 default min_score): near misses are compared too


# each detector with its own model: Frigate 0.18 takes the model at the root of the config only
DETECTORS = {
    "ov": ({"type": "openvino"}, {
        "width": 300, "height": 300, "input_tensor": "nhwc", "input_pixel_format": "bgr",
        "path": "/openvino-model/ssdlite_mobilenet_v2.xml", "labelmap_path": "/openvino-model/coco_91cl_bkgr.txt"}),
    "cpu": ({"type": "cpu", "num_threads": 2}, None),  # Frigate's default model, /cpu_model.tflite
}


def config(width: int, height: int, device: str = "CPU", detector: str = "cpu") -> FrigateConfig:
    det, model = DETECTORS[detector]
    if det["type"] == "openvino":
        det = {**det, "device": device}
    return FrigateConfig.parse_object({
        "mqtt": {"enabled": False},
        "detectors": {detector: det},
        **({"model": model} if model else {}),
        "cameras": {"probe": {
            "ffmpeg": {"inputs": [{"path": "rtsp://127.0.0.1:8554/probe", "roles": ["detect"]}]},
            "detect": {"width": width, "height": height, "fps": 5},
        }},
    })


def decode(video: str, fps: str, out: str) -> None:
    ffmpeg_config = config(1, 1).ffmpeg
    ffmpeg = ffmpeg_config.ffmpeg_path
    probe = subprocess.run([ffmpeg_config.ffprobe_path, "-v", "error", "-select_streams", "v:0",
                            "-show_entries", "stream=width,height", "-of", "csv=p=0", video],
                           capture_output=True, text=True, check=True).stdout.strip().split(",")
    width, height = int(probe[0]), int(probe[1])
    with open(out + ".yuv", "wb") as f:
        subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-threads", "1", "-i", video, "-an",
                        "-vf", f"fps={fps}", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"], stdout=f, check=True)
    frames = os.path.getsize(out + ".yuv") // (width * height * 3 // 2)
    json.dump({"ffmpeg": ffmpeg, "width": width, "height": height, "frames": frames}, open(out + ".json", "w"))


def analyse(frames: str, device: str, out: str) -> None:
    from frigate.motion.improved_motion import ImprovedMotionDetector
    from frigate.object_detection.base import LocalObjectDetector
    from frigate.util.object import create_tensor_input

    meta = json.load(open(frames + ".json"))
    width, height, count = meta["width"], meta["height"], meta["frames"]
    cam = config(width, height).cameras["probe"]
    shape = cam.frame_shape_yuv
    raw = np.fromfile(frames + ".yuv", np.uint8).reshape(count, *shape)

    motion = ImprovedMotionDetector(cam.frame_shape, cam.motion, cam.detect.fps)
    side = min(width, height)  # Frigate's regions are square: the two that cover the frame, as fixed regions
    regions = [(0, 0, side, side), (width - side, height - side, width, height)]
    result = {"versions": versions(), "motion": [], "detectors": {}}
    for f in raw:
        result["motion"].append([list(map(int, b)) for b in motion.detect(f)])
    for name in DETECTORS:
        det_cfg = config(width, height, device, name).detectors[name]
        detector = LocalObjectDetector(detector_config=det_cfg)
        rows, times = [], []
        for f in raw:
            frame_rows = []
            for region in regions:
                tensor = create_tensor_input(f, det_cfg.model, region)
                start = time.perf_counter()
                raw_det = detector.detect_raw(tensor)
                times.append(time.perf_counter() - start)
                frame_rows.append([[int(d[0]), round(float(d[1]), 5), *[round(float(v), 5) for v in d[2:6]]]
                                   for d in raw_det if d[1] >= THRESHOLD])
            rows.append(frame_rows)
        times = sorted(times)[len(times) // 10:]  # drop the warm-up tail: first inferences compile and allocate
        result["detectors"][name] = {"model": det_cfg.model.path, "detections": rows,
                                     "ms": round(1000 * sum(times) / len(times), 2)}
    json.dump(result, open(out + ".json", "w"))


def versions() -> dict:
    from importlib import metadata
    names = ["numpy", "scipy", "openvino", "opencv-python-headless", "opencv", "ai-edge-litert", "tflite-runtime"]
    found = {"python": sys.version.split()[0]}
    for n in names:
        try:
            found[n] = metadata.version(n)
        except metadata.PackageNotFoundError:
            pass
    return found


if __name__ == "__main__":
    mode, *args = sys.argv[1:]
    {"decode": decode, "analyse": analyse}[mode](*args)
