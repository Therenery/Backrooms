#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 环境事件音合成（可选音频字幕用）。全部 ffmpeg 滤镜本地生成，CC0。
#
# 生成 assets/audio/event/ 下 5 个一次性音效：
#   scream_1  远处惨叫
#   drag_1    拖行摩擦
#   thump_1   头顶敲击
#   cry_1     墙后哭声
#   phone_1   远处电话铃（两声）
#
# 放在 event/ 而不是 amb/：audio.gd 会把 amb/ 前缀的流自动置 loop=true，
# 这些是一次性音效，循环会出问题。
#
# 用法（Git Bash）：
#   bash tools/audio_gen/gen_amb.sh
# 环境变量 FF 可覆盖 ffmpeg 路径。
# ---------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/assets/audio/event"
TMP="F:/__AI__/tmp/backrooms_amb_event"
mkdir -p "$OUT" "$TMP"

FF="${FF:-F:/__AI__/tools/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe}"
"$FF" -version >/dev/null

SR=44100

encode() {
	local wav="$1" out="$2" tgt="$3"
	local peak gain
	peak=$("$FF" -hide_banner -i "$wav" -af volumedetect -f null - 2>&1 \
		| grep max_volume | sed 's/.*max_volume: //; s/ dB//')
	gain=$(awk -v p="$peak" -v t="$tgt" 'BEGIN{printf "%.3f", t-p}')
	"$FF" -hide_banner -loglevel error -y -i "$wav" \
		-af "volume=${gain}dB" -c:a libvorbis -q:a 5 "$out"
	echo "  -> $out"
}

synth_mono() {
	local expr="$1" dur="$2" post="$3" wav="$4"
	"$FF" -hide_banner -loglevel error -y \
		-f lavfi -i "aevalsrc='${expr}':s=${SR}:d=${dur}" \
		-af "$post" -ac 1 -ar $SR "$wav"
}

echo "== 惨叫 =="
# 620->390Hz 下滑 + 6Hz 颤音 + 气声；短回声当作远处的反射。
synth_mono "(sin(2*PI*(620*t-85*t*t))+0.5*sin(4*PI*(620*t-85*t*t))+0.25*sin(6*PI*(620*t-85*t*t)))*(0.6+0.25*sin(2*PI*6.2*t))*exp(-1.1*t)+0.12*(random(0)*2-1)*exp(-2.2*t)" \
	1.8 "highpass=f=300,lowpass=f=3400,aecho=0.6:0.35:160|290:0.25|0.15" "$TMP/scream.wav"
encode "$TMP/scream.wav" "$OUT/scream_1.ogg" -6

echo "== 拖行 =="
# 3.1Hz 起伏的摩擦噪声 + 低沉的刮擦基音。
synth_mono "(random(0)*2-1)*(0.35+0.35*sin(2*PI*3.1*t))*(1-exp(-9*t))*exp(-0.55*t)+0.15*sin(2*PI*(130*t+35*sin(2*PI*2.7*t)))" \
	1.8 "highpass=f=70,lowpass=f=1100" "$TMP/drag.wav"
encode "$TMP/drag.wav" "$OUT/drag_1.ogg" -6

echo "== 敲击 =="
# 52Hz 重击 + 短噪声，低通 520Hz，两次短反射。
synth_mono "1.0*sin(2*PI*52*t)*exp(-14*t)+0.45*(random(0)*2-1)*exp(-55*t)" \
	0.8 "lowpass=f=520,aecho=0.5:0.3:90|150:0.2|0.12" "$TMP/thump.wav"
encode "$TMP/thump.wav" "$OUT/thump_1.ogg" -4

echo "== 哭声 =="
# 430Hz 带 5.3Hz 颤音，1.35Hz 抽泣包络，加一点气声。
synth_mono "(sin(2*PI*(430*t+12*sin(2*PI*5.3*t)))+0.35*sin(4*PI*(430*t+12*sin(2*PI*5.3*t))))*(0.45+0.55*sin(2*PI*1.35*t))*exp(-0.35*t)+0.08*(random(0)*2-1)*(0.5+0.5*sin(2*PI*1.35*t))" \
	2.6 "highpass=f=280,lowpass=f=2000,aecho=0.55:0.3:180|310:0.22|0.14" "$TMP/cry.wav"
encode "$TMP/cry.wav" "$OUT/cry_1.ogg" -8

echo "== 电话铃 =="
# 440+480Hz 双音，0.95s 周期里响 0.55s，像远处响了两次。
synth_mono "(sin(2*PI*440*t)+sin(2*PI*480*t))*0.45*lt(mod(t,0.95),0.55)*exp(-0.3*t)" \
	2.1 "bandpass=f=460:w=260,aecho=0.4:0.25:140|240:0.2|0.12" "$TMP/phone.wav"
encode "$TMP/phone.wav" "$OUT/phone_1.ogg" -9

echo "全部完成。"
