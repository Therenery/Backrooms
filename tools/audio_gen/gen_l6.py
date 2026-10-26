#!/usr/bin/env python3
"""Level 6 听觉导航素材合成（全部程序生成，无第三方素材，CC0）。

生成到 assets/audio/l6/：
  guide_waves.ogg    24s 循环：极轻的风声 + 远处海浪冲刷，指向 +X 出口
  wall_friction.ogg   3s 循环：高频颗粒，贴墙时按距离与步速调制
  scuttle_1.ogg      0.8s      ：抓挠/爬行的细小敲击簇
  whisper_1.ogg      3.0s      ：无词义的耳语
  scratch_1.ogg      1.2s      ：指甲刮过混凝土

为什么另写一套：
  · 现有 amb/low_* 是低频嗡鸣，做不出"贴近墙面"的高频触感；
  · 现有 entity/step_* 太像重脚步，抓挠需要更密集、更轻的碎响；
  · 项目要求不引入版权素材，因此全部用 numpy 合成后交给 ffmpeg 编 Ogg。

循环素材用 crossfade 把尾部接到头部，避免 Ogg 循环点的爆音。
用法：
  python tools/audio_gen/gen_l6.py
环境变量 FF 可覆盖 ffmpeg 路径。
"""
from __future__ import annotations

import os
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "audio" / "l6"
TMP = Path("F:/__AI__/tmp/backrooms_l6_audio")
FF = os.environ.get(
    "FF",
    "F:/__AI__/tools/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe",
)


def sigmoid(z: np.ndarray) -> np.ndarray:
    """数值稳定的 logistic，避免大参数 exp 溢出。"""
    return 1.0 / (1.0 + np.exp(-np.clip(z, -60.0, 60.0)))


def band_noise(n: int, rng: np.random.Generator, lo: float, hi: float,
               tilt: float = 0.0) -> np.ndarray:
    """FFT 塑形的噪声。边缘用 logistic 过渡，避免砖墙滤波的振铃。"""
    x = rng.normal(0.0, 1.0, n)
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    lo = max(1.0, lo)
    hi = min(SR * 0.49, hi)
    e_lo = max(lo * 0.10, 4.0)
    e_hi = max(hi * 0.10, 4.0)
    mask = sigmoid((freqs - lo) / e_lo)
    mask *= sigmoid((hi - freqs) / e_hi)
    if tilt != 0.0:
        mask *= (freqs + 1.0) ** tilt
    y = np.fft.irfft(spec * mask, n)
    return y / max(np.std(y), 1e-9)


def loop_crossfade(x: np.ndarray, n_loop: int, fade: int) -> np.ndarray:
    """把 x[n_loop:n_loop+fade] 交叠到 x[:fade]，让循环点连续。

    交叠后 out[0] 取 x[n_loop]，out[n_loop-1] 是 x[n_loop-1]，
    两者在原始噪声里相邻，因此接缝没有跳变。
    """
    out = x[:n_loop].copy()
    if fade <= 0:
        return out
    w = np.linspace(0.0, 1.0, fade, endpoint=False)
    out[:fade] = x[:fade] * w + x[n_loop:n_loop + fade] * (1.0 - w)
    return out


def normalize(x: np.ndarray, peak_db: float) -> np.ndarray:
    peak = max(float(np.max(np.abs(x))), 1e-9)
    target = 10.0 ** (peak_db / 20.0)
    return x * (target / peak)


def write_wav(path: Path, x: np.ndarray) -> None:
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def encode(wav: Path, ogg: Path) -> None:
    ogg.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [FF, "-hide_banner", "-loglevel", "error", "-y",
         "-i", str(wav), "-c:a", "libvorbis", "-q:a", "6", str(ogg)],
        check=True,
    )
    print(f"  -> {ogg.relative_to(ROOT)} ({ogg.stat().st_size / 1024:.1f} KB)")


def make_guide() -> np.ndarray:
    """24s 循环：低频风压 + 中频气流 + 缓慢的海浪冲刷。"""
    rng = np.random.default_rng(0x6C36574)
    n_loop = int(SR * 24.0)
    fade = int(SR * 1.5)
    n = n_loop + fade
    t = np.arange(n) / SR
    low = band_noise(n, rng, 28.0, 170.0)
    mid = band_noise(n, rng, 150.0, 1100.0)
    hi = band_noise(n, rng, 700.0, 5200.0)
    # 风压起伏：周期不整除 24s 也没关系，循环点由 crossfade 抹平。
    env = 0.58 + 0.24 * np.sin(2.0 * np.pi * t / 8.0) \
        + 0.12 * np.sin(2.0 * np.pi * t / 3.7 + 1.2)
    # 海浪：7.5s 一次的宽冲刷，叠在风声下面。
    wash = np.clip(0.5 + 0.5 * np.sin(2.0 * np.pi * t / 7.5 - 1.2), 0.0, 1.0) ** 3
    x = 0.52 * low * env + 0.26 * mid * env
    x += hi * (0.08 * (0.4 + 0.6 * wash) + 0.20 * wash * env)
    x += 0.045 * np.sin(2.0 * np.pi * 46.0 * t) * (0.5 + 0.5 * np.sin(2.0 * np.pi * t / 6.0))
    return normalize(loop_crossfade(x, n_loop, fade), -9.0)


