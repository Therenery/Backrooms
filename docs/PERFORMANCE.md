# 性能实测报告

> 数据来源：游戏内探针（autoload）自动开局 `start_singleplayer("normal", "survival", 12345, "")`，每 5 秒采样一次，连续 620 秒。原始数据 `perf.csv`（124 个有效样本）。

## 测试环境

| 项 | 值 |
|---|---|
| 引擎 | Godot 4.7.2-stable mono |
| CPU | Intel Core Ultra 9 285H（16 核 16 线程） |
| GPU | Intel Arc 集显（经 GameViewer 虚拟显示器输出） |
| 渲染器 | Forward+ |
| 场景 | 单机 / 难度 normal / 模式 survival / 固定种子 12345 |
| 时长 | 620 秒连续运行 |

## 结果

| 指标 | 均值 | 峰值 / 最低 |
|---|---|---|
| FPS | 60.0 | 最低 59 |
| 内存 | 228.9 MB | 峰值 234.1 MB |
| 节点数 | 1446 | 峰值 1522 |
| Draw Calls | 122.1 | 峰值 124 |
| 三角面 | 366,469 | 峰值 366,710 |

## 结论

**1. 帧率全程锁在垂直同步上限，无掉帧。**
620 秒内最低 59 FPS，没有出现任何一次明显卡顿或帧时间抖动。这是在集显 + 远程虚拟显示器上跑出来的，独立显卡只会更好。

**2. 内存平稳，无泄漏。**
开局 212.1 MB → 结束时 234.1 MB，10 分钟只增长 22 MB，且曲线在 300 秒后基本走平（后 5 分钟仅增长 4 MB）。实体持续生成/销毁的情况下没有累积增长，说明对象释放正常。

**3. 绘制批次控制良好。**
峰值 124 个 draw call 对 Godot 来说是极低水平（同规模场景常见 300–800）。节点数 1522 也远低于单场景性能拐点。这意味着当前架构还有很大的内容填充余量。

**4. 三角面数偏高，是唯一的优化空间。**
36.6 万面主要来自实体模型与装饰件。当前对 60 FPS 无影响，但若要支持 4K/高刷或低端集显（如 Intel UHD、手机端），建议后续：
- 对远景装饰件启用 LOD（`visibility_range`）
- 实体模型统一压到 3k 面以内
- 墙面/地面大量重复几何改用 MultiMeshInstance3D

## 复现方式

1. 将探针脚本挂为 autoload（`PerfProbe="*res://tools/perf_probe.gd"`）
2. 启动游戏，探针自动开局并写 `perf.csv`
3. 620 秒后自动退出，用任意表格工具分析

探针每 5 秒记录：`t, fps, mem_mb, nodes, draw_calls, prims`。

---

## LOOK2 轮 1080p 复测（2026-10-26）

> 视觉真实度改造（`docs/LOOK2.md`）加完污渍贴花、闪烁灯罩贴片、SSR 扩面之后的
> 1080p 红线复核。`tools/_perf_scene.tscn`，每层固定机位测 120 帧，垂直同步关。
> 同一台 Intel Arc 集显，渲染器 Forward+。

| 层 | 平均帧耗 | 帧率 | draw calls | 三角形 | 1080p 红线（≥60fps） |
|---|---|---|---|---|---|
| L1（garage，SSR 开） | 11.49 ms | 87.1 fps | 346 | 688,101 | 达标 |
| L0 | 9.27 ms | 107.9 fps | 141 | 164,128 | 达标 |
| L5 | 12.09 ms | 82.7 fps | 912 | 325,314 | 达标（降级后） |
| L11 | 11.16 ms | 89.6 fps | 330 | 453,417 | 达标 |

**降级记录**：L5 初测 17.03 ms（58.7 fps）不达标。关掉全部后处理仍有 14.6 ms，
说明大头在几何（912 draw calls、586 个网格）；SSIL 在集显上占约 5 ms，
对 L5 的暗色壁纸收益最低 → 层表写 `"ssil": false`（`look_env.gd` 的 L5 条目），
恢复 82.7 fps。其余层保持全效果。

**后续优化空间**（若再掉帧，按序执行）：
1. L5 家具上 LOD / MultiMesh 合批（912 dc 是全项目最高）
2. 体积雾 `length` 48 → 36（froxel 数随长度线性）
3. 阴影灯 2 → 1（`SHADOW_LIGHT_MAX`）


---

## LOOK3 轮 1080p 复测（2026-10-26）

