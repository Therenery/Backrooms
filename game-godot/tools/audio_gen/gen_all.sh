#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 后室游戏音频合成脚本（全量可复现）
#
# 生成 17 个索引键的素材（assets/audio 下）：
#   heart/beat_1, heart/beat_2        心跳两连音
#   breath/in_1, breath/out_1         喘息进气 / 出气
#   player/drink, player/eat          饮水 / 进食
#   player/punch_1, player/punch_2    挥拳（击空变体）
#   player/throw                      投掷
#   entity/step_1..3                  实体脚步三变体
#   entity/death_1..2                 实体死亡两变体
#   music/ambient_1..3                环境音乐三首（120s 无缝循环）
#
# 全部用 ffmpeg 滤镜合成，无第三方素材，CC0。
#
# 规格：
#   Ogg Vorbis 44.1kHz；音效单声道峰值 -3 dBFS（单文件 <=300KB）；
#   音乐立体声峰值 -14 dBFS（单文件 <=3MB）。
#   音乐所有振幅调制频率均取 1/120s 的整数倍，首尾波形严格同相，
#   回声在 2s 内进入稳态，因此整首可无缝循环。
#
# 用法（Git Bash）：
#   bash tools/audio_gen/gen_all.sh
# 环境变量 FF 可覆盖 ffmpeg 路径。
# ---------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/assets/audio"
TMP="${TMPDIR:-/tmp}/backrooms_audio_gen"
# 全局规则：临时文件一律走 F 盘
TMP="F:/__AI__/tmp/backrooms_audio_gen"
mkdir -p "$TMP"

FF="${FF:-F:/__AI__/tools/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe}"
"$FF" -version >/dev/null

SR=44100

# 把 wav 峰值归一到目标 dBFS 后编码 ogg
# 用法: encode <wav> <out.ogg> <target_db> <extra_ffmpeg_args...>
encode() {
	local wav="$1" out="$2" tgt="$3"; shift 3
	local peak gain
	peak=$("$FF" -hide_banner -i "$wav" -af volumedetect -f null - 2>&1 \
		| grep max_volume | sed 's/.*max_volume: //; s/ dB//')
	gain=$(awk -v p="$peak" -v t="$tgt" 'BEGIN{printf "%.3f", t-p}')
	"$FF" -hide_banner -loglevel error -y -i "$wav" \
		-af "volume=${gain}dB" "$@" -c:a libvorbis "$out"
	echo "  -> $out ($(du -h "$out" | cut -f1))"
}

# lavfi 信号源 -> 单声道 wav
# 用法: synth_mono <aevalsrc表达式> <时长s> <后级滤镜|-> <wav路径>
synth_mono() {
	local expr="$1" dur="$2" post="$3" wav="$4"
	local args=(-f lavfi -i "aevalsrc='${expr}':s=${SR}:d=${dur}")
	if [ "$post" = "-" ]; then
		"$FF" -hide_banner -loglevel error -y "${args[@]}" -ac 1 -ar $SR "$wav"
	else
		"$FF" -hide_banner -loglevel error -y "${args[@]}" -af "$post" -ac 1 -ar $SR "$wav"
	fi
}

echo "== 心跳 =="
# beat_1：58Hz 主脉冲 + 116Hz 泛音，重一下
synth_mono "0.9*sin(2*PI*58*t)*exp(-22*t)+0.35*sin(2*PI*116*t)*exp(-35*t)" 0.35 - "$TMP/heart_beat_1.wav"
encode "$TMP/heart_beat_1.wav" "$OUT/heart/beat_1.ogg" -3
# beat_2：45Hz，第二下，更轻更快收
synth_mono "0.55*sin(2*PI*45*t)*exp(-26*t)+0.2*sin(2*PI*90*t)*exp(-40*t)" 0.35 - "$TMP/heart_beat_2.wav"
encode "$TMP/heart_beat_2.wav" "$OUT/heart/beat_2.ogg" -3

echo "== 呼吸 =="
# 进气：白噪声带通 850Hz，上升包络
synth_mono "(random(0)*2-1)*pow(t/1.2,1.4)" 1.2 "bandpass=f=850:w=600" "$TMP/breath_in.wav"
encode "$TMP/breath_in.wav" "$OUT/breath/in_1.ogg" -3
# 出气：白噪声带通 650Hz，下降包络
synth_mono "(random(0)*2-1)*pow(1-t/1.2,1.4)" 1.2 "bandpass=f=650:w=500" "$TMP/breath_out.wav"
encode "$TMP/breath_out.wav" "$OUT/breath/out_1.ogg" -3

