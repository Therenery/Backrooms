# 音频索引与素材（AUDIO）

本文档对应 `scripts/core/audio_manifest.gd`（由 `tools/gen_audio_manifest.gd` 扫描
`assets/audio/` 自动生成）与 `scripts/core/audio.gd` 的加载逻辑。

## 总览

- 索引键总数：**103**（`audio_manifest.gd` 的 `FILES`，每键在运行时注册为 3 种形式：
  相对名 / 文件名 / `res://` 路径，故 audio.gd 启动日志显示 309 个索引条目；
  历史版本 76 键 × 3 = 228）。
- 素材目录：`assets/audio/`，全 Ogg Vorbis、44.1 kHz。
- 清单与文件差集：**空**（2026-10-26 校验，双向 `comm` 均为空）。
- 新增 17 键由 `tools/audio_gen/gen_all.sh` 用 ffmpeg 滤镜本地合成；
  L6 的 5 个听觉导航键由 `tools/audio_gen/gen_l6.py` 用 numpy + ffmpeg 合成；
  音频字幕的 5 个环境事件音由 `tools/audio_gen/gen_amb.sh` 用 ffmpeg 合成。
  全部无第三方素材，CC0（见 CREDITS.md）。

## key 一览

### 原有 76 键（本批未改动）

| 前缀 | 数量 | 说明 |
| --- | --- | --- |
| amb/ | 11 | 环境底噪：drone_0..4、hum_0..3、low_1..3（loop=true） |
| door/ | 6 | close_1..4、open_1..2 |
| entity/ | 5 | growl_1..5 |
| footstep/ | 25 | carpet/concrete/grass/snow/wood 各 _0..4 |
| glitch/ | 9 | glitch_1..4、phase_1..5 |
| impact/ | 3 | glass_1、metal_1、soft_1 |
| ui/ | 8 | back、click、close、confirm、error、hover、open、switch |
| world/ | 9 | craft、creak_1..3、drop、page、pickup_1..2 |

### 本批新增 17 键（全部 ffmpeg 合成）

| key | 时长 | 声道 | 峰值 | 大小 | 内容 |
| --- | --- | --- | --- | --- | --- |
| heart/beat_1 | 0.35 s | 1 | -2.9 dB | 4.9 KB | 主心跳：58Hz 正弦脉冲 + 116Hz 泛音 |
| heart/beat_2 | 0.35 s | 1 | -2.9 dB | 5.1 KB | 次心跳：45Hz，更轻更快收 |
| breath/in_1 | 1.20 s | 1 | -2.9 dB | 13.1 KB | 进气：白噪声带通 850Hz，上升包络 |
| breath/out_1 | 1.20 s | 1 | -3.0 dB | 13.1 KB | 出气：带通 650Hz，下降包络 |
| player/drink | 0.60 s | 1 | -3.1 dB | 5.9 KB | 饮水：四个递升气泡 + 吞咽噪声 |
| player/eat | 0.80 s | 1 | -2.9 dB | 9.3 KB | 进食：两声咀嚼（噪声脆响 + 90/80Hz 咬合） |
| player/punch_1 | 0.22 s | 1 | -3.1 dB | 5.2 KB | 挥拳：噪声 bell 包络过带通 1100Hz |
| player/punch_2 | 0.20 s | 1 | -3.1 dB | 5.0 KB | 挥拳变体：带通 900Hz，更短促 |
| player/throw | 0.45 s | 1 | -2.9 dB | 7.0 KB | 投掷：长 whoosh + 180→270Hz 上升音 |
| entity/step_1 | 0.40 s | 1 | -3.1 dB | 4.5 KB | 实体脚步：48Hz 重击 + 短噪声 |
| entity/step_2 | 0.40 s | 1 | -3.0 dB | 4.8 KB | 62Hz，收得快 |
| entity/step_3 | 0.40 s | 1 | -2.9 dB | 4.4 KB | 40Hz，最沉最慢 |
| entity/death_1 | 1.60 s | 1 | -2.9 dB | 13.5 KB | 死亡：90→30Hz 下滑 + 噪声尾 |
| entity/death_2 | 1.60 s | 1 | -2.9 dB | 14.1 KB | 110→25Hz，收得更干脆 |
| music/ambient_1 | 120.0 s | 2 | -14.0 dB | 343.2 KB | 低频压迫：41.2/55/82.5/110Hz 叠音 |
| music/ambient_2 | 120.0 s | 2 | -14.0 dB | 524.9 KB | 金属嗡鸣：110Hz 基频 + 失谐上泛音 |
| music/ambient_3 | 120.0 s | 2 | -13.6 dB | 397.0 KB | 空旷回响：稀疏 55/110/165/220Hz + 长回声 |

