# 交互失灵修复记录（P0-1 ~ P0-4 / P1-8）

本轮只修 bug，未新增玩法或改动 Wikidot 设定。以下根因均来自代码审查，修复后全部用探针实测。

## P0-1 道具碰撞体为空

### 根因

1. `scripts/world/props.gd` 里存在 15 处 `BoxShape3D.new()`，其中 10 处只创建了 shape、设置 size/position，却从未执行 `cs.shape = b`，`CollisionShape3D` 以空 shape 入树。涉及 Vending、Shelf、Computer、Bed、WindowEntity、ContainerProp._add_body、Sign、ExtMount、SewerGrate、SewerLadder。
2. `scenes/props/{bed,computer,vending,shelf,ext_mount,sewer_grate,sewer_ladder,sign}.tscn` 由 scene_baker 烘焙时保留了空的 `CollisionShape3D`。这些场景道具实例化后没有脚本补 shape。
3. `scripts/props/sign.gd` 的 `apply_size()` 直接改 `(cs.shape as BoxShape3D).size`。场景 SubResource 在同一场景的多个实例间共享，改一个路牌会连带改掉所有路牌。

### 修复

- `props.gd` 的 10 处补上 `cs.shape = b`；现在 `BoxShape3D.new()` 与 `cs.shape` 都是 15 处，数量一致。
- 8 个场景各补一个 `BoxShape3D` SubResource，并挂到对应的 `CollisionShape3D`。场景版与代码回退版都有有效碰撞体。
- `sign.gd` 在改尺寸前 `duplicate()` shape，再赋回节点。

### 验收盲区

`tools/probe_interact_count.gd` 只统计节点是否实现 `ilabel()/interact()`，空 shape 的道具仍然计数成功，整批碰撞体缺失可以报 PASS。新增 `tools/probe_interact_ray.gd`：逐个生成道具实例，按碰撞盒中心对齐玩家眼高，沿 -Z 发物理射线（mask 与 `player.interact_target()` 一致，`collide_with_areas = true`），校验命中节点属于本道具、类型为 Area3D/StaticBody3D、且向上 4 层内能找到交互方法。

探针带一组自检对照：同一次运行里放一个空 shape 的 Area3D 和一个有 BoxShape3D 的 Area3D，要求前者打不中、后者命中。没有这组对照，射线逻辑一旦退化，15 个道具仍可能全部误报 PASS。

覆盖 15 种：bed、computer、vending、shelf、crafting_table、sign、ext_mount、sewer_grate、sewer_ladder、window_entity、fridge、fountain、car、exit_door、passage。

## P0-2 床位重生点不记层级

### 根因

`Game.spawn_point` 只保存世界坐标；`save_game.gd` 也只存三个 float。在任意层睡过床后切层，`level.get_spawn()` 仍返回旧层坐标，玩家被放进墙里或半空；死亡重生同样不校验层级。

### 修复

- 新增 `Game.spawn_level`，`new_world()` 重置为空。
- `bed.gd` 与 `props.gd` 内部 Bed 交互时写入 `spawn_level = Game.level_id`。
- 存档写入 `spawn_level`；读档恢复。旧存档缺少该字段时按存档所在层补齐，跨层仍会被判为不匹配。
- `level.get_spawn()` 与 `ensure_spawn_clear()` 仅在 `spawn_level` 等于本层 id 时采用床位坐标。
- `main.respawn()` 仅在床位层级等于当前层时回床位，否则走本层入口。
- 死亡面板只在床位与当前层一致时显示“回到重生点”。跨层后旧坐标会被 respawn 忽略，保留该按钮等于承诺一个不存在的去向。

## P0-3 合成产物按钮失灵 / 配方子集吞材料

### 根因

