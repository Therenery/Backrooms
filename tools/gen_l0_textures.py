#!/usr/bin/env python3
"""L0 贴图生成器：单黄色木屑墙纸 / 潮湿圈绒地毯 / 纸张。

全部无缝（periodic lattice + 环绕绘制），固定随机种子，重跑结果一致。
输出 1k JPG 三通道贴图（diff / nor_gl / arm），放进 assets/textures/ 下。

用法:
  python tools/gen_l0_textures.py [--size 1024]
"""
import argparse
import os

import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TEX = os.path.join(ROOT, "assets", "textures")

RNG = np.random.default_rng(20261026)


# ---------------------------------------------------------------- 基础噪声
def periodic_value_noise(size: int, freq: int, rng) -> np.ndarray:
    """周期性格点值噪声：无缝，双线性插值。freq 必须整除或小于 size。"""
    lattice = rng.random((freq, freq))
    ys = np.linspace(0, freq, size, endpoint=False)
    xs = np.linspace(0, freq, size, endpoint=False)
    y0 = np.floor(ys).astype(int) % freq
    x0 = np.floor(xs).astype(int) % freq
    y1 = (y0 + 1) % freq
    x1 = (x0 + 1) % freq
    fy = (ys - np.floor(ys))[:, None]
    fx = (xs - np.floor(xs))[None, :]
    # smoothstep，去掉双线性的菱形格子感
    fy = fy * fy * (3 - 2 * fy)
    fx = fx * fx * (3 - 2 * fx)
    top = lattice[np.ix_(y0, x0)] * (1 - fx) + lattice[np.ix_(y0, x1)] * fx
    bot = lattice[np.ix_(y1, x0)] * (1 - fx) + lattice[np.ix_(y1, x1)] * fx
    return top * (1 - fy) + bot * fy


def fbm(size: int, base_freq: int, octaves: int, rng, gain=0.5) -> np.ndarray:
    out = np.zeros((size, size))
    amp = 1.0
    total = 0.0
    f = base_freq
    for _ in range(octaves):
        out += periodic_value_noise(size, min(f, size), rng) * amp
        total += amp
        amp *= gain
        f *= 2
    return out / max(total, 1e-6)


def stamp(arr: np.ndarray, cx: int, cy: int, radius: float, value: float,
          soft: float = 1.0) -> None:
    """在 arr 上盖一个软圆（环绕边界，保持无缝）。"""
    n = arr.shape[0]
    r = int(np.ceil(radius * 3))
    yy = np.arange(cy - r, cy + r + 1)
    xx = np.arange(cx - r, cx + r + 1)
    dy = (yy - cy)[:, None]
    dx = (xx - cx)[None, :]
    d2 = (dy * dy + dx * dx) / (radius * radius)
    w = np.exp(-d2 / (2 * soft * soft))
    w[d2 > 16] = 0.0
    yi = yy % n
    xi = xx % n
    np.add.at(arr, (yi[:, None], xi[None, :]), value * w)


def height_to_normal(h: np.ndarray, strength: float) -> np.ndarray:
    """Sobel（环绕），返回 OpenGL 约定（+Y 朝上）的法线贴图 RGB 0..1。"""
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5
    # 图像 y 向下，OpenGL 法线 y 向上 -> 取负
    nx = -dx * strength
    ny = dy * strength
    nz = np.ones_like(h)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([nx / ln, ny / ln, nz / ln], axis=-1) * 0.5 + 0.5


def save_set(folder: str, name: str, diff: np.ndarray, height: np.ndarray,
             rough: np.ndarray, normal_strength: float) -> None:
    d = os.path.join(TEX, folder)
    os.makedirs(d, exist_ok=True)
    diff8 = (np.clip(diff, 0, 1) * 255).astype(np.uint8)
    Image.fromarray(diff8, "RGB").save(
        os.path.join(d, f"{name}_diff_1k.jpg"), quality=95, subsampling=0)
    nor8 = (height_to_normal(height, normal_strength) * 255).astype(np.uint8)
    Image.fromarray(nor8, "RGB").save(os.path.join(d, f"{name}_nor_gl_1k.jpg"),
                                      quality=95, subsampling=0)
    ao = np.ones_like(rough)
    arm = np.stack([ao, np.clip(rough, 0, 1), np.zeros_like(rough)], axis=-1)
    Image.fromarray((arm * 255).astype(np.uint8), "RGB").save(
        os.path.join(d, f"{name}_arm_1k.jpg"), quality=95, subsampling=0)


