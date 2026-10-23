# 代码结构：关卡系统

关卡生成原本集中在单个 `scripts/world/level.gd`（9827 行、190 个函数），
编辑器里定位困难。现已按职责拆成 1 个状态宿主 + 5 个无状态模块。

## 分层

| 文件 | 行数 | 职责 |
|---|---|---|
| `scripts/world/level.gd` | ~1780 | **唯一持有状态的地方**。全部成员变量、`setup()` 与生成器调度、通用几何/材质/墙体/灯光/环境、无限拼贴，以及各模块的转发入口 |
| `scripts/world/gen/level_place.gd` | ~845 | 放置层：出口、基地、道具、家具、战利品、实体、切出点、下水道、互动、联机同步 |
| `scripts/world/gen/level_indoor.gd` | ~3640 | 室内层级：迷宫/办公/酒店/浴室/管道/图书馆/车站/商场/仓库/机库/走廊/枢纽/住宅 |
| `scripts/world/gen/level_outdoor.gd` | ~2630 | 室外层级：海洋/洞穴/山/城市/郊区/田野 |
| `scripts/world/gen/level_weird.gd` | ~1050 | 异常层级：抽象/四门/熄灯/天顶/零食/球池 |
| `scripts/world/gen/level_runtime.gd` | ~540 | 每帧逻辑：`_process` 与全部 `_tick_*` 状态机 |

## 约定

- 模块脚本 `extends RefCounted`，**不持有任何状态**。
- 每个模块函数都是 `static`，第一个参数固定为 `lv`（Level 节点实例）：
  ```gdscript
  static func _gen_hotel(lv) -> void:
      for i in range(lv.W): ...
  ```
  访问关卡状态一律走 `lv.成员名`；调用其他模块的函数也走 `lv.函数名(...)`，
  经 `level.gd` 里的同名转发函数回到对应模块。
- `level.gd` 底部集中列出所有转发入口（`func _gen_hotel() -> void: Mod_indoor._gen_hotel(self)`），
  签名与原函数完全一致，所以调用方无需任何改动。
- 由于 `lv` 是无类型参数，模块内**不要**写 `var x := lv.xxx`（Variant 无法推断类型），
  统一用 `var x = lv.xxx`。

## 加一个新层级

1. 在 `levels_db.gd` 加定义（Wiki 有页面才加）。
2. 在对应模块里写 `static func _gen_xxx(lv) -> void:`。
3. 在 `level.gd` 底部加一行转发：
   ```gdscript
   func _gen_xxx() -> void:
       Mod_indoor._gen_xxx(self)
   ```
4. 在 `level.gd` 的 `setup()` 调度表里加 `"xxx": _gen_xxx()`。

## 验证

拆分后已跑通：
- 整项目 `--headless` 启动无解析/编译错误；
- 36 层逐层生成冒烟 `bad=0`（`tools/level_smoke.gd`），
  各层节点数与拆分前一致（L8 因焦油坑按计时器生成，数量本身有抖动）。
