# 音频索引与素材（AUDIO）

本文档对应 `scripts/core/audio_manifest.gd`（由 `tools/gen_audio_manifest.gd` 扫描
`assets/audio/` 自动生成）、`scripts/core/audio.gd` 的加载与空间声学逻辑，
以及 `scripts/world/l6_audio.gd` 的听觉导航。

## 总览

- 索引键总数：**146**（`audio_manifest.gd` 的 `FILES`；每键在运行时注册为 3 种形式：
  相对名 / 文件名 / `res://` 路径）。
- 素材目录：`assets/audio/`，全 Ogg Vorbis、44.1 kHz。
  `amb/`、`music/`、`body/tinnitus_1` 为立体声，其余为单声道（3D 定位用）。
- 清单与文件差集：**空**（146 键对 146 个 ogg，双向无缺口）。
- **本工程的音频没有一条来自第三方采样库。** 全部由 `tools/audio_gen/gen_realistic.py`
  在本地离线合成，配方随仓库提交，可随时全量重生成（见 CREDITS.md）。

| 前缀 | 键数 | 内容 |
| --- | --- | --- |
| amb/ | 13 | 环境底噪：l0_hum、hum_0..3、drone_0..4、low_1..3（loop） |
| body/ | 1 | 耳鸣（loop） |
| breath/ | 6 | 进气 / 出气各 3 级 |
| door/ | 8 | 开门 4 条、关门 4 条 |
| entity/ | 23 | 猎犬 4、窃皮者 3、笑魇 3、派对客 3、通用低吼 5、脚步 3、死亡 2 |
| event/ | 8 | 电弧 3、惨叫、拖行、敲击、哭声、电话铃 |
| footstep/ | 42 | 7 种地表 × 6 条变体 |
| glitch/ | 9 | 现实撕裂：glitch_1..4、phase_1..5 |
| heart/ | 3 | 心跳 3 级 |
| impact/ | 3 | 玻璃、金属、软物 |
| l6/ | 5 | 海浪导路、贴墙摩擦、低语、爬行、抓挠 |
| music/ | 3 | 按层垫乐，120s 无缝循环 |
| player/ | 5 | 饮水、进食、挥拳 2 条、投掷 |
| ui/ | 8 | hover、click、back、close、open、confirm、switch、error |
| world/ | 9 | 拾取 2、掉落、合成、翻页、吱呀 3、低语 |

## 合成方法（可复现）

主生成器：`tools/audio_gen/gen_realistic.py`（numpy + scipy + ffmpeg）。

```bash
python3 tools/audio_gen/gen_realistic.py              # 全量 146 键
python3 tools/audio_gen/gen_realistic.py --only footstep/   # 只做某前缀
python3 tools/audio_gen/gen_realistic.py --list       # 列出键
```

依赖：numpy、scipy；ffmpeg 路径可用环境变量 `FF` 覆盖，默认
`/mnt/f/__AI__/tools/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe`。

每条声音至少三层叠加：

1. **接触瞬态**：滤波噪声 + 指数包络，负责“碰上了”的那一下。
2. **结构模态**：一组阻尼正弦，频率与衰减按材质给，负责“是什么东西在响”。
3. **空间**：合成脉冲响应（直达 + 早期反射 + 指数衰减尾）做 `fftconvolve`，
   湿声比例按素材类别给，脚步与门都带房间尾巴。

循环素材（`amb/`、`music/`、`l6/guide_waves`、`l6/wall_friction`、`body/tinnitus_1`）
的调制频率取循环长度的整数倍，末尾用等功率交叉淡化接回开头。

### 响度统一

`save()` 先写 16 bit PCM（TPDF 抖动），再用 ffmpeg 测量并按类别施加增益：

| 类别 | 目标 | 基准 |
| --- | --- | --- |
| footstep / ui / impact | 真峰值 -3 ~ -4 dBTP | PEAK |
| amb | RMS ≈ -18.5 dB | RMS（K 加权测不出次声） |
| music | 积分 -22 LUFS，真峰值 -3 dBTP | LUFS |
| body / entity / door / world / player | 积分 -18 ~ -20 LUFS | LUFS |
| event / l6 | 积分 -24 LUFS | LUFS |

长素材走 `ebur128` 积分响度；短于 0.8 秒的瞬态积分响度会被门限吃掉，改用
`astats` 的 RMS 与软限幅。编码后复测并打印实际 LUFS / dBTP / RMS，
生成结束的表格就是验收记录。当前实测：event/ 8 条全部落在 -24.3 ~ -23.9 LUFS，
music/ 3 条全部 -22.0 LUFS，无削波（峰值 ≤ -3 dBTP）。

## 关键素材

### Level 0 招牌日光灯（`amb/l0_hum`）

Wiki 对 Level 0 的听觉描写是荧光灯的嗡鸣。这条 28.5s 循环由以下层叠加：