echo "== 饮水 =="
# 四个递升气泡 + 开头轻微吞咽噪声
synth_mono "exp(-60*abs(t-0.08))*sin(2*PI*330*t)+exp(-60*abs(t-0.22))*sin(2*PI*430*t)+exp(-55*abs(t-0.36))*sin(2*PI*540*t)+exp(-70*abs(t-0.5))*sin(2*PI*650*t)+0.4*(random(0)*2-1)*exp(-25*t)" \
	0.6 "highpass=f=180,lowpass=f=1400" "$TMP/drink.wav"
encode "$TMP/drink.wav" "$OUT/player/drink.ogg" -3

echo "== 进食 =="
# 两声咀嚼：噪声脆响 + 低频咬合
synth_mono "(random(0)*2-1)*(exp(-55*abs(t-0.12))+exp(-60*abs(t-0.52)))+0.6*sin(2*PI*90*t)*exp(-30*abs(t-0.12))+0.6*sin(2*PI*80*t)*exp(-30*abs(t-0.52))" \
	0.8 "highpass=f=80,lowpass=f=4000" "$TMP/eat.wav"
encode "$TMP/eat.wav" "$OUT/player/eat.ogg" -3

echo "== 挥拳 / 投掷 =="
# punch_1：噪声快速扫过带通 1100Hz 的 bell 包络
synth_mono "(random(0)*2-1)*exp(-9*abs(t-0.07))" 0.22 "bandpass=f=1100:w=800" "$TMP/punch_1.wav"
encode "$TMP/punch_1.wav" "$OUT/player/punch_1.ogg" -3
# punch_2：更短促，带通 900Hz
synth_mono "(random(0)*2-1)*exp(-12*abs(t-0.06))" 0.2 "bandpass=f=900:w=700" "$TMP/punch_2.wav"
encode "$TMP/punch_2.wav" "$OUT/player/punch_2.ogg" -3
# throw：更长的 whoosh，叠加 180->270Hz 上升音
synth_mono "(random(0)*2-1)*exp(-7*abs(t-0.18))+0.25*sin(2*PI*(180*t+100*t*t))*exp(-5*abs(t-0.2))" \
	0.45 "bandpass=f=800:w=600" "$TMP/throw.wav"
encode "$TMP/throw.wav" "$OUT/player/throw.ogg" -3

echo "== 实体脚步 =="
# step_1：48Hz 重击 + 短噪声
synth_mono "1.0*sin(2*PI*48*t)*exp(-10*t)+0.5*(random(0)*2-1)*exp(-70*t)" 0.4 "lowpass=f=420" "$TMP/step_1.wav"
encode "$TMP/step_1.wav" "$OUT/entity/step_1.ogg" -3
# step_2：62Hz，收得快一点
synth_mono "0.95*sin(2*PI*62*t)*exp(-13*t)+0.4*(random(0)*2-1)*exp(-80*t)" 0.4 "lowpass=f=420" "$TMP/step_2.wav"
encode "$TMP/step_2.wav" "$OUT/entity/step_2.ogg" -3
# step_3：40Hz 最沉，衰减最慢
synth_mono "1.0*sin(2*PI*40*t)*exp(-8*t)+0.55*(random(0)*2-1)*exp(-65*t)" 0.4 "lowpass=f=380" "$TMP/step_3.wav"
encode "$TMP/step_3.wav" "$OUT/entity/step_3.ogg" -3

echo "== 实体死亡 =="
# death_1：90->30Hz 下滑 + 噪声尾
synth_mono "sin(2*PI*(90*t-18.75*t*t))*exp(-2.2*t)+0.3*(random(0)*2-1)*exp(-2.8*t)" 1.6 "lowpass=f=900" "$TMP/death_1.wav"
encode "$TMP/death_1.wav" "$OUT/entity/death_1.ogg" -3
# death_2：110->25Hz，收得更干脆
synth_mono "sin(2*PI*(110*t-26.6*t*t))*exp(-2.6*t)+0.35*(random(0)*2-1)*exp(-3*t)" 1.6 "lowpass=f=900" "$TMP/death_2.wav"
encode "$TMP/death_2.wav" "$OUT/entity/death_2.ogg" -3

echo "== 环境音乐 =="
# 三首均 120s、立体声、全部正弦叠加。
# 无缝循环原理：所有载波频率 f 满足 f*120 为整数（相位闭合），
# 振幅调制频率全部为 1/120 的整数倍（k/120 Hz），首尾同相。
# aecho 有启动瞬态（延迟线初始为空），所以生成 122s、裁掉前 2s，
# 取回声进入稳态后的 [2,122) 整周期窗口，循环回接无电平台阶。
# 左右声道 LFO 相位错开，保证立体声宽度。

