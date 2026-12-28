#!/usr/bin/env python3
"""Generate compact Windows animation calibration from the mobile sources."""
import argparse
import json
from pathlib import Path
import re
HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
CATS = ROOT / "mobile/assets/images/v2/cats"
WIDGETS = ROOT / "mobile/lib/core/widgets"
NUM = r"-?(?:\d+(?:\.\d*)?|\.\d+)"
OFFSET = rf"Offset\(({NUM}),\s*({NUM})\)"


def xy(s, name):
    m = re.search(rf"\b{name}:\s*" + OFFSET, s)
    if not m:
        raise ValueError(name)
    return list(map(float, m.groups()))


def val(s, name, fallback=None):
    m = re.search(rf"\b{name}:\s*({NUM})", s)
    if not m and fallback is None:
        raise ValueError(name)
    return float(m[1]) if m else fallback


def region(s):
    return {"center": xy(s, "center"), "rx": val(s, "rx"), "ry": val(s, "ry")}


def block(s, name, kind):
    m = re.search(rf"\b{name}:\s*{kind}\((.*)\),", s)
    if not m:
        raise ValueError(name)
    return m[1]


def profile(block_text):
    ears = []
    for name in ("leftEar", "rightEar"):
        s = block(block_text, name, "CatEarGeometry")
        ears.append({"base": xy(s, "base"), "tip": xy(s, "tip"), "radius": val(s, "radius")})
    tail = block(block_text, "tail", "CatTailGeometry")
    paws = re.search(r"paws:\s*\[(.*?)\]", block_text, re.S)[1]
    return {
        "ears": ears,
        "tail": {"root": xy(tail, "root"), "mid": xy(tail, "mid"), "tip": xy(tail, "tip"),
                 "radius": val(tail, "radius"), "swing": val(tail, "maxSwingNorm")},
        "paws": [region(x) for x in re.findall(r"CatSoftRegion\(([^\n]+)\),\s*(?:\n|$)", paws)],
        "face": region(block(block_text, "faceCore", "CatSoftRegion")),
        "belly": region(block(block_text, "chestBelly", "CatSoftRegion")),
        "back": region(block(block_text, "back", "CatSoftRegion")),
        "anchor": xy(block_text, "contactAnchorNorm"),
        "ear_scale": val(block_text, "earBendScale", 1),
    }


def generate():
    text = (WIDGETS / "cat_soft_mesh.dart").read_text()
    out = {}
    for breed, data in re.findall(r"^    '([^']+)': const CatPoseProfile\(\n(.*?)^    \),", text, re.M | re.S):
        pose = re.search(r"pose: CatMeshPose\.(home|study)", data)[1]
        out[f"{breed}_{pose}"] = profile(data)
    if len(out) != 10:
        raise ValueError("expected 10 live mobile calibrations")
    orange = json.loads((CATS / "orange_rig/rig_meta.json").read_text())
    others = json.loads((CATS / "breed_rig/rig_meta.json").read_text())
    spec = (WIDGETS / "cat_orange_alive_rig.dart").read_text()
    amplitudes = list(zip(*[list(map(float, re.findall(rf"{name}: ({NUM}),", spec.split("static final Map")[0]))) for name in ("maxGazeX", "maxGazeY", "lashWidth")]))
    if len(amplitudes) != 4:
        raise ValueError("expected 4 orange eye constants")
    for pi, pose in enumerate(("home", "study")):
        eyes = []
        for ei, side in enumerate(("left", "right")):
            raw = orange[pose][side + "_eye"]
            gx, gy, lash = amplitudes[2*pi+ei]
            eyes.append({"stem": f"orange_rig/{pose}_eye_{side}", "box": raw["box"], "center": raw["center"],
                         "min_y": raw["ey_min"], "max_y": raw["ey_max"], "left": raw["left_corner"], "right": raw["right_corner"],
                         "ink": raw["ink_rgb"], "lash": lash, "gaze_x": gx, "gaze_y": gy,
                         "mask": raw["mask_poly"], "cover": raw["cover_poly"]})
        out["orange_"+pose]["eyes"] = eyes
    for key, eyes in others.items():
        out[key]["eyes"] = [{"stem": "breed_rig/" + e["stem"], "box": e["box"], "center": e["center"], "min_y": e["eyMin"],
                             "max_y": e["eyMax"], "left": e["leftCorner"], "right": e["rightCorner"], "ink": e["inkColor"],
                             "lash": e["lashWidth"], "gaze_x": e["maxGazeX"], "gaze_y": e["maxGazeY"],
                             "mask": e["maskPoly"], "cover": e["coverPoly"]} for e in eyes]
    if any(len(v["eyes"]) != 2 or len(v["paws"]) < 2 for v in out.values()):
        raise ValueError("incomplete calibration")
    return json.dumps(out, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n"


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--check", action="store_true")
    a = p.parse_args()
    target = HERE / "rig_data.json"
    content = generate()
    if a.check:
        if target.read_text() != content:
            raise SystemExit("Windows rig data stale: regenerate from mobile")
    else:
        target.write_text(content, encoding="utf-8")