# ---------------------------------------------------------------- 墙纸
def make_wallpaper(size: int) -> None:
    rng = np.random.default_rng(1001)
    # 单黄色底：目标 albedo ≈ #C9AC5B（乘材质 tint 后落在病态单黄）
    base = np.array([0.795, 0.690, 0.395])

    # 1) 大尺度涂胶不匀（±3.5%），尺度约 1/4 幅面 -> 2 米里两个起伏，不会成迷彩
    mottle = fbm(size, 2, 3, rng) - 0.5
    shade = 1.0 + mottle * 0.07

    # 2) 木屑纸的碎屑：几千个 1~3px 的椭圆，亮度 ±7%
    chips = np.zeros((size, size))
    n_chip = int(size * size / 260)
    for _ in range(n_chip):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        r = rng.uniform(0.7, 1.9)
        stamp(chips, cx, cy, r, rng.uniform(-0.07, 0.09), soft=0.55)

    # 3) 纸纤维：极细的横向丝纹
    fiber = fbm(size, 64, 2, rng) - 0.5
    fiber = fiber * 0.05

    # 4) 印刷竖条：壁纸卷的印刷方向，非常淡的竖向条纹（周期 24px ≈ 4.7cm）
    xs = np.arange(size)
    stripe = np.sin(xs / size * np.pi * 2 * (size / 24.0)) * 0.012

    lum = shade + chips + fiber
    lum = np.clip(lum, 0.0, None)
    diff = base[None, None, :] * lum[:, :, None]
    diff *= (1.0 + stripe)[None, :, None]

    # 5) 纸卷拼缝：贴图 x=0 处一条 1px 暗缝 + 右侧 1px 微亮，平铺后每 2 米一条
    diff[:, 0, :] *= 0.86
    diff[:, 1, :] *= 0.95
    diff[:, 2, :] *= 1.03

    # 6) 渗漏水痕：从上方挂下来的竖向湿痕，边缘柔和、越往下越淡。
    #    只沿 x 周期化，平铺时左右接缝处不会断成两截。
    ys = np.arange(size)[:, None]
    fade = np.clip(1.0 - ys / float(size), 0.0, 1.0) ** 1.6
    streak = np.zeros((size, size))
    for _ in range(5):
        cx = int(rng.integers(0, size))
        w = rng.uniform(size * 0.018, size * 0.055)
        d = np.minimum((xs - cx) % size, (cx - xs) % size).astype(np.float64)
        prof = np.exp(-(d * d) / (2.0 * w * w))
        # 水痕本身也不均匀：叠一层低频，避免变成一根干净的渐变条
        wob = 0.75 + (fbm(size, 16, 2, rng) - 0.5) * 0.5
        streak += prof[None, :] * fade * rng.uniform(0.35, 0.9) * wob
    streak = np.clip(streak, 0.0, 1.0)

    # 7) 霉斑：成簇的深绿褐斑点，偏爱纸卷拼缝与贴图下缘（潮气先从那两处起）
    mold = np.zeros((size, size))
    for _ in range(8):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        r = rng.uniform(size * 0.008, size * 0.028)
        stamp(mold, cx, cy, r, rng.uniform(0.25, 0.80), soft=1.15)
    # 细颗粒：霉斑不是一块平滑的圆，边缘要碎
    grain = fbm(size, 160, 2, rng) - 0.5
    mold = np.clip(mold * (0.80 + grain * 1.1), 0.0, 1.0)
    # 拼缝附近加重（x=0 处环绕）
    seam_d = np.minimum(xs, size - xs).astype(np.float64) / float(size)
    seam_w = np.exp(-(seam_d * seam_d) / (2.0 * 0.05 * 0.05))
    mold = np.clip(mold * (0.45 + 0.75 * seam_w[None, :]), 0.0, 1.0)

    # 8) 墙面磨损：齐腰高的横向擦痕带 + 几道浅色刮痕
    wear_y = np.exp(-((ys - size * 0.72) ** 2) / (2.0 * (size * 0.055) ** 2))
    wear = wear_y * (0.05 + (fbm(size, 48, 2, rng) - 0.5) * 0.06)
    scuff = np.zeros((size, size))
    for _ in range(18):
        cy = int(rng.integers(int(size * 0.55), int(size * 0.85)))
        cx = int(rng.integers(0, size))
        ln = int(rng.uniform(size * 0.03, size * 0.10))
        stamp(scuff, cx, cy, rng.uniform(1.0, 2.4), rng.uniform(0.05, 0.12), soft=0.5)
        for k in range(ln):
            x = (cx + k) % size
            stamp(scuff, x, cy + int(rng.normal(0, 0.6)), 0.9,
                  rng.uniform(0.02, 0.06), soft=0.4)
    scuff = np.clip(scuff, 0.0, 1.0)

    # --- 合成：先水痕压暗去饱和，再叠霉斑（偏绿褐），最后擦痕提亮 ---
    diff *= (1.0 - streak[..., None] * 0.17)
    diff[..., 2] *= (1.0 - streak * 0.06)
    diff[..., 0] *= (1.0 - mold * 0.30)
    diff[..., 1] *= (1.0 - mold * 0.20)
    diff[..., 2] *= (1.0 - mold * 0.44)
    diff += (mold * 0.010)[..., None]          # 霉斑带一点黄褐的脏色
    diff *= (1.0 - wear[..., None])
    diff += (scuff * 0.10)[..., None]

    # 高度场：碎屑 + 纤维 + 拼缝凹槽；霉斑与起翘处再压一点
    h = chips * 1.4 + fiber * 3.0 + mottle * 0.35
    h -= streak * 0.35
    h -= mold * 0.55
    h -= scuff * 0.30
    h[:, 0] -= 0.55
    h = h - h.min()
    h = h / max(h.max(), 1e-6)

    rough = 0.88 + (fbm(size, 32, 2, rng) - 0.5) * 0.05
    # 水痕是湿的，粗糙度往下掉一档；霉斑表面更哑
    rough = rough * (1.0 - streak * 0.30) + mold * 0.04
    save_set("wallpaper", "l0_wallpaper", diff, h, np.clip(rough, 0.0, 1.0), 2.2)


