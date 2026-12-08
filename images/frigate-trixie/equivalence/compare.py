"""Compares two probe.py analyse results (reference first) and the decoded frames of two images, for equivalence.sh.

    compare.py REF_FRAMES TEST_FRAMES REF_RESULT TEST_RESULT

Exits 1 when the tested image differs beyond the tolerances below. Standard library only (runs on the host).
"""
import json
import sys

MIN_SCORE = 0.5      # Frigate's default min_score: a detection at or above it is one Frigate would keep
IOU = 0.85           # a matched detection has the same label and boxes overlapping at least this much
SCORE_DIFF = 0.05    # and scores within this
MOTION_IOU = 0.5
MOTION_MISS = 0.05   # at most this share of motion boxes without a match
SLOWER = 2.0         # mean inference time at most this many times the reference's (CPU timings are noisy)


def iou(a, b):
    x1, y1, x2, y2 = max(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), min(a[3], b[3])
    inter = max(0, x2 - x1) * max(0, y2 - y1)
    union = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
    return inter / union if union > 0 else 1.0


def match(ref, test, ok):
    """Greedy one-to-one matching; returns (pairs, unmatched ref, unmatched test)."""
    left, pairs, missed = list(test), [], []
    for r in ref:
        best = max(((ok(r, t), i) for i, t in enumerate(left)), default=(0, -1))
        if best[0] > 0:
            pairs.append((r, left.pop(best[1])))
        else:
            missed.append(r)
    return pairs, missed, left


def frames(ref_path, test_path):
    meta = [json.load(open(p + ".json")) for p in (ref_path, test_path)]
    if (meta[0]["width"], meta[0]["height"]) != (meta[1]["width"], meta[1]["height"]):
        return [f"decoded size differs: {meta[0]} vs {meta[1]}"], "decoded frames: size differs"
    if meta[0]["frames"] != meta[1]["frames"]:
        return [f"decoded frame count differs: {meta[0]['frames']} vs {meta[1]['frames']}"], "frame count differs"
    size = meta[0]["width"] * meta[0]["height"] * 3 // 2
    differing, worst = 0, 0.0
    with open(ref_path + ".yuv", "rb") as a, open(test_path + ".yuv", "rb") as b:
        for _ in range(meta[0]["frames"]):
            x, y = a.read(size), b.read(size)
            if x != y:
                differing += 1
                worst = max(worst, sum(abs(p - q) for p, q in zip(x, y)) / size)
    line = f"decoded frames: {meta[0]['frames']} at {meta[0]['width']}x{meta[0]['height']}, "
    line += "identical" if not differing else f"{differing} differ (worst mean pixel difference {worst:.3f})"
    return ([f"decoded frames differ by more than 1 on average ({worst:.3f})"] if worst > 1 else []), line


def main(ref_frames, test_frames, ref_result, test_result):
    errors, f_errors = [], None
    f_errors, line = frames(ref_frames, test_frames)
    errors += f_errors
    print(line)
    ref, test = json.load(open(ref_result)), json.load(open(test_result))
    print("reference:", ", ".join(f"{k} {v}" for k, v in ref["versions"].items()))
    print("tested:   ", ", ".join(f"{k} {v}" for k, v in test["versions"].items()))

    total = same = missed = 0
    for r, t in zip(ref["motion"], test["motion"], strict=True):
        total += max(len(r), len(t))
        same += r == t
        pairs, m, extra = match(r, t, lambda a, b: iou(a, b) if iou(a, b) >= MOTION_IOU else 0)
        missed += len(m) + len(extra)
    share = missed / total if total else 0
    print(f"motion: {len(ref['motion'])} frames, {same} with identical boxes, "
          f"{missed} of {total} boxes without a match ({share:.1%})")
    if share > MOTION_MISS:
        errors.append(f"motion boxes without a match: {share:.1%} (limit {MOTION_MISS:.0%})")

    for name, rdet in ref["detectors"].items():
        tdet = test["detectors"][name]
        kept = exact = 0
        lost, gained, worst_score, worst_iou = [], [], 0.0, 1.0
        for i, (rf, tf) in enumerate(zip(rdet["detections"], tdet["detections"], strict=True)):
            for region, (rr, tr) in enumerate(zip(rf, tf)):
                exact += rr == tr
                ok = lambda a, b: iou(a[2:], b[2:]) if a[0] == b[0] and iou(a[2:], b[2:]) >= IOU \
                    and abs(a[1] - b[1]) <= SCORE_DIFF else 0  # noqa: E731
                pairs, m, extra = match(rr, tr, ok)
                for a, b in pairs:
                    kept += a[1] >= MIN_SCORE
                    worst_score, worst_iou = max(worst_score, abs(a[1] - b[1])), min(worst_iou, iou(a[2:], b[2:]))
                lost += [(i, region, d) for d in m if d[1] >= MIN_SCORE]
                gained += [(i, region, d) for d in extra if d[1] >= MIN_SCORE]
        regions = sum(len(f) for f in rdet["detections"])
        print(f"{name} detector: {exact} of {regions} regions identical; {kept} detections at or above "
              f"{MIN_SCORE} matched (largest score difference {worst_score:.4f}, smallest overlap {worst_iou:.3f}); "
              f"{len(lost)} lost, {len(gained)} new; {rdet['ms']} ms reference, {tdet['ms']} ms tested")
        for what, items in (("lost", lost), ("new", gained)):
            for frame, region, d in items[:5]:
                print(f"  {what}: frame {frame} region {region} class {d[0]} score {d[1]}")
        if lost or gained:
            errors.append(f"{name}: {len(lost)} detections lost, {len(gained)} new at or above {MIN_SCORE}")
        if tdet["ms"] > SLOWER * rdet["ms"]:
            errors.append(f"{name}: inference {tdet['ms']:.2f} ms, more than {SLOWER}x the reference's {rdet['ms']} ms")
    for e in errors:
        print("FAIL:", e, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