> L0 视觉重制（新壁纸/地毯/吊顶三件套、荧光灯盘、确定性布灯）与 L1/L5 曝光校正
> 之后的标准复核。`tools/_perf_probe.gd`，1920×1080，垂直同步关，每层固定机位
> 测 120 帧。同一台 Intel Arc 集显，Forward+。

| 层 | 平均帧耗 | 帧率 | draw calls | 三角形 | omni 灯 | 阴影灯 | 红线 ≥60fps |
|---|---|---|---|---|---|---|---|
| L0 | 8.81 ms | 113.5 fps | 76 | 166,671 | 98 | 2 | ✓ |
| L1 | 10.93 ms | 91.5 fps | 304 | 670,324 | 145 | 1 | ✓ |
| L5 | 10.68 ms | 93.6 fps | 732 | 247,507 | 134 | 2 | ✓ |

对比 LOOK2 轮：L0 从 107.9 → 113.5 fps（灯具贴片几何更少、确定性布灯总量略降），
L1 从 87.1 → 91.5 fps，L5 从 82.7 → 93.6 fps。三层全部达标，有余量。

全层冒烟：3 种子 × 全层级，0 脚本错误（`tools/smoke_levels.gd`）。

## LOOK4 轮 1080p 复测（2026-10-27）

> L0 灯光重做（灯盘改朝下 SpotLight3D、布灯密度 every 5→2、自发光过曝）
> 之后的标准复核。`tools/_perf_scene.tscn`，1920×1080，垂直同步关，
> 每层固定机位测 120 帧。同一台 Intel Arc 集显，Forward+。

| 层 | 平均帧耗 | 帧率 | draw calls | 三角形 | 红线 ≥60fps |
|---|---|---|---|---|---|
| L0 | 10.36 ms | **96.5 fps** | 142 | 159,911 | ✓ |
| L1 | 10.77 ms | **92.8 fps** | 343 | 687,000 | ✓ |
| L5 | 10.61 ms | **94.3 fps** | 905 | 298,814 | ✓ |

对比 LOOK3 轮：L0 从 113.5 → 96.5 fps。原因明确：布灯密度 every 5→2（约 98 → 248 盏），
多出的全是无阴影 SpotLight3D（聚光阴影只渲染 1 个面，全向灯要 6 个），代价可接受；
若需要回血，优先降 `light_every` 或 `light_cap`，不动画面参数。L1/L5 无回归。

全层冒烟：3 种子 × 全层级，0 脚本错误（`tools/smoke_levels.gd`）。

## 冷启动实测（2026-10-26，瘦身轮）

数据来源：`tools/accept_flow.gd --mode=boot`（headless，SLIM_BOOT_PROFILE=1 可复跑分相计时），
主菜单就绪以菜单面板可见、可点击为准。

| 阶段 | 优化前 | 优化后 |
|---|---|---|
| 进程内冷启动（含 autoload） | 3063 ms | **1225 ms** |
| 场景实例化 → 菜单就绪 | 2853 ms | 1177 ms |
| autoload 阶段（音频 279 键预载等） | ~210 ms | ~50 ms（只建索引，流按需载） |
| main.tscn 加载+脚本编译链 | ~1.6 s | ~0.3 s（player.tscn / level.gd 改按需） |
| UI 构建批 | 1259 ms | 886 ms（其中 ~590 ms 延后一帧） |

### 改动点

1. **音频懒加载**（scripts/core/audio.gd）：启动只建索引（键→路径、随机组、脚步地表表），
   每条 ogg 第一次播放时才 load；hover/click 启动后下一帧异步补载，避免首点卡顿。
2. **按需加载玩家与层级脚本**（scripts/main.gd）：player.tscn 与 level.gd（含整条
   geom/gen/props/entities 编译链）改到进入游戏时加载，主菜单路径不再背这些包。
3. **UI 分两批**（scripts/main.gd）：hud/menus/settings/post_fx/sanity_fx 立即建；
   inv/chat/computer/trade/writer 延后一帧建（未构建按"未打开"处理，调用点已加防护）。
4. **菜单 3D 走廊背景延后一帧**（scripts/ui/menus.gd）：菜单文字先画，走廊下一帧补上。

### 回归验证

- `accept_flow --mode=boot`：FLOW_MENU_TO_GAME_TO_MENU_OK，0 脚本错误
- `accept_levels`：36 层 × 2 种子 NO_FAILS
- `accept_patrol L0 30s`：BAD=0
- 导出包（exe 109M + pck 260M）：headless 900 帧冒烟 0 脚本错误；真实窗口实跑 3 分钟无自退
