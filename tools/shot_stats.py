#!/usr/bin/env python3
"""分区像素统计：把截图按天花板/墙面/地毯三个水平带做实测。

用法:
  python tools/shot_stats.py docs/shots/L0.png [更多png...]

输出每个文件的三带平均 RGB(0-255)、亮度、黄色占比，以及全图亮度分位数。
分带假设: 上 8-22% 为天花板带，35-70% 为墙面带，78-95% 为地毯带。
"""
import sys
import numpy as np
from PIL import Image

BANDS = {
    "ceiling(8-22%)": (0.08, 0.22),
    "wall(35-70%)": (0.35, 0.70),
    "floor(78-95%)": (0.78, 0.95),
}


def band_stats(arr: np.ndarray, y0: float, y1: float) -> dict:
    h, w, _ = arr.shape
    seg = arr[int(h * y0):int(h * y1), int(w * 0.15):int(w * 0.85)]
    mean = seg.reshape(-1, 3).mean(axis=0)
    lum = (0.2126 * mean[0] + 0.7152 * mean[1] + 0.0722 * mean[2]) / 255.0
    r, g, b = mean
    # 黄色程度: R、G 高且 B 低
    yellowness = (min(r, g) - b) / 255.0
    return {"rgb": (r, g, b), "lum": lum, "yellow": yellowness}


def main(paths: list[str]) -> None:
    for p in paths:
        img = Image.open(p).convert("RGB")
        arr = np.asarray(img, dtype=np.float64)
        print(f"== {p} ({img.width}x{img.height}) ==")
        for name, (y0, y1) in BANDS.items():
            s = band_stats(arr, y0, y1)
            r, g, b = s["rgb"]
            print(f"  {name:16s} RGB=({r:5.1f},{g:5.1f},{b:5.1f}) "
                  f"lum={s['lum']:.3f} yellow={s['yellow']:+.3f}")
        gray = np.dot(arr[..., :3], [0.2126, 0.7152, 0.0722]) / 255.0
        qs = np.percentile(gray, [5, 25, 50, 75, 95])
        print("  全图亮度 p5/p25/p50/p75/p95 = " +
              "/".join(f"{q:.3f}" for q in qs))
        # 过暗/过亮像素占比
        print(f"  过暗(<0.08)={(gray < 0.08).mean() * 100:.1f}%  "
              f"过曝(>0.95)={(gray > 0.95).mean() * 100:.1f}%")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    main(sys.argv[1:])
