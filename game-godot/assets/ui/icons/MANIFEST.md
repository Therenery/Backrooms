# UI 图标清单与署名

本目录三组图标来源不同，许可也不同。**game_icons/ 是 CC BY 3.0，必须署名**；
ui/ 是 Kenney 的 CC0，不强制署名；realistic/ 是本项目自己渲染的，无第三方授权要求。

## realistic/ —— 本项目渲染的写实物品图标

- 来源：`tools/render_item_icons.gd` 用 Godot 4.7 离线渲染的程序化 3D 模型
- 许可：随本项目管理，无第三方素材
- 规格：512×512 渲染、MSAA 4x，降采样到 256×256，透明底
- 用途：物品栏、快捷栏、拖放预览；全彩，不再按物品色 modulate
- 重新生成（Windows 侧 Godot，不能用 headless）：
  `Godot_v4.7.2-stable_mono_win64_console.exe --path <项目> --script res://tools/render_item_icons.gd`

## game_icons/ —— game-icons.net

- 来源：https://game-icons.net
- 许可：CC BY 3.0（https://creativecommons.org/licenses/by/3.0/）
- 本包涉及的作者：**Lorc、Delapouite、Skoll、Sbed、Zeromancer**
- 标准署名文字：

  > Icons by game-icons.net (Lorc, Delapouite, Skoll, Sbed, Zeromancer) — CC BY 3.0

- 说明：原始下载包没有附带逐文件的作者元数据，因此这里无法把每个文件
  对应到具体作者，按上述集体署名处理（已覆盖全部作者）。
- 修改情况：未改动图形本身；运行时按物品色 modulate 染色。

| 文件 | 用途 |
| --- | --- |
| status_life.png | 生命状态图标 |
| status_hunger.png | 饥饿状态图标（也用作食物类物品图标） |
| status_sanity.png | 理智状态图标 |
| status_stamina.png | 体力状态图标 |
| item_flashlight.png | 手电 / 照明类 |
| item_battery.png | 电池 |
| item_key.png | 钥匙 / 层级钥匙 |
| item_bandage.png | 绷带 / 医疗 |
| item_water.png | 饮品 / 水 |
| item_walkie_talkie.png | 收音机 / 对讲 |
| item_gas_mask.png | 面具 |
| item_skull.png | 头骨 / 危险标记 |
| item_crowbar.png | 撬棍 / 近战武器 |
| item_rope.png | 绳索 |
| item_extinguisher.png | 灭火器 / 喷雾器 |
| item_paper.png | 纸笔 / 便签 / 笔记 |
| item_camera.png | 电子设备 |
| item_toxic_gas.png | 危险品 / 爆炸物 |
| item_steel_door.png | 钢门（交互提示备用） |
| item_pills.png | 药品 |

## ui/ —— Kenney

- 来源：https://kenney.nl/assets
- 包：UI Pack 2.0、Game Icons、UI Pack RPG Expansion
- 许可：CC0 1.0（https://creativecommons.org/publicdomain/zero/1.0/）
- 作者：Kenney Vleugels
- 用途：HUD/菜单按钮图标（24 个）、血条九宫格切片（4 个）
- 许可原文：同目录 LICENSE_kenney_*.txt

CC0 不要求署名，游戏内鸣谢页仍保留一句致谢。
