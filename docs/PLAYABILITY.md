# 可玩性改动说明（2026-10-26 本轮）

主题：让游戏从"能走能看"变成"知道该干什么、死了有代价、有声音回应"。

## 引导
- HUD 左上角常驻目标行：每层一句话（L.t 中英双语），覆盖 L0/L1/L2/L3/L5/
  L6/L9/L10/L11/L26/HUB，其余层回落通用文案。靠近切出点 8 米内换成
  "切出点就在附近"，8/9.5 米双阈值迟滞防文案抖动。
- 切出点可感知性：极弱自发光脉动（亮度随观察者朝向与移速变化，与
  z-fighting 闪烁同源），15 米内 3D 定位音、越近间隔越短；素材缺失静默。
- travel_hint 在切层时清空（show_level_title 调 clear_travel_hint），
  不再残留旧层百分比。
- 首次进游戏三行新手提示（冲刺/背包/切出点长相），user://tutorial_seen.flag
  只出现一次。

## 死亡与资源
- respawn 不再重新生成整层：有床原地复活，没床回本层入口，已探索状态
  与已撒物资保留。代价：理智 -25，背包随机整槽掉落在死亡地点
  （main.gd respawn_drop_item 开关，默认开，Creative/Spectator 豁免）。
- 死亡画面加统计：本次存活时长、到过的层数与层名、收集物品数、
  累计死亡次数（user://run_stats.cfg 跨会话累计）。
- 饥饿 -0.22/s → -0.12/s（约 7.5 分钟见底 → 约 14 分钟）。
- L0 的 initial_loot 已含杏仁水 ×8（前一轮已入库，本轮核对仍在）。
- 被动回血：饥饿>60 且理智>40 时每秒回 0.4，上限 100。
  这是可玩性取舍，非 Wiki 设定，代码注释已注明。

## 节奏
- L0 停电：首次推迟到进层 90 秒后；玩家距出生点 60 米内挂起倒计时；
  每次停电最多 1 只笑魇（原 2 只且绕过 7 只上限）。
- 事件预算：事件型实体（停电笑魇、Level ! 潮怪）全层同时活跃 ≤2
  （EVENT_BUDGET，level_runtime.gd）。
- 实体回收距离 90 米 → 60 米。

## 暂停
- get_tree().paused 真暂停：暂停菜单/背包/电脑/交易/书写界面打开时
  世界整树停住，玩家不会再死在菜单里。
- UI 层与 main 设 PROCESS_MODE_ALWAYS；玩家/层级/实体默认 INHERIT 跟停；
  Audio 保持 ALWAYS。聊天打开不暂停（联机惯例）；联机时不暂停防漂移。

## 声音与反馈
- 新增 heartbeat()/breath()：hp<35 心跳（血越少越密越沉）、stamina<15
  喘息。素材按 heart/beat_1..2、breath/in_1、breath/out_1 清单等另一个
  agent 补齐，缺失时静默。
- 拾取 toast：屏幕下方"拾取 杏仁水 ×1"，可叠 4 行，2 秒淡出。
- noclip 切出：glitch 音效 + 0.08 秒白闪，跟黑屏衔接。
- 低理智后处理 scripts/ui/sanity_fx.gd + .gdshader：UV 波动 + 色差 +
  暗角脉动，理智<40 起效、线性升到上限 0.55（刻意压低不恶心），
  独立 CanvasLayer(1)：3D < post_fx(0) < 本层(1) < HUD(10) < 菜单(100)。
  开关有两处入口，读写同一份 user://fx.cfg：设置页（"低理智屏幕特效"）
  和暂停菜单底部。不放 settings.cfg 是因为 settings.gd 的保存是整文件重写。
- 修复：Audio.play_sfx 现已存在（level_indoor 绊线提示音从静默变有声）；
  受击闪红与切层白闪拆成两个节点；按钮 hook 增连 focus_entered，
  键盘导航不再静音；喝水/进食/挥拳/投掷各有音效。
- BGM：素材 music/ambient_1..3 三条循环垫乐（清单已登记）。audio.gd
  新增 play_music()：读层时随 ambience() 换曲，按层 id hash 稳定挑一条
  （同一层每次同一首），3 秒交叉淡化，音量压在 -14dB 衬在环境底噪底下。
  走 Music 总线，settings 里的音乐滑块从此接到真声源。素材缺失时静默
  跳过。探针 tools/accept_bgm_probe.gd 八项检查全过。
