#!/usr/bin/env python3
"""音频体检：时长 / 采样率 / 响度 / 峰值 / 谱心 / 静音比例。

用法：
  PYTHONPATH=/tmp/pylibs python3 tools/audio_gen/analyze_audio.py [文件或目录...]

只依赖 numpy + imageio-ffmpeg（自带 ffmpeg 二进制）。用来在改素材前后对比，
以及确认响度统一后没有削波。
"""
import os
import subprocess
import sys

import numpy as np
import imageio_ffmpeg

FF = imageio_ffmpeg.get_ffmpeg_exe()
SR = 48000


def decode(path):
    raw = subprocess.run(
        [FF, "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
        capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32)


def stats(path):
    x = decode(path)
    if x.size == 0:
        return None
    dur = x.size / SR
    peak = float(np.max(np.abs(x)))
    rms = float(np.sqrt(np.mean(x ** 2)))
    # 谱心：用 1 秒窗口的平均幅度谱算
    win = min(x.size, SR)
    seg = x[:win] * np.hanning(win)
    mag = np.abs(np.fft.rfft(seg))
    freqs = np.fft.rfftfreq(win, 1.0 / SR)
    centroid = float((mag * freqs).sum() / max(mag.sum(), 1e-9))
    # 静音比例：-50 dBFS 以下视为静音
    quiet = float(np.mean(np.abs(x) < 0.00316))
    return dur, peak, rms, centroid, quiet


def main(args):
    paths = []
    for a in args:
        if os.path.isdir(a):
            for root, _, files in os.walk(a):
                for f in sorted(files):
                    if f.endswith((".ogg", ".wav")):
                        paths.append(os.path.join(root, f))
        else:
            paths.append(a)
    print(f"{'file':44s} {'dur':>6s} {'peak':>7s} {'rms':>7s} {'cent':>7s} {'quiet':>6s}")
    for p in paths:
        s = stats(p)
        if s is None:
            print(f"{p:44s} EMPTY")
            continue
        dur, peak, rms, cent, quiet = s
        print(f"{os.path.relpath(p):44s} {dur:6.2f} {20*np.log10(max(peak,1e-9)):7.1f} "
              f"{20*np.log10(max(rms,1e-9)):7.1f} {cent:7.0f} {quiet*100:5.0f}%")


if __name__ == "__main__":
    main(sys.argv[1:] or ["assets/audio"])