# ambient_1 低频压迫：41.2/55/82.5/110Hz 深沉叠音，缓慢起伏
M1_L="0.5*sin(2*PI*41.2*t)*(0.6+0.4*sin(2*PI*t/40))+0.45*sin(2*PI*55*t)*(0.6+0.4*sin(2*PI*t/30+1.5))+0.35*sin(2*PI*82.5*t)*(0.6+0.4*sin(2*PI*t/24+3))+0.25*sin(2*PI*110.3*t)*(0.5+0.5*sin(2*PI*t/60+0.7))+0.25*sin(2*PI*55.35*t)"
M1_R="0.5*sin(2*PI*41.2*t)*(0.6+0.4*sin(2*PI*t/40+2.1))+0.45*sin(2*PI*55*t)*(0.6+0.4*sin(2*PI*t/30+0.5))+0.35*sin(2*PI*82.5*t)*(0.6+0.4*sin(2*PI*t/24+1.2))+0.25*sin(2*PI*110.3*t)*(0.5+0.5*sin(2*PI*t/60+2.6))+0.25*sin(2*PI*55.4*t)"
"$FF" -hide_banner -loglevel error -y -f lavfi \
	-i "aevalsrc='${M1_L}|${M1_R}':s=${SR}:d=122" \
	-af "lowpass=f=320,aecho=0.6:0.4:120|200:0.25|0.18" -ss 2 -t 120 -ar $SR "$TMP/ambient_1.wav"
encode "$TMP/ambient_1.wav" "$OUT/music/ambient_1.ogg" -14

# ambient_2 金属嗡鸣：110Hz 基频 + 220.8/221.9/330.5/442Hz 失谐上泛音，13Hz 环形颤动
M2_L="sin(2*PI*110*t)*(0.55+0.25*sin(2*PI*13*t))+0.4*sin(2*PI*220.8*t)*(0.5+0.3*sin(2*PI*t/30+1))+0.35*sin(2*PI*221.9*t)*(0.5+0.3*sin(2*PI*t/40+2))+0.22*sin(2*PI*330.5*t)*(0.5+0.3*sin(2*PI*t/24+3))+0.15*sin(2*PI*442*t)*(0.5+0.5*sin(2*PI*t/60+0.4))"
M2_R="sin(2*PI*110*t)*(0.55+0.25*sin(2*PI*13*t+3.1))+0.4*sin(2*PI*220.8*t)*(0.5+0.3*sin(2*PI*t/30+2.8))+0.35*sin(2*PI*221.9*t)*(0.5+0.3*sin(2*PI*t/40+0.9))+0.22*sin(2*PI*330.5*t)*(0.5+0.3*sin(2*PI*t/24+1.7))+0.15*sin(2*PI*442*t)*(0.5+0.5*sin(2*PI*t/60+2.2))"
"$FF" -hide_banner -loglevel error -y -f lavfi \
	-i "aevalsrc='${M2_L}|${M2_R}':s=${SR}:d=122" \
	-af "lowpass=f=1400,aecho=0.5:0.35:150|230:0.3|0.2" -ss 2 -t 120 -ar $SR "$TMP/ambient_2.wav"
encode "$TMP/ambient_2.wav" "$OUT/music/ambient_2.ogg" -14

# ambient_3 空旷回响：稀疏 55/110/165/220Hz，长回声，透风感
M3_L="0.4*sin(2*PI*55*t)*(0.5+0.5*sin(2*PI*t/60))+0.3*sin(2*PI*110*t)*(0.5+0.5*sin(2*PI*t/40+1.8))+0.22*sin(2*PI*165*t)*(0.4+0.4*sin(2*PI*t/30+2.6))+0.15*sin(2*PI*220.5*t)*(0.4+0.4*sin(2*PI*t/24+0.9))"
M3_R="0.4*sin(2*PI*55*t)*(0.5+0.5*sin(2*PI*t/60+2.5))+0.3*sin(2*PI*110*t)*(0.5+0.5*sin(2*PI*t/40+3.4))+0.22*sin(2*PI*165*t)*(0.4+0.4*sin(2*PI*t/30+1.1))+0.15*sin(2*PI*220.5*t)*(0.4+0.4*sin(2*PI*t/24+2.9))"
"$FF" -hide_banner -loglevel error -y -f lavfi \
	-i "aevalsrc='${M3_L}|${M3_R}':s=${SR}:d=122" \
	-af "lowpass=f=800,aecho=0.7:0.5:310|470:0.35|0.28" -ss 2 -t 120 -ar $SR "$TMP/ambient_3.wav"
encode "$TMP/ambient_3.wav" "$OUT/music/ambient_3.ogg" -14

echo "全部完成。清理临时目录："
rm -rf "$TMP"