# ---------------------------------------------------------------- 地毯
def make_carpet(size: int) -> None:
    rng = np.random.default_rng(2002)
    # 脏黄棕：比墙纸暗一档、偏红一点
    base = np.array([0.625, 0.520, 0.268])

    # 1) 圈绒：短绒圈叠加，形成有方向的绒面（不是均匀噪点）
    pile = np.zeros((size, size))
    n_loop = int(size * size / 26)
    for _ in range(n_loop):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        stamp(pile, cx, cy, rng.uniform(1.6, 3.4),
              rng.uniform(-0.30, 0.38), soft=0.85)

    # 2) 纤维走向：横向拉长的细噪声，让绒面有倒伏方向
    fdir = fbm(size, 128, 2, rng) - 0.5
    fdir = np.repeat(fdir, 1, axis=0)
    fdir = (fdir + np.roll(fdir, 1, axis=1) + np.roll(fdir, 2, axis=1)) / 3.0

    # 3) 踩踏磨损：低频大块，幅度 ±5%
    wear = fbm(size, 3, 3, rng) - 0.5

    # 4) 潮湿水渍：几块大而软的区域，压暗 + 去饱和，边缘留一圈"水痕"
    damp = np.zeros((size, size))
    for _ in range(5):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        r = rng.uniform(size * 0.10, size * 0.22)
        stamp(damp, cx, cy, r, rng.uniform(0.55, 0.9), soft=1.6)
    damp = np.clip(damp, 0.0, 1.0)
    damp = np.clip(damp * 0.85 + (fbm(size, 8, 2, rng) - 0.5) * 0.12, 0.0, 1.0)
    rim = np.clip(damp - np.roll(np.roll(damp, 3, axis=0), 3, axis=1), 0, 1)

    # 5) 踩踏走道：两条被踩实的暗带，上面再叠高频绒面噪声，避免变成均匀灰条
    xx = np.arange(size)[None, :].astype(np.float64)
    yy = np.arange(size)[:, None].astype(np.float64)
    # lane 必须先是完整的 size×size 数组：xx 只有 (1,size)、yy 只有 (size,1)，
    # 直接拿 xx 的广播结果做 += 会得到 (1,size)，和 yy 那一项广播失败。
    lane = np.zeros((size, size), dtype=np.float64)
    lane += np.exp(-((xx - size * 0.46) ** 2) / (2.0 * (size * 0.10) ** 2))
    lane += np.exp(-((yy - size * 0.58) ** 2) / (2.0 * (size * 0.085) ** 2)) * 0.8
    lane *= 0.55 + (fbm(size, 24, 2, rng) - 0.5) * 0.9
    lane = np.clip(lane, 0.0, 1.0)

    # 6) 霉斑：潮气积在走道和墙脚，霉点只长在水渍边缘与走道里
    mold = np.zeros((size, size))
    for _ in range(8):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        r = rng.uniform(size * 0.010, size * 0.040)
        stamp(mold, cx, cy, r, rng.uniform(0.25, 0.80), soft=1.25)
    mold = np.clip(mold * (0.75 + (fbm(size, 160, 2, rng) - 0.5) * 1.2), 0.0, 1.0)
    mold *= np.clip(damp * 0.85 + lane * 0.35 + 0.15, 0.0, 1.0)
    mold = np.clip(mold, 0.0, 1.0)

    lum = 1.0 + pile * 0.55 + fdir * 0.22 + wear * 0.10
    lum *= (1.0 - lane * 0.10)
    diff = base[None, None, :] * lum[:, :, None]
    # 水渍：暗、偏冷、边缘更深
    diff *= (1.0 - damp[..., None] * 0.34)
    diff[..., 2] *= (1.0 - damp * 0.10)
    diff *= (1.0 - rim[..., None] * 0.22)
    # 霉斑：偏墨绿，红通道压得最狠
    diff[..., 0] *= (1.0 - mold * 0.36)
    diff[..., 1] *= (1.0 - mold * 0.24)
    diff[..., 2] *= (1.0 - mold * 0.46)

    h = pile * 0.9 + fdir * 0.6
    h = h - h.min()
    h = h / max(h.max(), 1e-6)
    h = h * (1.0 - damp * 0.55 - lane * 0.18 - mold * 0.10)

    # 湿地毯：水渍处粗糙度掉到 0.55，干处 0.95；霉斑表面是哑的
    rough = 0.95 - damp * 0.40 + mold * 0.05
    save_set("carpet", "l0_carpet", diff, np.clip(h, 0.0, 1.0),
             np.clip(rough, 0.0, 1.0), 3.6)


