"""L0 贴图去低频：保留绒毛/条纹细节，抹掉大块明暗起伏。
密铺时棋盘感来自贴图的低频亮度不均，去掉它就能无缝平铺。
用法（Windows python）：
  py delight.py <输入目录> <输出目录>
"""
import sys
import os
from PIL import Image, ImageFilter
import numpy as np


def delight(path, out_path, blur=96, keep=0.5):
    src = Image.open(path).convert("RGB")
    w, h = src.size
    a = np.asarray(src).astype(np.float32) / 255.0
    low = np.asarray(src.filter(ImageFilter.GaussianBlur(blur))).astype(np.float32) / 255.0
    base = a.reshape(-1, 3).mean(axis=0)
    # keep 是保留的低频比例：1.0 原样，0.0 完全抹平。留一半能保住大块水渍。
    out = a - low * (1.0 - keep) + base * (1.0 - keep)
    out = np.clip(out, 0.0, 1.0)
    img = Image.fromarray((out * 255.0 + 0.5).astype(np.uint8), "RGB")
    img.save(out_path, quality=95, subsampling=0)
    # 边缘差（左右/上下）与邻列基线，判断是否够无缝
    b = out
    lr = np.abs(b[:, 0, :] - b[:, -1, :]).mean()
    tb = np.abs(b[0, :, :] - b[-1, :, :]).mean()
    base_diff = np.abs(b[:, w // 2, :] - b[:, w // 2 + 1, :]).mean()
    print(f"{os.path.basename(path)}: L-R={lr:.4f} T-B={tb:.4f} 邻列基线={base_diff:.4f} base={base}")


if __name__ == "__main__":
    src_dir, dst_dir = sys.argv[1], sys.argv[2]
    os.makedirs(dst_dir, exist_ok=True)
    for name, keep in [("tex_carpet.jpg", 0.45), ("tex_wall.jpg", 0.6)]:
        delight(os.path.join(src_dir, name), os.path.join(dst_dir, name), keep=keep)