- **磁致伸缩**：120Hz 基频 + 2/3/4/5/6/7/9/11 次谐波，软削波做出镇流器的粗糙感；
- **楼体负载**：60Hz 与 180Hz 成分，慢拍频；
- **铁芯磁噪**：180~1600Hz 粉噪，被 120Hz 调制；
- **灯管嘶声**：2.6~9kHz 粉噪，11 个周期 / 30s 的慢起伏；
- **偶发电流滋啦**：每轮 3~5 簇，每簇是击穿脉冲 + 不规则放电 + 高频嘶尾，
  时间限制在交叉淡化窗之外。

`Audio._pick_amb_stream("hum", "L0")` 固定返回这一条，不会混进通用电器嗡鸣。

### 分材质脚步（`footstep/`）

7 种地表 × 6 条变体，每条由接触瞬态、结构模态、材质碎屑层组成：

| 地表 | 配方要点 |
| --- | --- |
| carpet | 220Hz 以下闷响 + 72/118/186Hz 模态 + 纤维挤压 + 一点水汽（潮湿地毯） |
| concrete | 1.4kHz 以上硬接触 + 900Hz 体腔 + 132/238/412Hz 模态 + 砂粒 |
| metal | 1.8~9kHz 哐当 + 318~2740Hz 六阶模态 + 格栅颤动 + 低频框体 |
| water | 900~7kHz 水花 + 4~8 个随机气泡 + 300Hz 拍水 |
| wood | 1.2kHz 接触 + 146/264/438/720Hz 木结构模态 + 表面碎屑 |
| grass | 180Hz 闷响 + 900~6kHz 草叶摩擦，40~90Hz 颤动 |
| snow | 240Hz 闷响 + 14~26 粒 1.5~7kHz 雪粒脆响 + 高频粉雪 |

运行时 `Audio.footstep(surface, speed)` 按地表给基础音量，跑动时更重、音调略低；
`player.gd` 从脚下射线命中面的名字判定材质，取不到时按层级 / builder 给默认值。

### 身体声（`breath/`、`heart/`、`body/tinnitus_1`）

- 呼吸 3 级：1 平缓、2 用力、3 喘息；气流噪声 + 声道共振峰，等级越高越粗越慢。
  `player.gd` 在体力低于 15 时按体力值决定间隔（力竭 1.0s 一口，刚掉线 1.5s 一口）。
- 心跳 3 级：S1/S2 双脉冲 + 胸腔低通；血量越低越沉、越慢、音量越大。
- 耳鸣：4.1k/6.3k 双音拍频 + 极轻气流，12s 循环。理智低于 55 起出现，
  越低越明显，回到 55 以上平滑退掉；音量在 `Audio._process` 里插值，不硬切。

### 实体发声（`entity/`）

按 Wikidot 条目分种类，`entity.gd` 的 `VOICE_SETS` 决定用哪一组：

| 种类 | 素材 | 依据 |
| --- | --- | --- |
| 猎犬（Entity 8） | `hound_1..4` | 低沉喉音，基频 58~88Hz，尾部升调咧嘴 |
| 窃皮者（Entity 10） | `stealer_1..3` | 学人说话的气声低语，150~174Hz 声门 + 72% 气声 |
| 笑魇（Entity 3） | `smiler_1..3` | 一串压抑的笑，210Hz 声门 + 四段门控 + 48Hz 压迫 |
| 派对客（Entity 67） | `party_1..3` | 走调派对喇叭 + 120 BPM 隔墙鼓点 + 笑 |
| 其余敌对实体 | `growl_1..5` | 通用低吼，按种类变调 |
| 倒地 | `death_1..2` | 下滑声门 + 倒地闷响，按种类变调 |

人类、杰瑞、光导、幸运纸鹤、木偶这类不该有兽吼的种类在 `VOICE_SILENT` 里，
`has_voice()` 返回 false，完全不发声。敌对实体 4~9s 叫一次，非敌对 10~22s；
离玩家 40m 以外不发声，省下 3D 播放器给近处事件。扑咬命中时额外补一声。

### 门、拾取与 UI

- 门：合页粘滑吱呀（开 700→1600Hz，关 1500→900Hz）+ 门板模态 + 锁舌 / 闭门器撞击。
  开门 4 条、关门 4 条，播放时再随机 ±6% 音高。
- 拾取：布料 / 塑料摩擦 + 物件磕碰 + 低频落手。
- UI：触点在 2~4ms 内闭合 + 1.4k/2.7k/4.4k 塑料壳体模态 + 释放回弹；
  `error` 用两下 122Hz 继电器蜂鸣，`confirm` 带锁定感低音。

### 环境事件与 L6 听觉导航

- `event/scream_1`、`drag_1`、`thump_1`、`cry_1`、`phone_1` 供层级环境事件与字幕使用；
  `event/arc_1..3` 是镇流器打火的独立事件音。