# ---------------------------------------------------------------- 纸张
# ---------------------------------------------------------------- 吊顶
def make_ceiling(size: int) -> None:
    """矿棉吸音板。2.4 米一循环，里面是 4×4 块 0.6 米板。

    旧贴图（ambientCG OfficeCeiling003）把四盏荧光灯盘**画死在图里**，
    2.4 米一铺，整层天花板每隔几米就出现一块不会发光的淡绿"灯盘"——
    玩家看到的就是"灯盘像白塑料"。这里只留板和缝，灯盘交给真几何。
    """
    rng = np.random.default_rng(4004)
    base = np.array([0.905, 0.900, 0.870])
    n_tile = 4
    tile_px = size // n_tile

    # 每块板一个轻微不同的亮度（矿棉板批次色差）
    tile_var = 1.0 + (rng.random((n_tile, n_tile)) - 0.5) * 0.035
    tvar = np.repeat(np.repeat(tile_var, tile_px, axis=0), tile_px, axis=1)

    # 板面孔隙：细密的针孔，不是噪点
    holes = np.zeros((size, size))
    n_hole = int(size * size / 220)
    for _ in range(n_hole):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        stamp(holes, cx, cy, rng.uniform(0.6, 1.4), -rng.uniform(0.10, 0.26), soft=0.6)

    # 板面起伏（矿棉板不是玻璃）
    wav = (fbm(size, 12, 3, rng) - 0.5) * 0.05
    lum = tvar * (1.0 + holes + wav)

    # 渗水渍：矿棉板被楼上漏水泡过的黄褐洇痕，边缘有一圈干涸的水线。
    # 只做 3 块，且随机分布；2.4 米一铺后不会每块板都带渍。
    xs = np.arange(size)
    water = np.zeros((size, size))
    for _ in range(3):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        r = rng.uniform(size * 0.10, size * 0.24)
        stamp(water, cx, cy, r, rng.uniform(0.55, 0.95), soft=1.5)
    water = np.clip(water, 0.0, 1.0)
    water = np.clip(water * 0.90 + (fbm(size, 6, 2, rng) - 0.5) * 0.10, 0.0, 1.0)
    rim = np.clip(water - np.roll(np.roll(water, 2, axis=0), 2, axis=1), 0.0, 1.0)

    # 霉斑：只长在水渍边缘和板缝里。矿棉板受潮后霉点沿缝成串，不是均匀噪点。
    mold = np.zeros((size, size))
    for _ in range(9):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        r = rng.uniform(size * 0.006, size * 0.024)
        stamp(mold, cx, cy, r, rng.uniform(0.25, 0.80), soft=1.1)
    mold = np.clip(mold * (0.75 + (fbm(size, 150, 2, rng) - 0.5) * 1.2), 0.0, 1.0)
    seam_d = np.minimum(xs % tile_px, tile_px - (xs % tile_px)).astype(np.float64) / float(tile_px)
    seam_w = np.exp(-(seam_d * seam_d) / (2.0 * 0.06 * 0.06))
    mold *= np.clip(water * 0.7 + seam_w[None, :] * 0.25 + 0.06, 0.0, 1.0)
    mold = np.clip(mold, 0.0, 1.0)

    # 磨损：检修时手摸、工具碰出的灰黑擦痕，集中在几块板上。
    wear = np.zeros((size, size))
    for _ in range(10):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        stamp(wear, cx, cy, rng.uniform(size * 0.008, size * 0.030),
              rng.uniform(0.03, 0.09), soft=0.7)
    wear = np.clip(wear, 0.0, 1.0)

    diff = base[None, None, :] * lum[:, :, None]
    # 水渍压暗、去蓝；水线边缘再深一档
    diff *= (1.0 - water[..., None] * 0.12)
    diff[..., 2] *= (1.0 - water * 0.15)
    diff *= (1.0 - rim[..., None] * 0.08)
    # 霉斑偏绿褐
    diff[..., 0] *= (1.0 - mold * 0.22)
    diff[..., 1] *= (1.0 - mold * 0.14)
    diff[..., 2] *= (1.0 - mold * 0.32)
    diff += (mold * 0.008)[..., None]
    diff *= (1.0 - wear[..., None])
    # 4×4 板缝：T 型龙骨在贴图里是一条 2px 的浅灰槽
    for i in range(n_tile):
        o = i * tile_px
        diff[o:o + 2, :, :] *= 0.86
        diff[:, o:o + 2, :] *= 0.86

    h = holes * 1.6 + wav * 2.0 - water * 0.35 - mold * 0.45 - wear * 0.20
    h = h - h.min()
    h = h / max(h.max(), 1e-6)
    for i in range(n_tile):
        o = i * tile_px
        h[o:o + 3, :] = 0.0
        h[:, o:o + 3] = 0.0

    rough = 0.94 + (fbm(size, 20, 2, rng) - 0.5) * 0.04
    rough = rough * (1.0 - water * 0.28) + mold * 0.03
    save_set("ceiling", "l0_ceiling", diff, h, np.clip(rough, 0.0, 1.0), 1.4)