def make_wall_friction() -> np.ndarray:
    """3s 循环：高频颗粒 + 两层颤动，像衣物/装备擦过冷混凝土。"""
    rng = np.random.default_rng(0x51A6F21)
    n_loop = int(SR * 3.0)
    fade = int(SR * 0.6)
    n = n_loop + fade
    t = np.arange(n) / SR
    hi = band_noise(n, rng, 1600.0, 7200.0)
    body = band_noise(n, rng, 700.0, 2800.0)
    flutter = 0.30 + 0.70 * np.sqrt(
        np.abs(np.sin(2.0 * np.pi * 5.7 * t + 0.4) *
               np.sin(2.0 * np.pi * 9.3 * t + 1.7)))
    x = (0.72 * hi + 0.22 * body) * flutter
    return normalize(loop_crossfade(x, n_loop, fade), -8.0)


def make_scuttle() -> np.ndarray:
    """0.8s：十几下极轻的细碎敲击，像很多小脚在混凝土上跑。"""
    rng = np.random.default_rng(0x5C0771E)
    n = int(SR * 0.8)
    x = np.zeros(n)
    count = 16
    times = np.sort(rng.uniform(0.01, 0.72, count))
    for i, t0 in enumerate(times):
        start = int(t0 * SR)
        length = int(rng.uniform(0.008, 0.022) * SR)
        if start + length >= n:
            continue
        m = np.arange(length) / SR
        burst = rng.normal(0.0, 1.0, length) * np.exp(-m / 0.0045)
        ping = np.sin(2.0 * np.pi * rng.uniform(2200.0, 3600.0) * m) * np.exp(-m / 0.004)
        amp = 0.35 + 0.65 * rng.random()
        # 前后半段各有一个小高潮，避免机械的均匀敲击。
        amp *= 0.55 + 0.45 * np.exp(-((t0 - 0.38) / 0.28) ** 2)
        x[start:start + length] += amp * (0.72 * burst + 0.28 * ping)
    # 去掉低频隆隆，保留细碎感。
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    spec *= sigmoid((f - 1100.0) / 180.0)
    x = np.fft.irfft(spec, n)
    return normalize(x, -3.0)


def make_whisper() -> np.ndarray:
    """3.2s：没有词义的耳语。噪声经过三个共振峰，再用音节包络切开。"""
    rng = np.random.default_rng(0x7A15F3)
    n = int(SR * 3.2)
    t = np.arange(n) / SR
    base = rng.normal(0.0, 1.0, n)
    spec = np.fft.rfft(base)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    mask = 0.08 * sigmoid((f - 280.0) / 60.0)
    for center, width in ((620.0, 180.0), (1450.0, 260.0), (2650.0, 380.0)):
        mask += 0.55 * np.exp(-0.5 * ((f - center) / width) ** 2)
    mask *= sigmoid((6200.0 - f) / 500.0)
    noise = np.fft.irfft(spec * mask, n)
    noise /= max(np.std(noise), 1e-9)
    # 音节：每个 0.16~0.34s，之间留很短的换气缝。
    env = np.zeros(n)
    pos = 0.05
    while pos < 3.0:
        dur = rng.uniform(0.14, 0.30)
        gap = rng.uniform(0.03, 0.10)
        a = int(pos * SR)
        b = min(n, int((pos + dur) * SR))
        if b > a:
            seg = np.linspace(0.0, 1.0, b - a, endpoint=False)
            shape = np.sin(np.pi * seg) ** 0.7
            env[a:b] = np.maximum(env[a:b], shape )
        pos += dur + gap
    # 再叠一层很轻的呼气底噪，让耳语有气息。
    breath = band_noise(n, rng, 300.0, 1800.0) * 0.18
    x = noise * env + breath * (0.35 + 0.65 * env)
    return normalize(x, -4.0)


def make_scratch() -> np.ndarray:
    """1.2s：两下指甲刮过混凝土，带一点低频摩擦体的震动。"""
    rng = np.random.default_rng(0x5C2A7C)
    n = int(SR * 1.2)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for t0, dur, amp in ((0.06, 0.34, 1.0), (0.58, 0.42, 0.8)):
        a = int(t0 * SR)
        b = min(n, int((t0 + dur) * SR))
        m = np.arange(b - a) / SR
        env = np.sin(np.pi * np.clip(m / dur, 0.0, 1.0)) ** 0.6
        grit = rng.normal(0.0, 1.0, b - a) * env
        grit *= 0.55 + 0.45 * np.abs(np.sin(2.0 * np.pi * 34.0 * m + rng.random() * 6.0))
        body = np.sin(2.0 * np.pi * 118.0 * m) * np.exp(-m / 0.10) * 0.16
        x[a:b] += amp * (grit + body)
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    spec *= sigmoid((f - 900.0) / 160.0)
    spec *= sigmoid((9000.0 - f) / 800.0)
    x = np.fft.irfft(spec, n)
    return normalize(x, -3.0)


def main() -> int:
    if not Path(FF).exists():
        print(f"ffmpeg not found: {FF}", file=sys.stderr)
        return 1
    TMP.mkdir(parents=True, exist_ok=True)
    print("== Level 6 听觉导航素材 ==")
    jobs = [
        ("guide_waves", make_guide),
        ("wall_friction", make_wall_friction),
        ("scuttle_1", make_scuttle),
        ("whisper_1", make_whisper),
        ("scratch_1", make_scratch),
    ]
    for name, fn in jobs:
        wav = TMP / f"{name}.wav"
        ogg = OUT / f"{name}.ogg"
        print(f"[{name}]")
        write_wav(wav, fn())
        encode(wav, ogg)
    print("完成。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
