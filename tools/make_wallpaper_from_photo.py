#!/usr/bin/env python3
"""L0 黄壁纸：从 2019 年原始 4chan 照片裁墙面，做无缝平铺。

网上的 CC0 材质库（ambientCG / Poly Haven）没有人字纹壁纸，
后室原图的墙面图案（密集人字纹 + 木纹纸底）只能从原片本身取。

做法：
  1. 裁右墙一块正对镜头的区域（透视最小）
  2. 去光照（除以大尺度模糊），消掉照片的明暗渐变
  3. 按图案整数周期裁剪（X 34px / Y 12px），再偏移半幅 + 羽化，做成无缝
  4. 放大到 1k，轻锐化 + 极细噪声补放大痕迹
  5. 亮度校正到 #C6BC7C 附近（原片偏暗偏绿，是灯光和曝光造成的）
  6. 从亮度差生成法线，AO 从暗部，粗糙度固定 0.9

用法: python tools/make_wallpaper_from_photo.py <原图路径>
输出: assets/textures/yellow_wallpaper_{diff,nor_gl,arm}_1k.jpg
"""
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

SIZE = 1024
# 原片右墙：x 400-620 / y 60-280 是透视最小的一块
CROP = (400, 60, 620, 280)
# 图案周期（自相关实测）
PER_X = 34
PER_Y = 12
# 取整数个周期，保证边缘图案对齐
NX = 6
NY = 16
# 目标底色（原片实测 #95945C，按子代理建议提到 #C6BC7C）
TARGET = np.array([0.776, 0.737, 0.486])

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..",
                   "assets", "textures")


def load_crop(path: str) -> np.ndarray:
    im = Image.open(path).convert("RGB")
    x0, y0, x1, y1 = CROP
    a = np.asarray(im.crop((x0, y0, x1, y1))).astype(np.float64) / 255.0
    # 整数周期裁剪，从左下角起
    h, w = a.shape[:2]
    w2 = min(w, NX * PER_X)
    h2 = min(h, NY * PER_Y)
    return a[h - h2:, w - w2:]


def flatten_light(a: np.ndarray) -> np.ndarray:
    """除以大尺度亮度，消掉照片的光照渐变，只留图案。"""
    lum = a.mean(axis=2)
    low = np.asarray(
        Image.fromarray((np.clip(lum, 0, 1) * 255).astype(np.uint8))
        .filter(ImageFilter.GaussianBlur(28))
    ).astype(np.float64) / 255.0
    low = np.clip(low, 0.05, None)
    return a / low[..., None] * low.mean()


def make_seamless(a: np.ndarray, feather: int = 14) -> np.ndarray:
    """偏移半幅后用羽化掩码混合，把接缝抹平。"""
    h, w = a.shape[:2]
    rolled = np.roll(a, (h // 2, w // 2), axis=(0, 1))
    # 距离最近边界的归一化距离 -> 0 在边界、1 在内部
    yy = np.minimum(np.arange(h), h - 1 - np.arange(h)) / (h * 0.5)
    xx = np.minimum(np.arange(w), w - 1 - np.arange(w)) / (w * 0.5)
    m = np.minimum(yy[:, None], xx[None, :])
    m = np.clip(m / (feather / (h * 0.5)), 0.0, 1.0)
    m = m * m * (3 - 2 * m)
    return a * m[..., None] + rolled * (1 - m[..., None])


def color_match(a: np.ndarray) -> np.ndarray:
    """把整体亮度/色相拉到目标底色，保留图案对比。"""
    lum = a.mean(axis=2)
    # 以中位数为锚，缩放到目标亮度
    med = np.median(lum)
    target_lum = TARGET.mean()
    a = a * (target_lum / max(med, 1e-6))
    # 色相：按通道均值微调
    ch = a.reshape(-1, 3).mean(axis=0)
    a = a * (TARGET / np.clip(ch, 1e-6, None))[None, None, :]
    # 图案对比度压到原片的 85%，避免放大后线条过硬
    a = target_lum + (a - target_lum) * 0.85
    return np.clip(a, 0, 1)


def upsample(a: np.ndarray) -> np.ndarray:
    im = Image.fromarray((a * 255).astype(np.uint8))
    im = im.resize((SIZE, SIZE), Image.LANCZOS)
    im = im.filter(ImageFilter.UnsharpMask(radius=2.2, percent=55, threshold=2))
    out = np.asarray(im).astype(np.float64) / 255.0
    # 补一层极细颗粒，盖住放大的塑料感
    rng = np.random.default_rng(7)
    out += (rng.random(out.shape) - 0.5) * 0.008
    return np.clip(out, 0, 1)


def height_to_normal(h: np.ndarray, strength: float) -> np.ndarray:
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5
    nx = -dx * strength
    ny = dy * strength
    nz = np.ones_like(h)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([(nx / ln) * 0.5 + 0.5, (ny / ln) * 0.5 + 0.5,
                     (nz / ln) * 0.5 + 0.5], axis=-1)


def main() -> None:
    if len(sys.argv) < 2:
        print("usage: make_wallpaper_from_photo.py <OGLevel0.jpg>")
        sys.exit(1)
    a = load_crop(sys.argv[1])
    print("crop", a.shape)
    a = flatten_light(a)
    a = make_seamless(a)
    a = color_match(a)
    a = upsample(a)

    lum = a.mean(axis=2)
    # 图案线比底暗，用亮度差当高度：暗线是凹槽
    hgt = np.clip((lum - lum.min()) / max(lum.max() - lum.min(), 1e-6), 0, 1)
    normal = height_to_normal(hgt, 2.6)
    ao = np.clip(0.82 + hgt * 0.18, 0, 1)
    rough = np.full_like(lum, 0.90)
    arm = np.stack([ao, rough, np.zeros_like(lum)], axis=-1)

    Image.fromarray((a * 255).astype(np.uint8), "RGB").save(
        os.path.join(OUT, "yellow_wallpaper_diff_1k.jpg"), quality=96, subsampling=0)
    Image.fromarray((normal * 255).astype(np.uint8), "RGB").save(
        os.path.join(OUT, "yellow_wallpaper_nor_gl_1k.jpg"), quality=96, subsampling=0)
    Image.fromarray((arm * 255).astype(np.uint8), "RGB").save(
        os.path.join(OUT, "yellow_wallpaper_arm_1k.jpg"), quality=96, subsampling=0)
    print("saved from photo:", CROP, "period", PER_X, "x", PER_Y)


if __name__ == "__main__":
    main()