# ---------------------------------------------------------------- 纸张
def make_paper(size: int) -> None:
    rng = np.random.default_rng(3003)
    base = np.array([0.905, 0.885, 0.840])

    fiber = fbm(size, 96, 2, rng) - 0.5
    mottle = fbm(size, 4, 3, rng) - 0.5
    lum = 1.0 + fiber * 0.045 + mottle * 0.035

    # 边缘泛黄（纸张放久了）
    yy, xx = np.mgrid[0:size, 0:size]
    edge = np.minimum(np.minimum(xx, size - 1 - xx), np.minimum(yy, size - 1 - yy))
    edge = np.clip(edge / (size * 0.10), 0.0, 1.0)
    yellow = 1.0 - edge
    lum = lum * (1.0 - yellow * 0.06)

    diff = base[None, None, :] * lum[:, :, None]
    diff[..., 2] *= (1.0 - yellow * 0.14)

    # 几处咖啡渍 / 指印
    stain = np.zeros((size, size))
    for _ in range(4):
        cx = int(rng.integers(0, size))
        cy = int(rng.integers(0, size))
        stamp(stain, cx, cy, rng.uniform(size * 0.04, size * 0.10),
              rng.uniform(0.5, 0.9), soft=1.2)
    ring = np.clip(stain - np.roll(np.roll(stain, 2, axis=0), 2, axis=1), 0, 1)
    diff *= (1.0 - stain[..., None] * 0.10)
    diff[..., 0] *= (1.0 - ring * 0.10)
    diff *= (1.0 - ring[..., None] * 0.08)

    h = fiber * 0.6 + mottle * 0.2
    h = (h - h.min()) / max(h.max() - h.min(), 1e-6)
    rough = 0.90 + (fbm(size, 24, 2, rng) - 0.5) * 0.06
    rough = rough * (1.0 - stain * 0.18)
    save_set("paper", "l0_paper", diff, h, rough, 0.9)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=1024)
    args = ap.parse_args()
    make_wallpaper(args.size)
    make_carpet(args.size)
    make_ceiling(args.size)
    make_paper(args.size)
    print("l0 textures written to", os.path.normpath(TEX))


if __name__ == "__main__":
    main()