规格达标情况：音效全单声道、峰值 ≈ -3 dBFS、最大 14.1 KB（上限 300 KB）；
音乐全立体声、峰值 ≈ -14 dBFS、最大 524.9 KB（上限 3 MB）。

### Level 6 听觉导航 5 键（`tools/audio_gen/gen_l6.py`）

| key | 时长 | 声道 | 峰值 | 大小 | 内容 |
| --- | --- | --- | --- | --- | --- |
| l6/guide_waves | 24.0 s | 1 | -9.3 dB | 205.0 KB | 极轻风压 + 7.5s 周期海浪，loop |
| l6/wall_friction | 3.0 s | 1 | -8.7 dB | 31.6 KB | 1.6~7.2kHz 高频颗粒 + 5.7/9.3Hz 颤动，loop |
| l6/scuttle_1 | 0.8 s | 1 | -3.2 dB | 10.7 KB | 16 下细碎敲击，爬行感 |
| l6/whisper_1 | 3.2 s | 1 | -4.3 dB | 34.6 KB | 三个共振峰（620/1450/2650Hz）+ 音节包络 |
| l6/scratch_1 | 1.2 s | 1 | -3.5 dB | 12.0 KB | 指甲刮混凝土，两下 |

`l6/guide_waves` 与 `l6/wall_friction` 在运行时由
`Audio.get_loop_sample()` 置 `loop=true`；交叉淡化把循环接缝抹平。
L6 的 SFX 短混响由 `Audio.set_l6_room(true)` 临时挂在 SFX 总线上，
离开层级时移除。素材参数与生成过程见 `docs/MAZE.md` 2.4。

### 音频字幕的 5 个环境事件音（`tools/audio_gen/gen_amb.sh`）

| key | 时长 | 声道 | 峰值 | 大小 | 内容 |
| --- | --- | --- | --- | --- | --- |
| event/scream_1 | 2.09 s | 1 | -6.0 dB | 24 KB | 620→390Hz 下滑 + 颤音 + 气声，短回声 |
| event/drag_1 | 1.80 s | 1 | -6.0 dB | 20 KB | 3.1Hz 起伏的摩擦噪声 + 刮擦基音 |
| event/thump_1 | 0.95 s | 1 | -4.0 dB | 12 KB | 52Hz 重击 + 短噪声，两次短反射 |
| event/cry_1 | 2.91 s | 1 | -7.7 dB | 32 KB | 430Hz 颤音 + 1.35Hz 抽泣包络 |
| event/phone_1 | 2.34 s | 1 | -9.0 dB | 28 KB | 440+480Hz 双音，0.95s 周期响两次 |

这 5 个键**不放** `amb/`：`audio.gd` 会把 `amb/` 前缀的流自动置
`loop=true`，而它们是一次性事件音。放在 `event/` 后按普通 `play_world()`
播放，循环标记保持 false。

## 合成方法（可复现）

脚本：`tools/audio_gen/gen_all.sh`（Git Bash），一条命令全量重生成 17 个文件：

```bash
bash tools/audio_gen/gen_all.sh
# ffmpeg 路径可用环境变量 FF 覆盖，默认 F:/__AI__/tools/ffmpeg/.../ffmpeg.exe
```

信号全部来自 `aevalsrc` 表达式，经包络、滤波后编码
（`libvorbis`，音效 `-q:a 5`，音乐 `-q:a 4`）。
峰值归一两遍法：先 `volumedetect` 测峰值，再按目标 dBFS 施加 `volume` 增益。

代表性命令（完整版以脚本为准）：

