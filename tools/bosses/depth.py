#!/usr/bin/env python3
"""Relative depth of a sheet's clay render, for lift.py.

    python3 -I tools/bosses/depth.py MODEL.onnx SHEET x0,y0,x1,y1 OUT.npy [--k 2]

Runs Depth Anything V2 (the ONNX export at huggingface.co/onnx-community/
depth-anything-v2-base, onnx/model.onnx) on the crop, its long side at about
1008 px, and saves its output (relative inverse depth: larger is nearer, up
to an unknown scale and shift) at k times the crop's size, with a grey
preview beside it (OUT.png).
"""

from __future__ import annotations

import argparse

import numpy as np
from PIL import Image


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("model")
    ap.add_argument("sheet")
    ap.add_argument("box")
    ap.add_argument("out")
    ap.add_argument("--k", type=float, default=2.0)
    a = ap.parse_args()
    import onnxruntime as ort

    x0, y0, x1, y1 = map(int, a.box.split(","))
    im = Image.open(a.sheet).convert("RGB").crop((x0, y0, x1, y1))
    W, H = im.size
    f = 1008 / max(W, H)
    w, h = int(round(W * f / 14)) * 14, int(round(H * f / 14)) * 14
    x = np.asarray(im.resize((w, h), Image.BICUBIC), np.float32) / 255
    x = (x - np.array([0.485, 0.456, 0.406])) / np.array([0.229, 0.224, 0.225])
    sess = ort.InferenceSession(a.model, providers=["CPUExecutionProvider"])
    d = sess.run(None, {sess.get_inputs()[0].name: x.transpose(2, 0, 1)[None].astype(np.float32)})[0][0]
    out = (int(round(W * a.k)), int(round(H * a.k)))
    d = np.asarray(Image.fromarray(d.astype(np.float32)).resize(out, Image.BICUBIC))
    np.save(a.out, d)
    v = (d - d.min()) / max(float(d.max() - d.min()), 1e-9)
    Image.fromarray((v * 255).astype(np.uint8)).save(a.out[:-4] + ".png")
    print(f"depth {out[0]}x{out[1]} -> {a.out}")


if __name__ == "__main__":
    main()