1. 场景版 `ResultBtn` 是普通 Button，`pressed` 从未连接；只有代码生成的按钮通过 `gui_input` 走 `_craft_click`。
2. `match_recipe()` 只校验每种材料数量下限。cloth+cloth+alcohol 会被 molotov（alcohol+cloth）先匹配，UI 再统一扣掉每个非空格 1 个，多出的 cloth 被吞。
3. `p.give()` 返回未放入数量，两处合成调用都忽略了返回值，背包满时产物消失。

### 修复

- 场景与代码两条路径汇合后统一连接 `ResultBtn.pressed -> _craft_click`，并移除 `_on_slot_click` 里重复的 result 分支，避免动态版一次点击触发两次合成。
- `match_recipe()` 增加“非空格总数 == 配方输入总数”校验。总数相等时逐项数量下限已能保证材料多重集完全一致。
- `_craft_click()` 与 `_craft_from_book()` 处理 `give()` 的返回值：放不下的产物通过 `spawn_pickup` 落在玩家脚下并提示 `inv_full`。

## P0-4 书写界面按钮失灵

### 根因

`ok_btn.pressed.connect` / `cancel.pressed.connect` 写在 `_build()` 的动态创建分支里。场景已有 OkBtn/CancelBtn 时走 `_bind_scene()`，两个按钮都没有连接。

### 修复

- `_ready()` 在 `_bind_scene()` / `_build()` 之后统一调用 `_wire_buttons()`，两条路径都连接，并用 `is_connected` 防重复。
- 笔记本路径改为 `user://notebook_<world_name>.txt`，按存档隔离，旧全局文件不再被覆盖。

## P1-8 HUD 准星不居中

### 根因

`hud.tscn` 的 Cross/Travel/MsgBox/Title/Sub 坐标按 1280x720 烘死；`_bind_scene()` 只对 Hotbar 调用了 `_place_center()`。画布尺寸变化后这些控件留在烘焙位置。

### 修复

`_bind_scene()` 对 Cross、Travel、MsgBox、Title、Sub 复用 `_build()` 的同一组偏移调用 `_place_center()`。holder 为全屏 Control，`resized` 时会重新计算位置。

## 实测结果

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 层级冒烟 | `godot --headless --path . --script res://tools/smoke_levels.gd` | `errors: 0` / `SMOKE OK` |
| 射线探针 | `godot --headless --path . --script res://tools/probe_interact_ray.gd` | 自检 `empty-shape miss` / `shaped hit`；`hit 15/15`；`PROBE interact ray PASS` |
| 交互密度 | `godot --headless --path . --script res://tools/probe_interact_count.gd --level L0` | `total=104 avg_per_chunk=4.16` / `PROBE interact PASS` |
| 玩法冒烟 | `godot --headless --path . --script res://tools/smoke_play.gd` | `PLAY SMOKE OK` |

另外用一次性脚本做过针对性验证，共 33 项全部通过：

- 配方精确匹配 4 例：`cloth+cloth+alcohol -> bandage×4`、`alcohol+cloth -> molotov`、`cloth+cloth -> bandage×2`、三材料混搭不再被子集配方截胡。
- 界面信号 7 项：场景版与生成版的 ResultBtn/OkBtn/CancelBtn 均已连接；笔记本路径随 `Game.world_name` 变化。
- HUD 12 项：1280x720 与 1600x900 下 Cross、Travel、MsgBox、Title、Sub 的中心都落在预期坐标，holder 尺寸跟随画布。
- 床位与存档 5 项：床交互写入 `spawn_level`；存档往返保留 `spawn_level`；读档恢复层级；旧存档缺字段时归到存档层。
- 射线对照 2 项：空 shape 打不中，有 shape 命中。
- 合成端到端 2 项：UI 从三材料格匹配 `bandage×4`；背包满时剩余产物通过 `spawn_pickup` 落到玩家脚下。

## 复现提示

首次在新 worktree 运行探针前需要执行一次 `godot --headless --path . --import`，否则 `.godot` 缓存缺失会让脚本里的全局类名解析失败。