```bash
# 心跳 beat_1：58Hz 主脉冲指数衰减 + 116Hz 泛音，0.35s，归一到 -3 dBFS
ffmpeg -f lavfi -i "aevalsrc='0.9*sin(2*PI*58*t)*exp(-22*t)+0.35*sin(2*PI*116*t)*exp(-35*t)':s=44100:d=0.35" -ac 1 tmp.wav
ffmpeg -i tmp.wav -af "volume=-0.1dB" -c:a libvorbis -q:a 5 beat_1.ogg

# 进气：白噪声上升包络，带通 850Hz
ffmpeg -f lavfi -i "aevalsrc='(random(0)*2-1)*pow(t/1.2,1.4)':s=44100:d=1.2" -af "bandpass=f=850:w=600" -ac 1 tmp.wav

# 实体死亡：90→30Hz 二次扫频下滑 + 噪声尾，低通 900Hz
ffmpeg -f lavfi -i "aevalsrc='sin(2*PI*(90*t-18.75*t*t))*exp(-2.2*t)+0.3*(random(0)*2-1)*exp(-2.8*t)':s=44100:d=1.6" -af "lowpass=f=900" -ac 1 tmp.wav

# ambient_1：左右声道各一条失谐正弦叠加表达式（LFO 相位错开），
# 低通 320Hz + aecho；生成 122s 后 -ss 2 -t 120 裁掉 aecho 启动瞬态
ffmpeg -f lavfi -i "aevalsrc='${M1_L}|${M1_R}':s=44100:d=122" \
  -af "lowpass=f=320,aecho=0.6:0.4:120|200:0.25|0.18" -ss 2 -t 120 tmp.wav
```

### 音乐无缝循环的原理与验证

**原理**：所有载波频率 f 满足 f×120 为整数（如 41.2×120=4944），所有振幅
调制频率取 k/120 Hz，因此 120s 处波形相位严格闭合；aecho 的启动瞬态
（延迟线初始为空）通过「生成 122s、裁掉前 2s」消除，得到的 [2,122) 窗口
完全处于回声稳态。整段首尾相接无电平台阶。

**验证方法**（2026-10-26 实测，三首全部通过）：

1. 解码整首为 PCM，取末尾 0.05s 接到开头 0.05s（即循环回接处实际连续
   播放的音频），测接缝附近的最大样本跳变，与全文件最大样本跳变对比：

   | 曲目 | 接缝跳变 | 全文件最大 | 比值 |
   | --- | --- | --- | --- |
   | ambient_1 | 0.0018 | 0.0025 | 0.72 |
   | ambient_2 | 0.0102 | 0.0082 | 1.23 |
   | ambient_3 | 0.0031 | 0.0035 | 0.90 |

   接缝跳变与正常波形同量级，无咔哒声。

2. 首尾各 2s 的 RMS 电平差：ambient_1 -0.48 dB、ambient_2 +0.63 dB、
   ambient_3 +0.33 dB，均在 ±1 dB 内。

注：直接对比「头 2s vs 尾 2s」的波形相关系数是错的——118s 处与 0s 处
相位本来就不同（41.2Hz 的 118×120/… 非整周期），相关性低属预期，
缝接续性测试才是正确判据。

## 可选音频字幕（Subtitles）

Minecraft 式无障碍选项：默认关闭，开启后屏幕右下角显示「方向 + 极短事件名」，
例如 `◀ 惨叫`、`▶ 拖行声`、`▲ 敲击`。关闭时没有任何字幕文字。

### 设置项

- 位置：设置 → 通用 → **字幕 / Subtitles**（`scripts/ui/settings_ui.gd`）。
- 默认：**关**。持久化到 `user://settings.cfg` 的 `[general] subtitles`
  （`scripts/core/settings.gd` 的 `subtitles` 字段，走现有 `set_val()` / `save_cfg()`）。
- 语言切换只改 `language`，不会动 `subtitles`；切回中文/英文时开关保持原状。

### 机制

- `SubtitleFeed`（autoload，`scripts/core/subtitle_feed.gd`）是唯一入口：
  `SubtitleFeed.say(key: String, world_pos: Vector3)`。
  关闭时第一行就 `return`，不创建 HUD 节点，也没有 `_process`。