- `l6/guide_waves`：24s 循环，8s 一个涌，固定在 +X 方向 34m，越接近出口越清楚。
- `l6/wall_friction`：3s 循环，贴墙时按最近墙面 3D 定位，站着只留布料轻响。
- `l6/scuttle_1`、`l6/whisper_1`、`l6/scratch_1`：不定期的听觉幻觉。
- L6 的混响走 `Audio.set_l6_room(true)` 切到 `dead` 档位（Wiki：soundproof room）。

## 总线与空间声学

`default_bus_layout.tres` 由 `tools/gen_bus_layout.gd` 生成：

```
Master
├── Music
├── SFX ── SFX_Muffled（720Hz 低通，给被墙挡住的声源）
├── Ambience
└── UI
```

- **总线混响**：SFX 与 Ambience 各挂一条常驻 `AudioEffectReverb`。
  `audio.gd` 按层级档位改 `room_size / damping / wet / predelay`：
  露天 0.03、房间 0.10、大厅 0.19、窄走廊 0.15、死寂 0.07、洞穴 0.34（湿声比例）。
  L6 走死寂，L8 走洞穴，户外 builder 走露天。
- **距离衰减**：3D 播放器 `unit_size=8`、`max_distance=60`，
  启用 `attenuation_filter`，60m 处低通到 4.2kHz、压 -18dB，远处的高频先被空气吃掉。
- **遮挡低通**：`play_world()` 从听者（相机）到声源打一条射线，命中世界碰撞层就
  改走 `SFX_Muffled` 并再压 4dB。隔墙的声音闷而近，方向仍可辨。
- **水下**：`set_underwater(true)` 给 SFX / Ambience 各挂一条 560Hz 低通，出水时移除。
- **音量滑块**：`settings.gd` 的 Master / Music / SFX / Ambience / UI 五个滑块
  分别落在五条总线上；`SFX_Muffled` 是 SFX 的子总线，自动跟随 SFX 滑块。

## 音频字幕（Subtitles）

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
- 语言切换时已显示的行会按新语言重画。

### 覆盖的事件

| 类别 | key | 中文 / English | 触发点 |
| --- | --- | --- | --- |
| 环境 | amb_scream | 惨叫 / Scream | 层级环境事件 |
| 环境 | amb_drag | 拖行声 / Dragging | 层级环境事件 |
| 环境 | amb_thump | 敲击 / Thud | 层级环境事件 |
| 环境 | amb_cry | 哭声 / Crying | 层级环境事件 |
| 环境 | amb_phone | 电话铃 / Phone ring | 层级环境事件 |
| 实体 | sub_growl | 嘶吼 / Growl | 实体低吼、倒地、派对之主拖拽 |
| 实体 | sub_steps | 脚步 / Steps | 实体脚步（骨盗模仿）、L6 幻觉脚步 |
| 环境 | sub_creak | 吱呀 / Creak | 木地板吱呀、厕所门 |
| 幻觉 | sub_whisper | 耳语 / Whisper | L6 幻觉耳语 |
| 幻觉 | sub_scratch | 抓挠 / Scratch | L6 幻觉抓挠 |
| 幻觉 | sub_scuttle | 爬行 / Scuttle | L6 幻觉爬行 |
| 玩家 | sub_hurt | 受伤 / Hurt | `player.hurt()`，方向指向攻击来源 |
| 玩家 | sub_travel | 切层 / New level | `request_travel()` 切换层级成功 |

L6 的呼吸幻觉**不给**字幕：只是近距离生理声，没有可用的方位信息。
每条中文不超过 4 个汉字，英文同样短；只说事件本身。

## 验收

```bash
# 语法自检
godot --headless --path . --script res://tools/check_scripts.gd
# total: 97  failed: 0 / NO SYNTAX ERROR

# 运行期冒烟：建世界、生成玩家、用一遍物品、跑 751 帧
godot --headless --path . --script res://tools/smoke_play.gd
# PLAY SMOKE OK

# 音频系统探针：总线、混响档位、遮挡低通、实体发声、脚步地表
godot --headless --path . --script res://tools/probe_audio.gd
# checks: 37 / errors: 0 / PROBE OK
```

## 注意事项

- `audio_manifest.gd` 是生成物：改动素材后运行
  `godot --headless --path . --script res://tools/gen_audio_manifest.gd` 重新生成。
- 新 ogg 需要 `godot --headless --path . --import` 生成 `.import` 后才能 `load()`。
- `amb/` 前缀的流由 audio.gd 自动置 `loop=true`；`music/` 的循环由 `play_music()` 设置。
- `l6/guide_waves`、`l6/wall_friction` 不入 `amb/` 前缀，循环标记由
  `Audio.get_loop_sample()` 在调用时设置。
- 全量重生成：`python3 tools/audio_gen/gen_realistic.py`；只重做某一类：
  `--only music/`、`--only event/`、`--only footstep/`。
- 旧的 `gen_all.sh`、`gen_l6.py`、`gen_amb.sh` 保留作对照，产出的键已被
  `gen_realistic.py` 全量替换。
