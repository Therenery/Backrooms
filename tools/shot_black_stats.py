#!/usr/bin/env python3
"""纯黑验收：统计截图的 RGB 均值、最大值与非零像素数。

用法:
  python tools/shot_black_stats.py F:/__AI__/tmp/l6_black/L6.png

输出可直接贴进 docs/MAZE.md。依赖 numpy 与 Pillow（与 shot_stats.py 相同）。
"""
from __future__ import annotations

import sys

import numpy as np
from PIL import Image


def main(paths: list[str]) -> None:
    for p in paths:
        img = Image.open(p).convert("RGB")
        a = np.asarray(img, dtype=np.float64)
        flat = a.reshape(-1, 3)
        lum = flat @ np.array([0.2126, 0.7152, 0.0722])
        nonzero = int((flat.max(axis=1) > 0.0).sum())
        print(f"== {p} ({img.width}x{img.height}) ==")
        print("  mean RGB = %.4f / %.4f / %.4f" % tuple(flat.mean(axis=0)))
        print("  max  RGB = %.0f / %.0f / %.0f" % tuple(flat.max(axis=0)))
        print("  min  RGB = %.0f / %.0f / %.0f" % tuple(flat.min(axis=0)))
        print("  luminance mean=%.6f max=%.6f" % (lum.mean(), lum.max()))
        print("  nonzero pixels = %d / %d" % (nonzero, flat.shape[0]))
        qs = np.percentile(lum, [0, 50, 95, 99, 100])
        print("  luminance p0/p50/p95/p99/p100 = " + "/".join("%.3f" % q for q in qs))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    main(sys.argv[1:])