- 方向按声源相对玩家朝向算八方位：`▲ ↗ ▶ ↘ ▼ ↙ ◀ ↖`。
  `arrow_for(origin, forward, source)` 是纯函数，探针用固定朝向与坐标验证。
- 渲染在 `scripts/ui/subtitle_hud.gd`，不属于 `hud.gd`：
  右下角、半透明底、每条单行；同一 key 2 秒内重复触发只刷新方向与计时，
  不叠新行；同时最多 3 行，超出的旧行先移除，正常到时的行 3 秒后淡出 0.45 秒。
  HUD 根节点挂在 CanvasLayer 下，没有可继承的 Control 矩形，所以按视口尺寸
  显式撑满，窗口缩放时重算；否则尺寸为 0，字幕会被挤到左上角且文字压成 1px。
- 语言切换时已显示的行会按新语言重画。

### 覆盖的事件

| 类别 | key | 中文 / English | 触发点 |
| --- | --- | --- | --- |
| 环境 | amb_scream | 惨叫 / Scream | 层级环境事件 |
| 环境 | amb_drag | 拖行声 / Dragging | 层级环境事件 |
| 环境 | amb_thump | 敲击 / Thud | 层级环境事件 |
| 环境 | amb_cry | 哭声 / Crying | 层级环境事件 |
| 环境 | amb_phone | 电话铃 / Phone ring | 层级环境事件 |
| 实体 | sub_growl | 嘶吼 / Growl | 实体低吼、派对之主拖拽 |
| 实体 | sub_steps | 脚步 / Steps | 实体脚步（骨盗模仿）、L6 幻觉脚步 |
| 环境 | sub_creak | 吱呀 / Creak | 木地板吱呀、厕所门 |
| 幻觉 | sub_whisper | 耳语 / Whisper | L6 幻觉耳语 |
| 幻觉 | sub_scratch | 抓挠 / Scratch | L6 幻觉抓挠 |
| 幻觉 | sub_scuttle | 爬行 / Scuttle | L6 幻觉爬行 |
| 玩家 | sub_hurt | 受伤 / Hurt | `player.hurt()`，方向指向攻击来源 |
| 玩家 | sub_travel | 切层 / New level | `request_travel()` 切换层级成功 |

L6 的呼吸幻觉**不给**字幕：只是近距离生理声，没有可用的方位信息。
每条中文不超过 4 个汉字，英文同样短；只说事件本身。

### 验收

```bash
godot --headless --path . --script res://tools/probe_subtitles.gd
# checks: 30 / errors: 0 / PROBE OK

godot --headless --path . --script tools/smoke_levels.gd
# errors: 0 / SMOKE OK
```

## 仍然缺的 key

代码里有调用、素材缺失（当前静默跳过）：

- `ui/whisper` — `scripts/world/gen/level_indoor.gd:1441` 调用
  （`play_world("ui/whisper", ...)`），`assets/audio/ui/` 下无此文件。
  后续可用 `tools/audio_gen/` 同款流程合成（白噪声 + 窄带 + 颤音包络）。

其余动态前缀（`door/close_N`、`entity/growl_N`、`glitch/phase_N`、
`world/creak_N` 等）在清单中已有对应编号变体，无缺口。

## 注意事项

- `audio_manifest.gd` 是生成物：改动素材后运行
  `godot --headless --path . --script res://tools/gen_audio_manifest.gd` 重新生成。
- 新 ogg 需要 `godot --headless --path . --import` 生成 `.import` 后
  才能 `load()`。
- `amb/` 前缀的流由 audio.gd 自动置 `loop=true`；`music/` 的流循环与否
  取决于调用方（素材本身已保证无缝）。
- `l6/guide_waves`、`l6/wall_friction` 不入 `amb/` 前缀，循环标记由
  `Audio.get_loop_sample()` 在调用时设置。
- L6 的 5 个素材重生成：`python tools/audio_gen/gen_l6.py`；
  随后按上面的清单生成命令刷新 `audio_manifest.gd`。
