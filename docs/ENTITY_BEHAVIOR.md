# 实体行为与 Wikidot 原文对照（Entity 7 / Entity 3）

本轮把游戏内 Wiki 文本已经改正的两个实体的行为对齐到原文。依据：
[entity-7](https://backrooms-wiki.wikidot.com/entity-7)、
[entity-3](https://backrooms-wiki.wikidot.com/entity-3)、
[object-3](https://backrooms-wiki.wikidot.com/object-3)（wiki_db.gd 内已收录原文摘录）。

## Entity 7 杰瑞（scripts/entities/entity.gd）

| 原文 | 实现 |
| --- | --- |
| 蓝色金刚鹦鹉外形（紫蓝金刚鹦鹉体型） | `_build_bird()`，蓝羽 + 喙 |
| 会说人话、能理性交流、传闻互相矛盾 | 摸它触发 4 选 1 传教台词（`jerry_talk_1..4`，中英双语），第 4 句自指矛盾 |
| 接触者可能被神经重编程成「杰瑞的信徒」 | 摸它 → 90 秒「信徒」状态；期间再摸重置计时 |
| 栖息 Level 274 | 本工程没做 274 层，改为 L1 / L3 生成表低概率出现（各 0.02，levels_db.gd） |

信徒状态效果（`_tick_believer`）：
- 理智不再自然流失：每帧补回单帧 < 2 点的理智下跌（一次性大额变动，如喝液态痛苦，不补）
- 移动速度 -10%：水平速度夹到走/跑/蹲档速的九成（档速常量经 `get_script_constant_map()` 从 player.gd 读取）
- 屏幕四边淡蓝描边：运行时往 HUD 挂四条 ColorRect，透明度 0.12（不改 hud.gd）
- 状态结束：理智一次性 -15，提示「你回过神来」（`jerry_come_to`）

旧版「摸一下 +90 理智」已删，无原文依据。

## Entity 3 笑魇（scripts/entities/entity.gd）

| 原文 | 实现 |
| --- | --- |
| 保持对视是逃生法 | 玩家视线正对它（夹角 25° 内、12 米内）→ 它速度降到 30%，逐渐后退 |
| 只在玩家逃跑或弄出巨响时才攻击 | 背对它 / 跑动（speed2d > 4）/ loud 标记 → 1.6 倍速扑击 |
| 怕光 / 被光吸引 | 保留光源吸引（丢出去的灯优先）；手电直照脸累计 3 秒 → 退开 5 米 |
| 驱笑剂（Object 3）能让它退开或长时间失去感知 | `_repel(10.0)`（smiler_spray 专有）→ 消失 60 秒后现身 |

- loud 标记：`hurt()`（近战命中）与 `splash_almond()`（爆炸迸溅）给 20 米内/攻击者玩家打 `loud_until` meta，4 秒窗口。本工程没有枪械，用这两个动作近似「开枪、砸东西」。
- 杏仁水炸弹对它无效：`splash_almond()` 对笑魇直接返回（原文对症药是 Object 3）。
- 旧版「直视侵蚀理智」（sanity_aura / sanity_dps）已删，无原文依据。

## 探针验证（tools/probe_entity37.gd，跑完已删）

假玩家 + 空旷地板，headless 驱动两实体逐条打印，11 项全部符合预期，无脚本错误：

```
=== Entity 3 笑魇 ===
1) 正对 stare: 速度倍率=0.30（期望 0.30）绝对速度=0.72 远离玩家 dot=1.00
2) 背对+跑动: 速度倍率=1.60（期望 1.60）朝向玩家 dot=1.00
3) loud 标记: 速度倍率=1.60（期望 1.60）
4) 强光触发: 用时≈3.02 秒（期望≈3.0）
   强光后退: 触发后累计位移≈7.59 米（其中强光贡献 5.0）剩余 retreat=-0.00
5) 杏仁水炸弹: 还活着=true vanish=0.0（期望 true / 0.0，即无效）
6) 驱笑剂: vanish=60.0（期望 60.0） visible=false（期望 false）
   60 秒后: visible=true（期望 true）
=== Entity 7 杰瑞 ===
7) 摸杰瑞: 传教台词弹出；信徒激活=true 剩余=90.0 秒；HUD 描边已挂=true
8) 理智抵消: 50.0 → 49.2 补回后=50.00（期望 50.00）
9) 跑速夹取: 5.04（期望≈5.04=5.6*0.9）
10) 再摸延长: 剩余=90.0 秒（期望 90）
11) 状态结束: sanity=40.0 → 25.0（期望 25.0） 信徒解除=true 描边已摘=true
```
