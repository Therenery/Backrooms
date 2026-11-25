#!/usr/bin/env python3
"""写实音频素材生成器（numpy/scipy 合成 + ffmpeg 编码与响度统一）。

设计原则
--------
1. 不用裸正弦当音效。所有声音由三层以上叠加：
   接触瞬态（滤波噪声） + 结构模态（阻尼正弦簇） + 空间（合成脉冲响应卷积）。
2. 房间声学离线烘进素材：用指数衰减噪声 + 早期反射生成 IR，
   fftconvolve 卷积，湿声比例按素材类别给。
3. 循环素材（amb/、l6/guide_waves、l6/wall_friction、body/tinnitus）：
   所有调制频率取 1/循环长度的整数倍，末尾用等功率交叉淡化接回开头。
4. 响度统一交给 ffmpeg：ebur128 测积分响度与真峰值，静态增益补偿并
   受真峰值上限约束；短于 0.8 秒的瞬态音（脚步、按键）积分响度会被
   门限吃掉，改用 astats 的 RMS 作基准，同样经 ffmpeg 施加增益。
5. 每个素材的随机种子由键名 CRC32 派生，重跑结果一致。

用法
----
    python3 tools/audio_gen/gen_realistic.py              # 全量
    python3 tools/audio_gen/gen_realistic.py --only amb/  # 只做某前缀
    python3 tools/audio_gen/gen_realistic.py --list       # 列出键

依赖：numpy、scipy；ffmpeg（环境变量 FF 可覆盖路径）。
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import wave
import zlib
from pathlib import Path

import numpy as np
from scipy import signal

SR = 44100
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "audio"
TMP = Path("/mnt/f/__AI__/tmp/br_audio_gen")
FF = os.environ.get(
    "FF",
    "/mnt/f/__AI__/tools/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe",
)

# 各类素材的响度目标（积分 LUFS，真峰值 dBTP）。瞬态音按 RMS 对齐。
TARGETS = {
    "footstep": (-20.0, -3.0),
    "body": (-18.0, -3.0),
    "entity": (-18.0, -3.0),
    "door": (-20.0, -3.0),
    "ui": (-20.0, -4.0),
    "world": (-20.0, -3.0),
    "impact": (-20.0, -3.0),
    "player": (-19.0, -3.0),
    "event": (-24.0, -3.0),
    "l6": (-24.0, -3.0),
    "amb": (-20.0, -6.0),
    "music": (-22.0, -3.0),
}

# 纯瞬态类：只按真峰值统一，软限幅会把敲击/脚步的冲击感压平
PEAK_ONLY = {"ui", "footstep", "impact"}

ROWS: list[dict] = []


# ---------------------------------------------------------------- ffmpeg 桥
def win(p) -> str:
    """WSL 路径转 Windows 路径，供 Windows 版 ffmpeg 使用。"""
    s = str(Path(p).resolve())
    if s.startswith("/mnt/") and len(s) > 7:
        return s[5].upper() + ":" + s[6:].replace("/", "\\")
    return s


def run(args: list[str]) -> str:
    p = subprocess.run(args, capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if p.returncode != 0:
        raise RuntimeError("ffmpeg 失败: %s\n%s" % (" ".join(args), p.stderr[-1500:]))
    return (p.stdout or "") + (p.stderr or "")


def measure(path: Path) -> tuple[float, float]:
    """返回 (积分响度 LUFS, 真峰值 dBFS)。"""
    log = run([FF, "-hide_banner", "-nostats", "-i", win(path),
               "-af", "ebur128=peak=true", "-f", "null", "-"])
    i = log.rfind("Summary:")
    block = log[i:] if i >= 0 else log
    m = re.search(r"I:\s*(-?[\d.]+)\s*LUFS", block)
    p = re.search(r"Peak:\s*(-?[\d.]+)\s*dBFS", block)
    return (float(m.group(1)) if m else -70.0,
            float(p.group(1)) if p else -99.0)


def rms_db(path: Path) -> float:
    log = run([FF, "-hide_banner", "-nostats", "-i", win(path),
               "-af", "astats=metadata=1:reset=0", "-f", "null", "-"])
    vals = re.findall(r"RMS level dB:\s*(-?[\d.]+)", log)
    return float(vals[-1]) if vals else -99.0


def write_wav(path: Path, x: np.ndarray) -> None:
    """float32/64 -> 16 bit PCM，带 TPDF 抖动。"""
    y = np.atleast_2d(x)
    if y.shape[0] > y.shape[1]:            # (n, ch) -> (ch, n)
        y = y.T
    y = np.clip(y, -1.0, 1.0)
    rng = np.random.default_rng(7)
    y = y * 32767.0 + rng.uniform(-1.0, 1.0, y.shape)
    data = np.clip(np.round(y), -32768, 32767).astype("<i2")
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(data.shape[0])
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.T.tobytes())


def shape_rms(x: np.ndarray, tgt_rms_db: float, ceiling_db: float,
              iters: int = 4) -> np.ndarray:
    """把 RMS 顶到目标，同时用 tanh 软限幅压住瞬态峰值（不做硬切）。"""
    c = 10.0 ** (ceiling_db / 20.0)
    for _ in range(iters):
        cur = 20.0 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-12)
        x = x * 10.0 ** ((tgt_rms_db - cur) / 20.0)
        x = np.tanh(x / c) * c
    return x


def save(key: str, x: np.ndarray, *, loop: bool = False, fade: float = 1.2,
         note: str = "") -> None:
    """写 wav、按类别统一响度、编码 ogg、复测并登记表格。"""
    if loop:
        x = make_loop(x, fade)
    peak = float(np.max(np.abs(x))) or 1.0
    x = x / peak * 0.89                    # 先压到 -1 dBFS，给编码留余量
    peak = 0.89
    wav = TMP / (key.replace("/", "_") + ".wav")
    ogg = OUT / (key + ".ogg")
    ogg.parent.mkdir(parents=True, exist_ok=True)
    write_wav(wav, x)

    cat = key.split("/")[0]
    tgt_i, tgt_tp = TARGETS.get(cat, (-20.0, -3.0))
    dur = x.shape[-1] / SR
    i0, p0 = measure(wav)
    stereo = x.ndim == 2 and x.shape[0] == 2
    # 长素材按积分响度；短瞬态按 RMS + 软限幅；纯瞬态类只对峰值
    if cat in PEAK_ONLY:
        x = x / peak * 10.0 ** (tgt_tp / 20.0)
        # 持续型瞬态（蜂鸣、长敲击）不能靠峰值吃满，按 RMS 上限回压
        cur = 20.0 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-12)
        if cur > tgt_i + 2.0:
            x = x * 10.0 ** ((tgt_i + 2.0 - cur) / 20.0)
        write_wav(wav, x)
        basis = "PEAK"
        af = "anull"
        gain = 0.0
    elif cat == "amb":
        # 低频底噪不能按 LUFS 对齐：ebur128 的 K 加权在 40Hz 以下大幅衰减，
        # 纯次声/楼体噪声会测出 -30 LUFS 而实际 RMS 已经 -18，按它补增益
        # 只会把不同层级的底噪拉成一片。这里统一按 RMS 对齐。
        x = shape_rms(x, tgt_i + 1.5, tgt_tp)
        write_wav(wav, x)
        basis = "RMS"
        af = "anull"
        gain = 0.0
    elif dur >= 0.8 and i0 > -60.0:
        gain = float(np.clip(tgt_i - i0, -30.0, 24.0))
        if p0 + gain > tgt_tp:
            gain = tgt_tp - p0
        basis = "LUFS"
        af = "volume=%.2fdB" % gain
    else:
        x = shape_rms(x, tgt_i, tgt_tp)
        write_wav(wav, x)
        basis = "RMS"
        af = "anull"
        gain = 0.0
    q = "4" if (loop or dur > 8.0) else "5"
    run([FF, "-hide_banner", "-loglevel", "error", "-y", "-i", win(wav),
         "-af", af, "-ar", str(SR), "-c:a", "libvorbis", "-q:a", q, win(ogg)])
    i1, p1 = measure(ogg)
    r1 = rms_db(ogg)
    ROWS.append({
        "key": key, "dur": dur, "ch": 2 if stereo else 1,
        "kb": ogg.stat().st_size / 1024.0, "lufs": i1, "peak": p1,
        "rms": r1, "gain": gain, "basis": basis, "loop": loop, "note": note,
    })
    print("  %-22s %5.2fs %s  %6.1f LUFS %6.1f dBTP %6.1f RMS  gain %+5.1f (%s)"
          % (key, dur, "S" if stereo else "M", i1, p1, r1, gain, basis))


# ---------------------------------------------------------------- DSP 工具
def rng_for(key: str) -> np.random.Generator:
    return np.random.default_rng(zlib.crc32(key.encode("utf-8")) & 0xFFFFFFFF)


def t_axis(dur: float) -> np.ndarray:
    return np.arange(int(dur * SR)) / SR


def shaped_noise(n: int, rng: np.random.Generator, lo: float, hi: float,
                 tilt: float = 0.0) -> np.ndarray:
    """FFT 塑形噪声：24 dB/oct 的软边带通，tilt 为频谱倾斜指数。"""
    x = rng.standard_normal(n)
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    m = np.ones_like(f)
    if lo > 0.5:
        m *= 1.0 / (1.0 + (lo / np.maximum(f, 1e-6)) ** 4)
    if hi < SR * 0.49:
        m *= 1.0 / (1.0 + (f / hi) ** 4)
    if tilt:
        m *= (np.maximum(f, 1.0) / 1000.0) ** tilt
    y = np.fft.irfft(spec * m, n)
    return y / (np.std(y) + 1e-12)


def white(n: int, rng: np.random.Generator) -> np.ndarray:
    return rng.standard_normal(n)


def pink(n: int, rng: np.random.Generator) -> np.ndarray:
    return shaped_noise(n, rng, 8.0, SR * 0.45, tilt=-0.5)


def brown(n: int, rng: np.random.Generator) -> np.ndarray:
    return shaped_noise(n, rng, 4.0, SR * 0.45, tilt=-1.0)


def bp(x: np.ndarray, lo: float, hi: float, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, [lo / (SR / 2), min(hi, SR * 0.49) / (SR / 2)],
                        btype="band", output="sos")
    return signal.sosfilt(sos, x)


def lp(x: np.ndarray, f: float, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, min(f, SR * 0.49) / (SR / 2), btype="low", output="sos")
    return signal.sosfilt(sos, x)


def hp(x: np.ndarray, f: float, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, max(f, 5.0) / (SR / 2), btype="high", output="sos")
    return signal.sosfilt(sos, x)


def modal(n: int, modes, rng: np.random.Generator, spread: float = 0.0) -> np.ndarray:
    """模态叠加：modes = [(频率, 衰减秒, 增益), ...]。"""
    t = np.arange(n) / SR
    y = np.zeros(n)
    for f, d, g in modes:
        f2 = f * (1.0 + rng.normal(0.0, spread))
        y += g * np.sin(2 * np.pi * f2 * t + rng.uniform(0, 6.283)) * np.exp(-t / max(d, 1e-4))
    return y


def env_exp(n: int, attack: float, decay: float) -> np.ndarray:
    t = np.arange(n) / SR
    return (1.0 - np.exp(-t / max(attack, 1e-4))) * np.exp(-t / max(decay, 1e-4))


def room_ir(rt60: float, rng: np.random.Generator, predelay: float = 0.012,
            damp: float = 5200.0, size: float = 1.0, tail: float = 0.0) -> np.ndarray:
    """合成脉冲响应：直达 + 早期反射 + 指数衰减扩散尾。"""
    length = rt60 * 1.05 + predelay + tail
    n = max(int(length * SR), 64)
    t = np.arange(n) / SR
    body = rng.standard_normal(n) * np.exp(-6.9078 * np.maximum(t - predelay, 0) / rt60)
    body = lp(body, damp, 1)
    ir = body * 0.55
    pre = int(predelay * SR)
    ir[min(pre, n - 1)] += 1.0
    for _ in range(7):
        d = pre + int(rng.uniform(0.003, 0.055 * size) * SR)
        if d < n:
            ir[d] += rng.uniform(-0.55, 0.55)
    ir /= np.max(np.abs(ir)) + 1e-9
    return ir


def apply_room(x: np.ndarray, rng: np.random.Generator, rt60: float = 0.6,
               wet: float = 0.3, predelay: float = 0.012,
               damp: float = 5200.0, size: float = 1.0) -> np.ndarray:
    """单声道卷积混响，返回与输入等长的信号（尾巴被截断前先补长度）。"""
    ir = room_ir(rt60, rng, predelay, damp, size)
    y = signal.fftconvolve(x, ir)[: len(x) + len(ir) // 2]
    y = y / (np.max(np.abs(y)) + 1e-9) * (np.max(np.abs(x)) + 1e-9)
    out = np.zeros(len(y))
    out[: len(x)] += x * (1.0 - wet)
    out += y * wet
    return out


def stereoize(x: np.ndarray, rng: np.random.Generator, width: float = 0.5,
              rt60: float = 0.5) -> np.ndarray:
    """单声道素材转双声道：两路独立房间 IR + 微延时去相关。"""
    ir_l = room_ir(rt60, rng, 0.010, 5000, 1.0)
    ir_r = room_ir(rt60, rng, 0.014, 4600, 1.05)
    l = signal.fftconvolve(x, ir_l)[: len(x)]
    r = signal.fftconvolve(x, ir_r)[: len(x)]
    l /= np.max(np.abs(l)) + 1e-9
    r /= np.max(np.abs(r)) + 1e-9
    d = int(0.0007 * SR)
    l2 = np.concatenate([np.zeros(d), l[:-d]])
    r2 = np.concatenate([r[d:], np.zeros(d)])
    mono = x / (np.max(np.abs(x)) + 1e-9)
    return np.vstack([mono * (1 - width) + l2 * width,
                      mono * (1 - width) + r2 * width])


def add_at(x: np.ndarray, y: np.ndarray, at: float, gain: float = 1.0) -> np.ndarray:
    i = int(at * SR)
    if i >= len(x):
        return x
    n = min(len(y), len(x) - i)
    x[i:i + n] += y[:n] * gain
    return x


def make_loop(x: np.ndarray, fade: float = 1.2) -> np.ndarray:
    """把尾巴等功率叠回开头，得到无缝循环。"""
    f = min(int(fade * SR), x.shape[-1] // 3)
    if f <= 0:
        return x
    n = x.shape[-1]
    a = np.sqrt(np.linspace(0.0, 1.0, f))
    b = np.sqrt(np.linspace(1.0, 0.0, f))
    out = x[..., : n - f].copy()
    out[..., :f] = x[..., :f] * a + x[..., n - f:] * b
    return out


def stick_slip(dur: float, rng: np.random.Generator, rate0: float = 9.0,
               rate1: float = 26.0, jitter: float = 0.35) -> np.ndarray:
    """静摩擦-滑动脉冲串，用来激励木/金属结构做吱呀声。"""
    n = int(dur * SR)
    out = np.zeros(n)
    t = 0.0
    while t < dur:
        i = int(t * SR)
        if i < n:
            out[i] = rng.uniform(0.35, 1.0) * rng.choice([-1.0, 1.0])
        rate = rate0 + (rate1 - rate0) * (t / max(dur, 1e-6))
        t += (1.0 / rate) * (1.0 + rng.uniform(-jitter, jitter))
    return out


def formants(x: np.ndarray, fs) -> np.ndarray:
    """并联共振峰滤波：fs = [(中心频率, Q, 增益), ...]。"""
    y = np.zeros_like(x)
    for f, q, g in fs:
        b, a = signal.iirpeak(f / (SR / 2), q)
        y += signal.lfilter(b, a, x) * g
    return y


def glottal(dur: float, rng: np.random.Generator, f0: float, f0_end: float,
            jitter: float = 0.02, sub: float = 0.0) -> np.ndarray:
    """声门脉冲串：周期按 f0 线性滑动，带抖动，可加次谐波。"""
    n = int(dur * SR)
    out = np.zeros(n)
    t = 0.0
    while t < dur:
        i = int(t * SR)
        if i < n:
            out[i] += rng.uniform(0.6, 1.0)
            if sub > 0.0 and rng.random() < sub:
                j = i + int(0.5 / f0 * SR)
                if j < n:
                    out[j] += rng.uniform(0.3, 0.7)
        f = f0 + (f0_end - f0) * (t / max(dur, 1e-6))
        t += (1.0 / max(f, 20.0)) * (1.0 + rng.normal(0.0, jitter))
    return out


# ---------------------------------------------------------------- 环境底噪
def gen_l0_hum() -> np.ndarray:
    """Level 0 招牌日光灯：镇流器 60/120Hz 磁致伸缩 + 灯管嘶声 + 缓慢老化起伏。"""
    rng = rng_for("amb/l0_hum")
    dur = 30.0
    t = t_axis(dur)
    # 磁致伸缩：120Hz 基频，含奇偶谐波，用软削波做出"嗡嗡"的粗糙感
    mag = np.zeros_like(t)
    for k, a in ((1, 1.00), (2, 0.62), (3, 0.34), (4, 0.20), (5, 0.13),
                 (6, 0.09), (7, 0.06), (9, 0.04), (11, 0.03)):
        det = 1.0 + 0.0006 * np.sin(2 * np.pi * (k / dur) * t + k)
        mag += a * np.sin(2 * np.pi * 120.0 * k * det * t + k * 0.7)
    mag = np.tanh(mag * 1.9) * 0.42
    # 50Hz 成分：同栋楼的其它负载，慢拍频
    mag += 0.10 * np.sin(2 * np.pi * 60.0 * t) * (0.7 + 0.3 * np.sin(2 * np.pi * t * 2 / dur))
    mag += 0.05 * np.sin(2 * np.pi * 180.0 * t + 1.1)
    # 镇流器铁芯的宽带磁噪
    core = bp(pink(len(t), rng), 180.0, 1600.0) * 0.10
    core *= 0.6 + 0.4 * np.abs(np.sin(2 * np.pi * 120.0 * t))
    # 灯管气体嘶声
    hiss = bp(pink(len(t), rng), 2600.0, 9000.0) * 0.035
    hiss *= 0.75 + 0.25 * np.sin(2 * np.pi * 11 / dur * t + 0.4)
    # 楼体底噪
    bed = lp(brown(len(t), rng), 180.0) * 0.10
    x = mag + core + hiss + bed
    # 老化灯管的慢起伏：0.367Hz = 11 周期 / 30s，循环点相位闭合
    x *= 0.88 + 0.12 * np.sin(2 * np.pi * 11 / dur * t)
    # 偶发电流滋啦：镇流器打火。每簇 = 击穿脉冲 + 不规则放电 + 高频嘶尾。
    # 时间限制在 [1.5, dur-1.6]，避开 make_loop 的交叉淡化窗，接缝处不会叠出两次。
    for _ in range(int(rng.integers(3, 6))):
        at = rng.uniform(1.5, dur - 1.6)
        arc = np.zeros(int(0.6 * SR))
        m = int(0.006 * SR)
        strike = bp(white(m, rng), 2500.0, 12000.0) * env_exp(m, 0.0003, 0.0014)
        add_at(arc, strike, 0.0, rng.uniform(0.30, 0.60))
        for _k in range(int(rng.integers(3, 7))):
            m2 = int(rng.uniform(0.003, 0.010) * SR)
            zap = bp(white(m2, rng), 3000.0, 14000.0) * \
                env_exp(m2, 0.0002, rng.uniform(0.0008, 0.0026))
            add_at(arc, zap, rng.uniform(0.004, 0.15), rng.uniform(0.08, 0.30))
        sizzle = bp(white(len(arc), rng), 4000.0, 12000.0) * env_exp(len(arc), 0.004, 0.09)
        arc += sizzle * 0.10
        add_at(x, arc, at, rng.uniform(0.45, 0.65))
    x = apply_room(x, rng, rt60=0.95, wet=0.30, predelay=0.011, damp=4200, size=1.2)
    return stereoize(x, rng, width=0.62, rt60=0.7)


def gen_hum(idx: int) -> np.ndarray:
    """通用电器嗡鸣：0 镇流器、1 冷柜压缩机、2 送风机、3 机房风扇。"""
    key = "amb/hum_%d" % idx
    rng = rng_for(key)
    dur = 24.0
    t = t_axis(dur)
    if idx == 0:
        f0, harm = 120.0, ((1, 1.0), (2, 0.45), (3, 0.22), (5, 0.1))
        air = bp(pink(len(t), rng), 2000, 8000) * 0.03
        body = lp(brown(len(t), rng), 220) * 0.09
    elif idx == 1:
        f0, harm = 100.0, ((1, 1.0), (2, 0.55), (4, 0.25), (6, 0.12))
        air = bp(pink(len(t), rng), 700, 2600) * 0.05
        body = lp(brown(len(t), rng), 160) * 0.12
    elif idx == 2:
        f0, harm = 96.0, ((1, 1.0), (2, 0.3), (3, 0.15))
        air = bp(pink(len(t), rng), 400, 3000) * 0.16     # 风道气流
        body = lp(brown(len(t), rng), 300) * 0.08
    else:
        f0, harm = 240.0, ((1, 0.7), (2, 0.5), (3, 0.35), (4, 0.2), (6, 0.1))
        air = bp(pink(len(t), rng), 1200, 7000) * 0.09
        body = lp(brown(len(t), rng), 400) * 0.05
    tone = np.zeros_like(t)
    for k, a in harm:
        tone += a * np.sin(2 * np.pi * f0 * k * (1 + 0.0004 * np.sin(2 * np.pi * k / dur * t)) * t + k)
    tone = np.tanh(tone * 1.4) * 0.3
    if idx == 2:
        # 风机叶片通过频率 24Hz 的调制
        tone *= 0.75 + 0.25 * np.sin(2 * np.pi * 12 / dur * t)
    x = tone + air + body
    x *= 0.85 + 0.15 * np.sin(2 * np.pi * 3 / dur * t + 1.0)
    x = apply_room(x, rng, rt60=0.8, wet=0.26, damp=4800, size=1.0)
    return stereoize(x, rng, width=0.55, rt60=0.6)


def gen_drone(idx: int) -> np.ndarray:
    """低频压迫：0 楼体、1 风道、2 远处机械、3 走廊风、4 次声。"""
    key = "amb/drone_%d" % idx
    rng = rng_for(key)
    dur = 28.0
    t = t_axis(dur)
    if idx == 0:
        x = lp(brown(len(t), rng), 120) * 0.9
        x += modal(len(t), [(31.5, dur, 0.25), (47.0, dur, 0.16)], rng) * 0.35
    elif idx == 1:
        x = bp(pink(len(t), rng), 60, 500) * 0.45
        x += modal(len(t), [(68.0, dur, 0.2), (102.0, dur, 0.1)], rng) * 0.3
        x *= 0.8 + 0.2 * np.sin(2 * np.pi * 2 / dur * t)
    elif idx == 2:
        x = lp(brown(len(t), rng), 200) * 0.5
        beat = np.clip(np.sin(2 * np.pi * 1.4 * t), 0, 1) ** 6
        x += bp(pink(len(t), rng), 120, 900) * beat * 0.18
        x += modal(len(t), [(55.0, dur, 0.2)], rng) * 0.3
    elif idx == 3:
        x = bp(pink(len(t), rng), 200, 2200) * 0.35
        x *= 0.55 + 0.45 * (0.5 + 0.5 * np.sin(2 * np.pi * 4 / dur * t - 1.2)) ** 2
        x += lp(brown(len(t), rng), 150) * 0.4
    else:
        x = lp(brown(len(t), rng), 60) * 0.8
        x += modal(len(t), [(27.5, dur, 0.35), (41.2, dur, 0.22), (55.0, dur, 0.1)], rng) * 0.45
        x *= 0.7 + 0.3 * np.sin(2 * np.pi * 2 / dur * t + 0.3)
    x = apply_room(x, rng, rt60=1.6, wet=0.38, predelay=0.02, damp=1800, size=1.8)
    return stereoize(x, rng, width=0.75, rt60=1.1)


def gen_low(idx: int) -> np.ndarray:
    """低层低频：1 远处车流、2 水管共振、3 结构呻吟。"""
    key = "amb/low_%d" % idx
    rng = rng_for(key)
    dur = 26.0
    t = t_axis(dur)
    if idx == 1:
        x = lp(brown(len(t), rng), 90) * 0.7
        x += bp(pink(len(t), rng), 90, 700) * 0.12 * (0.6 + 0.4 * np.sin(2 * np.pi * 3 / dur * t))
    elif idx == 2:
        x = bp(pink(len(t), rng), 180, 1400) * 0.10
        x += modal(len(t), [(112.0, 2.5, 0.12), (168.0, 1.8, 0.08)], rng) * 0.4
        x += lp(brown(len(t), rng), 140) * 0.45
    else:
        x = lp(brown(len(t), rng), 110) * 0.55
        creak = bp(stick_slip(dur, rng, 0.35, 0.9, 0.6), 40, 400) * 0.35
        x += creak
        x += modal(len(t), [(44.0, dur, 0.25), (66.0, dur, 0.12)], rng) * 0.4
    x = apply_room(x, rng, rt60=1.9, wet=0.4, predelay=0.025, damp=1500, size=2.0)
    return stereoize(x, rng, width=0.8, rt60=1.3)


def gen_music(idx: int) -> np.ndarray:
    """按层垫乐：120s 无缝循环，低频叠音 + 缓慢拍频 + 房间 IR。

    生成 123s，末尾 3s 由 make_loop 等功率叠回开头，成品正好 120s。
    """
    key = "music/ambient_%d" % idx
    rng = rng_for(key)
    dur = 123.0
    t = t_axis(dur)
    if idx == 1:
        # 低频压迫：41.2Hz 基频与 55/82.5/110Hz 叠音，缓慢起伏
        parts = [(41.2, 0.90, 3), (55.0, 0.55, 2), (82.5, 0.35, 1), (110.0, 0.20, 2)]
        air = bp(brown(len(t), rng), 30, 240) * 0.35
    elif idx == 2:
        # 金属嗡鸣：110Hz 基频 + 失谐上泛音，机房般的持续压迫
        parts = [(110.0, 0.75, 5), (165.0, 0.35, 3), (220.0, 0.28, 4), (277.0, 0.12, 2)]
        air = bp(pink(len(t), rng), 300, 3000) * 0.08
    else:
        # 空旷回响：稀疏低音 + 长混响，留给脚步与呼吸
        parts = [(55.0, 0.55, 2), (110.0, 0.30, 1), (165.0, 0.18, 3), (220.0, 0.10, 2)]
        air = bp(pink(len(t), rng), 100, 1600) * 0.12
    x = np.zeros_like(t)
    for f, a, lfo in parts:
        ph = rng.uniform(0, 6.283)
        mod = 0.62 + 0.38 * np.sin(2 * np.pi * (lfo / dur) * t + ph)
        x += a * np.sin(2 * np.pi * f * t + ph) * mod
    # 微失谐副本：两路差 0.05Hz，120s 内正好 6 个拍频周期
    for f, a, _ in parts[:2]:
        x += a * 0.35 * np.sin(2 * np.pi * (f + 0.05) * t + 1.7)
    x += air
    x = apply_room(x, rng, rt60=2.6, wet=0.42, predelay=0.03, damp=1800, size=2.0)
    x = x[:len(t)]
    return stereoize(x, rng, width=0.8, rt60=1.6)


def gen_l6_waves() -> np.ndarray:
    """L6 导路：远处海浪。24s 循环，8s 一个涌。"""
    rng = rng_for("l6/guide_waves")
    dur = 24.0
    t = t_axis(dur)
    swell = (0.5 + 0.5 * np.sin(2 * np.pi * 3 / dur * t - 1.6)) ** 2
    wash = bp(pink(len(t), rng), 300, 5200) * (0.18 + 0.82 * swell)
    wash *= 0.7 + 0.3 * np.sin(2 * np.pi * 7 / dur * t)
    surf = lp(brown(len(t), rng), 400) * (0.25 + 0.35 * swell)
    wind = bp(pink(len(t), rng), 120, 900) * 0.10
    x = wash * 0.55 + surf * 0.5 + wind
    x = apply_room(x, rng, rt60=2.4, wet=0.45, predelay=0.03, damp=2600, size=2.2)
    return stereoize(x, rng, width=0.85, rt60=1.6)


def gen_l6_friction() -> np.ndarray:
    """贴墙摩擦：3s 循环的颗粒摩擦。"""
    rng = rng_for("l6/wall_friction")
    dur = 3.0
    n = int(dur * SR)
    grains = stick_slip(dur, rng, 240.0, 420.0, 0.55)
    body = bp(grains, 1400, 7200) * 0.5
    body += bp(pink(n, rng), 1800, 8000) * 0.16 * (0.5 + 0.5 * np.sin(2 * np.pi * 2 / dur * np.arange(n) / SR))
    body = hp(body, 900)
    return body


def gen_l6_whisper(key: str = "l6/whisper_1") -> np.ndarray:
    """无词义耳语：噪声激励的共振峰 + 音节包络 + 口腔湿声。"""
    rng = rng_for(key)
    dur = 3.4
    n = int(dur * SR)
    src = white(n, rng)
    # 音节：4~6 段，元音共振峰在 /a/ /i/ /u/ 之间游走
    syl = np.zeros(n)
    pos = 0.12
    vowels = [((700, 5, 1.0), (1220, 7, 0.55), (2600, 9, 0.22)),
              ((320, 6, 1.0), (2200, 9, 0.45), (3000, 10, 0.2)),
              ((520, 6, 1.0), (900, 7, 0.5), (2400, 9, 0.25))]
    while pos < dur - 0.3:
        d = rng.uniform(0.16, 0.34)
        env = np.zeros(n)
        a = int(pos * SR)
        b = min(int((pos + d) * SR), n)
        env[a:b] = np.sin(np.linspace(0, np.pi, b - a)) ** 1.4
        fs = vowels[rng.integers(0, len(vowels))]
        v = formants(src, fs)
        syl += v * env * rng.uniform(0.7, 1.0)
        pos += d + rng.uniform(0.02, 0.10)
    whisper = hp(syl, 300) * 0.5
    breath = bp(white(n, rng), 500, 5000) * 0.05
    x = whisper + breath
    # 口腔湿声：几粒极短的带通噪声
    for _ in range(rng.integers(2, 5)):
        at = rng.uniform(0.2, dur - 0.3)
        click = bp(white(int(0.02 * SR), rng), 1200, 5000) * env_exp(int(0.02 * SR), 0.001, 0.004)
        add_at(x, click, at, 0.25)
    x = apply_room(x, rng, rt60=0.5, wet=0.22, damp=3600)
    return x


# ---------------------------------------------------------------- 脚步
def footstep(key: str, surf: str, idx: int) -> np.ndarray:
    """分材质脚步：接触瞬态 + 结构模态 + 材质碎屑层。"""
    rng = rng_for(key)
    dur = 0.55
    n = int(dur * SR)
    x = np.zeros(n)
    v = 1.0 + rng.normal(0.0, 0.04)

    if surf == "carpet":
        # 潮湿地毯：闷响 + 纤维挤压 + 一点水汽
        thud = lp(white(n, rng), 220) * env_exp(n, 0.004, 0.055)
        x += thud * 0.85
        x += modal(n, [(72 * v, 0.10, 0.5), (118 * v, 0.07, 0.28), (186 * v, 0.045, 0.14)], rng)
        fib = bp(white(n, rng), 700, 3400) * env_exp(n, 0.006, 0.030)
        x += fib * 0.22
        squelch = bp(white(n, rng), 380, 900) * env_exp(n, 0.020, 0.070)
        x += squelch * 0.16
    elif surf == "concrete":
        # 混凝土：硬接触 + 低频体腔 + 砂粒
        click = hp(white(n, rng), 1400) * env_exp(n, 0.0015, 0.008)
        x += click * 0.55
        x += lp(white(n, rng), 900) * env_exp(n, 0.003, 0.045) * 0.6
        x += modal(n, [(132 * v, 0.075, 0.55), (238 * v, 0.045, 0.32), (412 * v, 0.028, 0.18)], rng)
        grit = bp(white(n, rng), 2800, 7000) * env_exp(n, 0.004, 0.020)
        x += grit * 0.18
    elif surf == "metal":
        # 金属格栅：高频哐当 + 多模态长衰减 + 格栅颤动
        x += bp(white(n, rng), 1800, 9000) * env_exp(n, 0.0012, 0.012) * 0.5
        modes = [(318 * v, 0.30, 0.42), (546 * v, 0.24, 0.36), (874 * v, 0.17, 0.28),
                 (1290 * v, 0.12, 0.20), (1930 * v, 0.085, 0.13), (2740 * v, 0.06, 0.08)]
        x += modal(n, modes, rng, spread=0.012)
        rattle = bp(white(n, rng), 900, 5000) * env_exp(n, 0.002, 0.070) * 0.22
        x += rattle
        x += lp(white(n, rng), 260) * env_exp(n, 0.003, 0.040) * 0.35
    elif surf == "water":
        # 积水踩踏：水花 + 气泡 + 低频拍水
        splash = bp(white(n, rng), 900, 7000) * env_exp(n, 0.0025, 0.085)
        x += splash * 0.75
        for _ in range(rng.integers(4, 8)):
            at = rng.uniform(0.01, 0.16)
            f = rng.uniform(280, 900)
            bub = np.sin(2 * np.pi * f * np.arange(int(0.05 * SR)) / SR) * \
                env_exp(int(0.05 * SR), 0.002, rng.uniform(0.012, 0.03))
            add_at(x, bub, at, rng.uniform(0.12, 0.3))
        x += lp(white(n, rng), 300) * env_exp(n, 0.003, 0.060) * 0.45
    elif surf == "wood":
        x += lp(white(n, rng), 1200) * env_exp(n, 0.0025, 0.030) * 0.45
        x += modal(n, [(146 * v, 0.12, 0.5), (264 * v, 0.09, 0.35), (438 * v, 0.06, 0.22),
                       (720 * v, 0.04, 0.12)], rng)
        x += bp(white(n, rng), 1600, 5000) * env_exp(n, 0.003, 0.020) * 0.15
    elif surf == "grass":
        x += lp(white(n, rng), 180) * env_exp(n, 0.006, 0.050) * 0.35
        rustle = bp(white(n, rng), 900, 6000) * env_exp(n, 0.010, 0.075)
        rustle *= 0.7 + 0.3 * np.abs(np.sin(2 * np.pi * rng.uniform(40, 90) * np.arange(n) / SR))
        x += rustle * 0.55
    else:  # snow
        x += lp(white(n, rng), 240) * env_exp(n, 0.004, 0.045) * 0.4
        crunch = np.zeros(n)
        for _ in range(rng.integers(14, 26)):
            at = rng.uniform(0.0, 0.20)
            g = bp(white(int(0.006 * SR), rng), 1500, 7000) * env_exp(int(0.006 * SR), 0.0008, 0.002)
            add_at(crunch, g, at, rng.uniform(0.2, 0.7))
        x += crunch * 0.7
        x += bp(white(n, rng), 3000, 9000) * env_exp(n, 0.010, 0.060) * 0.10

    # 落地下沉的房间反射，脚步不该是干声
    x = apply_room(x, rng, rt60=0.35 if surf != "metal" else 0.55,
                   wet=0.16 if surf in ("carpet", "grass", "snow") else 0.24,
                   predelay=0.008, damp=4200)
    return x


# ---------------------------------------------------------------- 身体声
def gen_breath(key: str, inhale: bool, level: int) -> np.ndarray:
    """呼吸：气流噪声 + 声道共振峰，level 1 平缓 / 2 用力 / 3 喘息。"""
    rng = rng_for(key)
    dur = 1.0 + 0.22 * level
    n = int(dur * SR)
    t = np.arange(n) / SR
    src = white(n, rng)
    if inhale:
        fs = [(520 + 60 * level, 4.5, 1.0), (1180, 6.0, 0.55), (2500, 8.0, 0.25)]
        env = (1 - np.exp(-t / 0.10)) * np.exp(-t / (0.55 + 0.1 * level))
        band = (420, 2600 + 500 * level)
    else:
        fs = [(380 + 40 * level, 4.0, 1.0), (900, 5.5, 0.5), (2100, 7.0, 0.22)]
        env = (1 - np.exp(-t / 0.05)) * np.exp(-t / (0.45 + 0.12 * level))
        band = (260, 1900 + 400 * level)
    flow = bp(src, band[0], band[1]) * env
    voice = formants(src, fs) * env * (0.18 + 0.08 * level)
    # 气流摩擦的高频成分，用力时更明显
    hiss = hp(src, 3500) * env * (0.05 + 0.035 * level)
    x = flow * (0.6 + 0.1 * level) + voice + hiss
    if level >= 3:
        # 喘息带声带颤动
        x *= 0.85 + 0.15 * np.sin(2 * np.pi * 31.0 * t)
    x = apply_room(x, rng, rt60=0.28, wet=0.12, damp=3800)
    return x


def gen_heartbeat(key: str, level: int) -> np.ndarray:
    """心跳：S1/S2 双脉冲 + 胸腔低通 + 轻噪声。level 越大越沉越重。"""
    rng = rng_for(key)
    dur = 0.75
    n = int(dur * SR)
    f1 = 46.0 - 5.0 * level
    f2 = 38.0 - 4.0 * level
    x = modal(n, [(f1, 0.11 + 0.03 * level, 1.0), (f1 * 2.1, 0.07, 0.35),
                  (f1 * 3.3, 0.045, 0.16)], rng)
    x += lp(white(n, rng), 160) * env_exp(n, 0.004, 0.075) * 0.45
    # 第二心音
    s2 = modal(n, [(f2, 0.07, 0.55), (f2 * 2.2, 0.045, 0.18)], rng)
    s2 += lp(white(n, rng), 200) * env_exp(n, 0.004, 0.045) * 0.25
    add_at(x, s2, 0.30, 0.55 + 0.1 * level)
    x = lp(x, 320 + 40 * level)
    x = np.tanh(x * (1.2 + 0.25 * level)) * 0.8
    x = apply_room(x, rng, rt60=0.22, wet=0.10, damp=900)
    return x


def gen_tinnitus() -> np.ndarray:
    """耳鸣：4.1k/6.3k 双音拍频 + 极轻气流，12s 循环。"""
    rng = rng_for("body/tinnitus_1")
    dur = 12.0
    t = t_axis(dur)
    tone = np.sin(2 * np.pi * 4100 * t) * 0.5
    tone += np.sin(2 * np.pi * 4127 * t) * 0.4
    tone += np.sin(2 * np.pi * 6320 * t) * 0.22
    tone *= 0.7 + 0.3 * np.sin(2 * np.pi * 2 / dur * t)
    air = bp(white(len(t), rng), 3000, 9000) * 0.05
    x = tone * 0.5 + air
    return stereoize(x, rng, width=0.35, rt60=0.2)


# ---------------------------------------------------------------- 实体
def gen_growl(key: str, base: float, dur: float, snarl: bool = True,
              whispery: float = 0.0) -> np.ndarray:
    """低吼：声门脉冲 + 声道共振峰 + 粗糙度调制。"""
    rng = rng_for(key)
    n = int(dur * SR)
    t = np.arange(n) / SR
    src = glottal(dur, rng, base, base * 0.92, jitter=0.03, sub=0.25)
    fs = [(280, 3.5, 1.0), (760, 5.0, 0.6), (1500, 7.0, 0.3), (2600, 9.0, 0.12)]
    voice = formants(src, fs)
    rough = 0.65 + 0.35 * np.sin(2 * np.pi * rng.uniform(17, 29) * t)
    voice *= rough
    breath = bp(white(n, rng), 300, 2600) * 0.18 * rough
    x = voice * 0.9 + breath
    if whispery > 0:
        x = x * (1 - whispery) + hp(white(n, rng), 1200) * whispery * 0.5
    if snarl:
        # 尾部咧嘴：升调 + 噪声爆发
        sn = int(0.35 * SR)
        z = glottal(0.35, rng, base * 1.6, base * 1.1, jitter=0.06)
        z = formants(z, [(900, 4, 1.0), (1900, 6, 0.5), (3200, 8, 0.25)])
        z += bp(white(sn, rng), 800, 6000) * 0.25
        add_at(x, z, dur - 0.42, 0.5)
    x = np.tanh(x * 1.6) * 0.75
    x = apply_room(x, rng, rt60=0.7, wet=0.26, damp=3200)
    return x


def gen_smiler(key: str) -> np.ndarray:
    """笑魇：一串压抑的笑，音高上下摆动，带低频压迫。"""
    rng = rng_for(key)
    dur = 1.5
    n = int(dur * SR)
    t = np.arange(n) / SR
    src = glottal(dur, rng, 210, 190, jitter=0.05)
    voice = formants(src, [(620, 4.5, 1.0), (1450, 6, 0.55), (2800, 8, 0.25)])
    gate = np.zeros(n)
    for k in range(4):
        a = int((0.08 + k * 0.27) * SR)
        b = min(a + int(0.16 * SR), n)
        gate[a:b] = np.sin(np.linspace(0, np.pi, b - a)) ** 1.6
    voice *= gate * (0.7 + 0.3 * np.sin(2 * np.pi * 9.0 * t))
    sub = np.sin(2 * np.pi * 48 * t) * 0.18
    x = voice * 0.9 + sub + bp(white(n, rng), 500, 4000) * gate * 0.08
    x = np.tanh(x * 1.5) * 0.7
    x = apply_room(x, rng, rt60=0.9, wet=0.3, damp=3000)
    return x


def gen_party(key: str) -> np.ndarray:
    """派对客：走调的派对喇叭 + 隔墙的低频鼓点 + 笑。"""
    rng = rng_for(key)
    dur = 2.6
    n = int(dur * SR)
    t = np.arange(n) / SR
    # 喇叭：锯齿波 + 颤音
    f = 233.0 * (1 + 0.06 * np.sin(2 * np.pi * 5.2 * t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = signal.sawtooth(ph) * 0.35
    horn = bp(saw, 200, 2200) * (0.6 + 0.4 * np.sin(2 * np.pi * 1.1 * t))
    # 隔墙鼓点：120 BPM，低通
    beat = np.zeros(n)
    for k in range(5):
        at = k * 0.5
        i = int(at * SR)
        m = min(int(0.22 * SR), n - i)
        if m > 0:
            beat[i:i + m] += lp(white(m, rng), 120) * env_exp(m, 0.002, 0.075)
    giggle = gen_smiler("entity/party_%s_giggle" % key[-1])
    x = horn * 0.5 + beat * 0.55
    add_at(x, giggle, dur - 1.4, 0.55)
    x = apply_room(x, rng, rt60=1.0, wet=0.35, damp=2600)
    return x


def gen_entity_step(idx: int) -> np.ndarray:
    rng = rng_for("entity/step_%d" % idx)
    n = int(0.7 * SR)
    f = (44.0, 56.0, 36.0)[idx % 3]
    x = modal(n, [(f, 0.22, 1.0), (f * 2.3, 0.12, 0.3)], rng)
    x += lp(white(n, rng), 300) * env_exp(n, 0.004, 0.10) * 0.7
    x += bp(white(n, rng), 400, 2500) * env_exp(n, 0.003, 0.035) * 0.25
    x = apply_room(x, rng, rt60=0.8, wet=0.3, damp=2200)
    return x


def gen_entity_death(idx: int) -> np.ndarray:
    rng = rng_for("entity/death_%d" % idx)
    dur = 2.2
    n = int(dur * SR)
    t = np.arange(n) / SR
    f0 = (95.0, 120.0)[idx % 2]
    src = glottal(dur, rng, f0, f0 * 0.35, jitter=0.05, sub=0.3)
    voice = formants(src, [(420, 4, 1.0), (900, 6, 0.5), (1800, 8, 0.2)])
    voice *= np.exp(-t / 0.9)
    x = voice + lp(white(n, rng), 500) * np.exp(-t / 0.7) * 0.25
    # 倒地
    add_at(x, gen_entity_step(0), 1.35, 0.8)
    x = np.tanh(x * 1.4) * 0.7
    x = apply_room(x, rng, rt60=0.9, wet=0.3, damp=2400)
    return x


# ---------------------------------------------------------------- 门 / 建筑
def gen_door(key: str, opening: bool, idx: int) -> np.ndarray:
    """门：合页粘滑吱呀 + 门板模态 + 锁舌/闭门器撞击。"""
    rng = rng_for(key)
    dur = 1.5 if opening else 1.1
    n = int(dur * SR)
    metal = idx % 2 == 1
    x = np.zeros(n)
    # 合页：频率缓慢上/下滑的窄带吱声
    hinge_src = stick_slip(dur * 0.8, rng, 30.0, 60.0, 0.4)
    f_lo, f_hi = (700.0, 1600.0) if opening else (1500.0, 900.0)
    sweep = np.linspace(f_lo, f_hi, n)
    squeak = np.zeros(n)
    for k in range(0, n, 256):
        seg = hinge_src[k:k + 256]
        if len(seg) < 16:
            break
        c = sweep[min(k + 128, n - 1)]
        b, a = signal.iirpeak(c / (SR / 2), 18.0)
        squeak[k:k + len(seg)] = signal.lfilter(b, a, seg)
    x += squeak * (0.35 if metal else 0.55)
    # 门板体
    panel = [(148, 0.35, 0.5), (236, 0.26, 0.35), (410, 0.18, 0.22)] if not metal else \
            [(220, 0.30, 0.45), (480, 0.22, 0.32), (960, 0.14, 0.18)]
    x += modal(n, panel, rng, spread=0.01) * 0.5
    # 摩擦噪声
    x += bp(white(n, rng), 250, 2600) * env_exp(n, 0.05, 0.5) * 0.10
    if not opening:
        # 关门：撞击 + 锁舌
        slam = modal(n, [(78, 0.25, 0.8), (132, 0.18, 0.45)], rng)
        slam += lp(white(n, rng), 500) * env_exp(n, 0.002, 0.06) * 0.7
        add_at(x, slam, 0.55, 0.85)
        latch = bp(white(n, rng), 1800, 7000) * env_exp(n, 0.001, 0.012)
        add_at(x, latch, 0.62, 0.5)
    else:
        latch = bp(white(n, rng), 1600, 6500) * env_exp(n, 0.001, 0.010)
        add_at(x, latch, 0.06, 0.35)
    x = apply_room(x, rng, rt60=1.0 if not metal else 1.3, wet=0.3, damp=2800)
    return x


def gen_creak(key: str, base: float, dur: float) -> np.ndarray:
    rng = rng_for(key)
    n = int(dur * SR)
    src = stick_slip(dur, rng, 3.0, 11.0, 0.5)
    body = bp(src, base * 0.7, base * 6.0) * 0.7
    body += modal(n, [(base, dur, 0.4), (base * 2.1, dur * 0.7, 0.22),
                      (base * 3.7, dur * 0.5, 0.12)], rng, spread=0.01) * 0.5
    body += bp(pink(n, rng), base, base * 5) * 0.12
    return apply_room(body, rng, rt60=0.8, wet=0.3, damp=2600)


# ---------------------------------------------------------------- UI / 世界
def gen_ui(key: str, kind: str) -> np.ndarray:
    """机械按键：触点在 2~4ms 内闭合 + 塑料壳体共振 + 释放回弹。"""
    rng = rng_for(key)
    dur = {"hover": 0.10, "click": 0.14, "back": 0.16, "close": 0.22,
           "open": 0.24, "confirm": 0.30, "switch": 0.26, "error": 0.42}.get(kind, 0.2)
    n = int(dur * SR)
    x = np.zeros(n)
    press = bp(white(int(0.012 * SR), rng), 1800, 9000) * env_exp(int(0.012 * SR), 0.0006, 0.0025)
    add_at(x, press, 0.002, 0.55 if kind != "hover" else 0.18)
    # 壳体：1.4k/2.7k/4.4k 的短模态
    shell = modal(n, [(1380, 0.030, 0.35), (2680, 0.022, 0.22), (4360, 0.014, 0.12)], rng)
    x += shell * (0.5 if kind != "hover" else 0.18)
    if kind in ("click", "back", "close", "open", "confirm", "switch"):
        rel = bp(white(int(0.010 * SR), rng), 2200, 8000) * env_exp(int(0.010 * SR), 0.0006, 0.002)
        add_at(x, rel, 0.055, 0.22)
    if kind == "confirm":
        # 两段确认 + 低沉的锁定感
        add_at(x, modal(int(0.16 * SR), [(196, 0.06, 0.5), (392, 0.04, 0.2)], rng), 0.03, 0.5)
        add_at(x, press, 0.14, 0.35)
    if kind == "switch":
        add_at(x, modal(int(0.12 * SR), [(3100, 0.05, 0.4), (4700, 0.03, 0.2)], rng), 0.02, 0.4)
    if kind == "open":
        add_at(x, modal(int(0.2 * SR), [(168, 0.10, 0.4)], rng), 0.02, 0.4)
    if kind == "close":
        add_at(x, modal(int(0.18 * SR), [(140, 0.09, 0.45)], rng), 0.01, 0.4)
    if kind == "error":
        # 继电器蜂鸣：两下 120Hz 方波
        for k in range(2):
            m = int(0.09 * SR)
            bz = np.sign(np.sin(2 * np.pi * 122 * np.arange(m) / SR)) * env_exp(m, 0.004, 0.05)
            bz = lp(bz, 1800)
            add_at(x, bz, 0.03 + k * 0.13, 0.5)
    if kind == "hover":
        x *= 0.55          # 悬停只给一点触感，不能和按下同响
    x = apply_room(x, rng, rt60=0.18, wet=0.08, damp=5000)
    return x


def gen_pickup(key: str, idx: int) -> np.ndarray:
    rng = rng_for(key)
    n = int(0.75 * SR)
    # 布料/塑料摩擦
    rustle = bp(white(n, rng), 1200, 6000) * env_exp(n, 0.010, 0.10)
    rustle *= 0.6 + 0.4 * np.abs(np.sin(2 * np.pi * rng.uniform(30, 70) * np.arange(n) / SR))
    x = rustle * 0.4
    # 物件磕碰
    clink = modal(n, [(880 + 120 * idx, 0.09, 0.4), (1720, 0.06, 0.25), (3050, 0.04, 0.12)], rng)
    add_at(x, clink, 0.05, 0.7)
    x += lp(white(n, rng), 240) * env_exp(n, 0.004, 0.06) * 0.2
    x = apply_room(x, rng, rt60=0.4, wet=0.2, damp=3800)
    return x


def gen_drop() -> np.ndarray:
    rng = rng_for("world/drop")
    n = int(0.7 * SR)
    x = modal(n, [(110, 0.16, 0.6), (196, 0.11, 0.35), (420, 0.07, 0.2)], rng)
    x += lp(white(n, rng), 600) * env_exp(n, 0.002, 0.055) * 0.55
    add_at(x, modal(int(0.4 * SR), [(1400, 0.06, 0.2), (2600, 0.04, 0.1)], rng), 0.12, 0.35)
    x = apply_room(x, rng, rt60=0.6, wet=0.26, damp=3000)
    return x


def gen_craft() -> np.ndarray:
    rng = rng_for("world/craft")
    n = int(1.0 * SR)
    x = np.zeros(n)
    for k, at in enumerate((0.02, 0.30, 0.52)):
        hit = modal(int(0.25 * SR), [(520, 0.07, 0.4), (1080, 0.05, 0.25), (2200, 0.03, 0.12)], rng)
        nz = bp(white(int(0.05 * SR), rng), 900, 6000) * env_exp(int(0.05 * SR), 0.001, 0.01) * 0.3
        add_at(hit, nz, 0.0, 1.0)
        add_at(x, hit, at, 0.6 + 0.1 * k)
    # 木头摩擦
    add_at(x, bp(pink(int(0.4 * SR), rng), 400, 3000) * env_exp(int(0.4 * SR), 0.05, 0.25) * 0.2, 0.1, 1.0)
    x = apply_room(x, rng, rt60=0.5, wet=0.22, damp=3200)
    return x


def gen_page() -> np.ndarray:
    rng = rng_for("world/page")
    n = int(0.8 * SR)
    x = np.zeros(n)
    for _ in range(5):
        at = rng.uniform(0.0, 0.45)
        m = int(rng.uniform(0.06, 0.14) * SR)
        grain = bp(white(m, rng), 2000, 9000) * env_exp(m, 0.006, 0.05)
        add_at(x, grain, at, rng.uniform(0.25, 0.6))
    x += lp(white(n, rng), 500) * env_exp(n, 0.02, 0.2) * 0.06
    return apply_room(x, rng, rt60=0.35, wet=0.15, damp=5000)


def gen_impact(key: str, kind: str) -> np.ndarray:
    rng = rng_for(key)
    n = int(0.9 * SR)
    if kind == "metal":
        x = modal(n, [(430, 0.55, 0.5), (872, 0.42, 0.35), (1510, 0.3, 0.22),
                      (2630, 0.18, 0.12), (4200, 0.1, 0.06)], rng, spread=0.01)
        x += bp(white(n, rng), 1500, 9000) * env_exp(n, 0.001, 0.012) * 0.4
    elif kind == "glass":
        x = modal(n, [(2600, 0.18, 0.4), (3800, 0.14, 0.3), (5200, 0.10, 0.2),
                      (7100, 0.06, 0.1)], rng, spread=0.02)
        x += hp(white(n, rng), 3000) * env_exp(n, 0.001, 0.16) * 0.5
    else:
        x = modal(n, [(120, 0.16, 0.6), (210, 0.1, 0.3)], rng)
        x += lp(white(n, rng), 700) * env_exp(n, 0.002, 0.05) * 0.6
    return apply_room(x, rng, rt60=0.6, wet=0.24, damp=3600)


def gen_glitch(key: str, idx: int, phase: bool) -> np.ndarray:
    """现实撕裂：位深塌陷 + 采样保持 + 门控碎片，故意不连贯。

    phase 是穿模/切层时那一下更长的下滑撕裂，glitch 是极短的数码爆点。
    """
    rng = rng_for(key)
    dur = (0.20 + 0.07 * idx) if phase else (0.06 + 0.015 * idx)
    n = int(dur * SR)
    t = np.arange(n) / SR
    f0 = rng.uniform(70.0, 240.0)
    base = signal.sawtooth(
        2 * np.pi * f0 * t * (1.0 + 0.4 * np.sin(2 * np.pi * rng.uniform(7.0, 23.0) * t)))
    # 采样保持降采样 + 位深塌陷
    hold = int(rng.integers(2, 9))
    sh = np.repeat(base[::hold], hold)[:n]
    if sh.size < n:
        sh = np.pad(sh, (0, n - sh.size), mode="edge")
    bits = int(rng.integers(3, 6))
    q = np.round(sh * (2 ** (bits - 1))) / (2 ** (bits - 1))
    # 门控碎片：随机压掉几小段，听感像数据包丢失
    gate = np.ones(n)
    for _ in range(int(rng.integers(2, 6))):
        a = int(rng.uniform(0.0, max(dur - 0.02, 0.001)) * SR)
        b = min(a + int(rng.uniform(0.004, 0.02) * SR), n)
        gate[a:b] = rng.uniform(0.0, 0.3)
    x = q * gate * 0.6
    x += hp(white(n, rng), 2500.0) * gate * 0.25
    if phase:
        sweep = np.sin(2 * np.pi * np.cumsum(np.linspace(1800.0, 120.0, n)) / SR)
        x += sweep * np.exp(-t * 6.0) * 0.35
        m = int(0.12 * SR)
        tail = np.zeros(n)
        tail[n - m:] = bp(white(m, rng), 800.0, 6000.0) * np.linspace(1.0, 0.0, m) ** 2
        x += tail * 0.3
    return np.tanh(x * 1.4) * 0.8


def gen_player(key: str, kind: str) -> np.ndarray:
    rng = rng_for(key)
    if kind == "drink":
        n = int(0.9 * SR)
        x = np.zeros(n)
        for k, at in enumerate((0.06, 0.24, 0.42)):
            m = int(0.09 * SR)
            f = 300 + 110 * k
            bub = np.sin(2 * np.pi * (f + 260 * np.arange(m) / m) * np.arange(m) / SR)
            bub *= env_exp(m, 0.004, 0.03)
            add_at(x, bub, at, 0.5)
        x += bp(white(n, rng), 300, 2400) * env_exp(n, 0.02, 0.35) * 0.15
        x += modal(n, [(240, 0.2, 0.25), (480, 0.12, 0.12)], rng) * 0.4
        return apply_room(x, rng, rt60=0.25, wet=0.1, damp=2500)
    if kind == "eat":
        n = int(1.0 * SR)
        x = np.zeros(n)
        for at in (0.06, 0.22, 0.40, 0.58):
            m = int(0.10 * SR)
            crunch = bp(white(m, rng), 700, 7000) * env_exp(m, 0.001, 0.03)
            add_at(x, crunch, at, rng.uniform(0.4, 0.75))
        x += lp(white(n, rng), 300) * env_exp(n, 0.01, 0.2) * 0.2
        return apply_room(x, rng, rt60=0.2, wet=0.08, damp=3000)
    if kind == "punch":
        n = int(0.4 * SR)
        t = np.arange(n) / SR
        whoosh = bp(white(n, rng), 400, 2600) * env_exp(n, 0.02, 0.09) * 0.5
        whoosh *= 0.5 + 0.5 * np.sin(np.pi * np.clip(t / 0.12, 0, 1))
        x = whoosh + modal(n, [(95, 0.07, 0.4), (180, 0.05, 0.2)], rng) * 0.4
        return apply_room(x, rng, rt60=0.3, wet=0.15, damp=3000)
    # throw
    n = int(0.5 * SR)
    t = np.arange(n) / SR
    x = bp(white(n, rng), 500, 4000) * env_exp(n, 0.03, 0.12)
    x *= 0.4 + 0.6 * np.sin(np.pi * np.clip(t / 0.3, 0, 1))
    return apply_room(x, rng, rt60=0.35, wet=0.18, damp=3600)


# ---------------------------------------------------------------- 事件
def gen_arc(idx: int) -> np.ndarray:
    """镇流器电流滋啦：高频电弧 + 120Hz 冲击 + 线圈余振。"""
    rng = rng_for("event/arc_%d" % idx)
    n = int(0.7 * SR)
    x = np.zeros(n)
    for _ in range(rng.integers(3, 7)):
        at = rng.uniform(0.0, 0.35)
        m = int(rng.uniform(0.004, 0.020) * SR)
        z = hp(white(m, rng), 2500) * env_exp(m, 0.0004, 0.004)
        add_at(x, z, at, rng.uniform(0.4, 1.0))
    thump = modal(n, [(120, 0.09, 0.4), (240, 0.05, 0.2)], rng)
    thump += lp(white(n, rng), 400) * env_exp(n, 0.002, 0.03) * 0.5
    x += thump * 0.7
    ring = modal(n, [(2600, 0.18, 0.15), (4100, 0.12, 0.08)], rng)
    x += ring * 0.4
    return apply_room(x, rng, rt60=0.7, wet=0.3, damp=3000)


def gen_event_scream() -> np.ndarray:
    """惨叫：声门脉冲从 640Hz 滑到 380Hz，叠颤音、破音噪声与走廊混响。"""
    rng = rng_for("event/scream_1")
    dur = 2.1
    n = int(dur * SR)
    t = np.arange(n) / SR
    src = glottal(dur, rng, 640.0, 380.0, jitter=0.035, sub=0.18)
    voice = formants(src, [(820, 3.8, 1.0), (1180, 5.0, 0.62), (2900, 7.0, 0.28)])
    voice *= 0.82 + 0.18 * np.sin(2 * np.pi * 6.4 * t)
    voice *= env_exp(n, 0.04, 0.75)
    # 喊到破音时喉部会带出宽带噪声
    rasp = bp(white(n, rng), 500, 5200) * env_exp(n, 0.02, 0.55) * 0.30
    x = np.tanh((voice * 0.9 + rasp) * 1.7) * 0.75
    x *= np.clip((dur - t) / 0.18, 0.0, 1.0)
    return apply_room(x, rng, rt60=1.2, wet=0.34, predelay=0.016, damp=2600)


def gen_event_drag() -> np.ndarray:
    """拖行：3.1Hz 的沉重摩擦涌 + 布料刮地 + 每次拖动到底的闷响。"""
    rng = rng_for("event/drag_1")
    dur = 1.8
    n = int(dur * SR)
    t = np.arange(n) / SR
    swell = (0.5 + 0.5 * np.sin(2 * np.pi * 3.1 * t - 1.2)) ** 2
    scrape = bp(stick_slip(dur, rng, 70.0, 150.0, 0.55), 350, 5200)
    cloth = bp(pink(n, rng), 900, 6000) * (0.35 + 0.65 * swell)
    body = lp(white(n, rng), 260) * swell * 0.55
    x = scrape * 0.55 + cloth * 0.25 + body
    for k in range(5):
        m = int(0.22 * SR)
        thud = modal(m, [(58, 0.10, 0.7), (96, 0.06, 0.3)], rng)
        thud += lp(white(m, rng), 240) * env_exp(m, 0.002, 0.05) * 0.5
        add_at(x, thud, 0.10 + k * 0.323, 0.55)
    return apply_room(x, rng, rt60=0.8, wet=0.26, damp=2400)


def gen_event_thump() -> np.ndarray:
    """重物落地：52Hz 主体 + 宽带冲击 + 两次墙面短反射。"""
    rng = rng_for("event/thump_1")
    dur = 0.95
    n = int(dur * SR)
    x = modal(n, [(52, 0.20, 1.0), (104, 0.13, 0.45), (176, 0.08, 0.22),
                  (310, 0.05, 0.10)], rng)
    x += lp(white(n, rng), 420) * env_exp(n, 0.0015, 0.045) * 0.65
    x += hp(white(n, rng), 1800) * env_exp(n, 0.0008, 0.010) * 0.25
    add_at(x, x[:int(0.35 * SR)] * 0.28, 0.17, 1.0)
    add_at(x, x[:int(0.25 * SR)] * 0.14, 0.33, 1.0)
    return apply_room(x, rng, rt60=0.55, wet=0.22, damp=2000)


def gen_event_cry() -> np.ndarray:
    """抽泣：430Hz 颤音 + 1.35Hz 抽泣包络 + 鼻音共振峰 + 吸气声。"""
    rng = rng_for("event/cry_1")
    dur = 2.9
    n = int(dur * SR)
    t = np.arange(n) / SR
    src = glottal(dur, rng, 470.0, 410.0, jitter=0.04, sub=0.12)
    voice = formants(src, [(430, 4.5, 1.0), (920, 6.0, 0.5), (2400, 8.0, 0.2)])
    sob = (0.5 + 0.5 * np.sin(2 * np.pi * 1.35 * t - 1.9)) ** 2
    voice *= 0.35 + 0.65 * sob
    voice *= 0.80 + 0.20 * np.sin(2 * np.pi * 5.6 * t)
    voice *= env_exp(n, 0.08, 1.3)
    sniff = bp(white(n, rng), 700, 4800) * (0.35 + 0.65 * sob) * 0.08
    x = voice * 0.85 + sniff
    x *= np.clip((dur - t) / 0.25, 0.0, 1.0)
    return apply_room(x, rng, rt60=0.7, wet=0.22, damp=3000)


def gen_event_phone() -> np.ndarray:
    """老式电话铃：440+480Hz 双音，0.95s 周期响两次，带铃锤瞬态。"""
    rng = rng_for("event/phone_1")
    dur = 2.34
    n = int(dur * SR)
    x = np.zeros(n)
    for k in range(2):
        m = int(0.72 * SR)
        tt = np.arange(m) / SR
        ring = (np.sin(2 * np.pi * 440 * tt) + np.sin(2 * np.pi * 480 * tt)) * 0.5
        ring *= 0.65 + 0.35 * np.sin(2 * np.pi * 20 * tt)
        bell = modal(m, [(880, 0.30, 0.25), (1320, 0.20, 0.15), (1760, 0.12, 0.08)], rng)
        hit = (ring * 0.55 + bell) * env_exp(m, 0.004, 0.22)
        add_at(x, hit, 0.12 + k * 0.95, 0.9)
    x += bp(white(n, rng), 200, 3000) * 0.02
    return apply_room(x, rng, rt60=0.9, wet=0.28, damp=3000)



def gen_l6_scuttle() -> np.ndarray:
    rng = rng_for("l6/scuttle_1")
    n = int(1.1 * SR)
    x = np.zeros(n)
    for _ in range(rng.integers(18, 30)):
        at = rng.uniform(0.0, 0.85)
        m = int(rng.uniform(0.004, 0.012) * SR)
        z = bp(white(m, rng), 1200, 7000) * env_exp(m, 0.0004, 0.004)
        add_at(x, z, at, rng.uniform(0.15, 0.6))
    x = apply_room(x, rng, rt60=0.5, wet=0.25, damp=3500)
    return x


def gen_l6_scratch() -> np.ndarray:
    rng = rng_for("l6/scratch_1")
    n = int(1.3 * SR)
    x = np.zeros(n)
    for at in (0.05, 0.55):
        m = int(0.42 * SR)
        src = stick_slip(0.42, rng, 180.0, 300.0, 0.6)
        z = bp(src, 900, 8000) * env_exp(m, 0.02, 0.22)
        add_at(x, z, at, 0.7)
    return apply_room(x, rng, rt60=0.45, wet=0.22, damp=4000)


# ---------------------------------------------------------------- 主流程
def build_all() -> list[tuple[str, callable]]:
    jobs: list[tuple[str, callable]] = []
    jobs.append(("amb/l0_hum", lambda: (gen_l0_hum(), True, 2.0)))
    for i in range(4):
        jobs.append(("amb/hum_%d" % i, (lambda i=i: (gen_hum(i), True, 1.5))))
    for i in range(5):
        jobs.append(("amb/drone_%d" % i, (lambda i=i: (gen_drone(i), True, 1.5))))
    for i in (1, 2, 3):
        jobs.append(("amb/low_%d" % i, (lambda i=i: (gen_low(i), True, 1.5))))

    for i in (1, 2, 3):
        jobs.append(("music/ambient_%d" % i,
                     (lambda i=i: (gen_music(i), True, 3.0))))

    for surf in ("carpet", "concrete", "metal", "water", "wood", "grass", "snow"):
        for i in range(6):
            jobs.append(("footstep/%s_%d" % (surf, i),
                         (lambda s=surf, i=i: (footstep("footstep/%s_%d" % (s, i), s, i), False, 0))))

    for i in (1, 2, 3):
        jobs.append(("breath/in_%d" % i, (lambda i=i: (gen_breath("breath/in_%d" % i, True, i), False, 0))))
        jobs.append(("breath/out_%d" % i, (lambda i=i: (gen_breath("breath/out_%d" % i, False, i), False, 0))))
    for i in (1, 2, 3):
        jobs.append(("heart/beat_%d" % i, (lambda i=i: (gen_heartbeat("heart/beat_%d" % i, i), False, 0))))
    jobs.append(("body/tinnitus_1", lambda: (gen_tinnitus(), True, 1.2)))

    hound_base = (78.0, 66.0, 88.0, 58.0)
    for i, b in enumerate(hound_base):
        jobs.append(("entity/hound_%d" % (i + 1),
                     (lambda b=b, i=i: (gen_growl("entity/hound_%d" % (i + 1), b, 1.6 + 0.2 * i), False, 0))))
    for i in range(3):
        jobs.append(("entity/stealer_%d" % (i + 1),
                     (lambda i=i: (gen_growl("entity/stealer_%d" % (i + 1), 150.0 + 12 * i, 2.2, snarl=False,
                                             whispery=0.72), False, 0))))
    for i in range(3):
        jobs.append(("entity/smiler_%d" % (i + 1),
                     (lambda i=i: (gen_smiler("entity/smiler_%d" % (i + 1)), False, 0))))
    for i in range(3):
        jobs.append(("entity/party_%d" % (i + 1),
                     (lambda i=i: (gen_party("entity/party_%d" % (i + 1)), False, 0))))
    growl_base = (62.0, 96.0, 74.0, 52.0, 110.0)
    for i, b in enumerate(growl_base):
        jobs.append(("entity/growl_%d" % (i + 1),
                     (lambda b=b, i=i: (gen_growl("entity/growl_%d" % (i + 1), b, 1.1 + 0.15 * i), False, 0))))
    for i in range(3):
        jobs.append(("entity/step_%d" % (i + 1), (lambda i=i: (gen_entity_step(i), False, 0))))
    for i in range(2):
        jobs.append(("entity/death_%d" % (i + 1), (lambda i=i: (gen_entity_death(i), False, 0))))

    for i in range(4):
        jobs.append(("door/open_%d" % (i + 1),
                     (lambda i=i: (gen_door("door/open_%d" % (i + 1), True, i), False, 0))))
        jobs.append(("door/close_%d" % (i + 1),
                     (lambda i=i: (gen_door("door/close_%d" % (i + 1), False, i), False, 0))))

    for kind in ("hover", "click", "back", "close", "open", "confirm", "switch", "error"):
        jobs.append(("ui/%s" % kind, (lambda k=kind: (gen_ui("ui/%s" % k, k), False, 0))))

    for i in range(2):
        jobs.append(("world/pickup_%d" % (i + 1),
                     (lambda i=i: (gen_pickup("world/pickup_%d" % (i + 1), i), False, 0))))
    jobs.append(("world/drop", lambda: (gen_drop(), False, 0)))
    jobs.append(("world/craft", lambda: (gen_craft(), False, 0)))
    jobs.append(("world/page", lambda: (gen_page(), False, 0)))
    for i, base in enumerate((95.0, 130.0, 72.0)):
        jobs.append(("world/creak_%d" % (i + 1),
                     (lambda i=i, b=base: (gen_creak("world/creak_%d" % (i + 1), b, 1.1 + 0.3 * i), False, 0))))
    # 墙里/隔壁的低语：与 L6 幻觉同一套共振峰模型，换种子与音高
    jobs.append(("world/whisper_1", lambda: (gen_l6_whisper("world/whisper_1"), False, 0)))

    for kind in ("glass", "metal", "soft"):
        jobs.append(("impact/%s_1" % kind,
                     (lambda k=kind: (gen_impact("impact/%s_1" % k, k), False, 0))))

    for i in range(4):
        jobs.append(("glitch/glitch_%d" % (i + 1),
                     (lambda i=i: (gen_glitch("glitch/glitch_%d" % (i + 1), i, False), False, 0))))
    for i in range(5):
        jobs.append(("glitch/phase_%d" % (i + 1),
                     (lambda i=i: (gen_glitch("glitch/phase_%d" % (i + 1), i, True), False, 0))))

    jobs.append(("player/drink", lambda: (gen_player("player/drink", "drink"), False, 0)))
    jobs.append(("player/eat", lambda: (gen_player("player/eat", "eat"), False, 0)))
    jobs.append(("player/punch_1", lambda: (gen_player("player/punch_1", "punch"), False, 0)))
    jobs.append(("player/punch_2", lambda: (gen_player("player/punch_2", "punch"), False, 0)))
    jobs.append(("player/throw", lambda: (gen_player("player/throw", "throw"), False, 0)))

    for i in range(3):
        jobs.append(("event/arc_%d" % (i + 1), (lambda i=i: (gen_arc(i), False, 0))))
    jobs.append(("event/scream_1", lambda: (gen_event_scream(), False, 0)))
    jobs.append(("event/drag_1", lambda: (gen_event_drag(), False, 0)))
    jobs.append(("event/thump_1", lambda: (gen_event_thump(), False, 0)))
    jobs.append(("event/cry_1", lambda: (gen_event_cry(), False, 0)))
    jobs.append(("event/phone_1", lambda: (gen_event_phone(), False, 0)))

    jobs.append(("l6/guide_waves", lambda: (gen_l6_waves(), True, 1.5)))
    jobs.append(("l6/wall_friction", lambda: (gen_l6_friction(), True, 0.6)))
    jobs.append(("l6/whisper_1", lambda: (gen_l6_whisper("l6/whisper_1"), False, 0)))
    jobs.append(("l6/scuttle_1", lambda: (gen_l6_scuttle(), False, 0)))
    jobs.append(("l6/scratch_1", lambda: (gen_l6_scratch(), False, 0)))
    return jobs


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="只生成前缀匹配的键")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()

    if not Path(FF).exists():
        print("找不到 ffmpeg: " + FF, file=sys.stderr)
        return 2
    TMP.mkdir(parents=True, exist_ok=True)

    jobs = build_all()
    if args.list:
        for k, _ in jobs:
            print(k)
        return 0
    if args.only:
        jobs = [j for j in jobs if j[0].startswith(args.only)]
    if not jobs:
        print("没有匹配的键", file=sys.stderr)
        return 2

    print("生成 %d 个素材 -> %s" % (len(jobs), OUT))
    for key, fn in jobs:
        res = fn()
        x, loop, fade = res
        save(key, x, loop=loop, fade=fade)

    print("\n%-22s %6s %3s %7s %8s %8s %7s %7s %6s" %
          ("key", "dur", "ch", "KB", "LUFS", "dBTP", "RMS", "gain", "basis"))
    for r in ROWS:
        print("%-22s %6.2f %3d %7.1f %8.1f %8.1f %7.1f %+7.1f %6s" %
              (r["key"], r["dur"], r["ch"], r["kb"], r["lufs"], r["peak"],
               r["rms"], r["gain"], r["basis"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
