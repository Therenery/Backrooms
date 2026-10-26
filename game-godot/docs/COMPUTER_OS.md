# 游戏内电脑系统（第 6 节）收尾记录

范围：`scripts/ui/computer.gd`、`scripts/core/vfs.gd`、`scripts/core/net_state.gd`，
以及两处生成点（`scripts/world/gen/level_indoor.gd`、`scripts/world/gen/level_place.gd`）。
世界生成的大逻辑没有动。

## 1. 开始菜单

- 任务栏最左边加了「▣ 开始」按钮，点击后在任务栏上方弹出应用列表。
- 列表五项：文件、资料库、记事本、设置、关机。
- 弹出时铺一层透明挡板盖住整个屏幕，点挡板任意位置关闭菜单；点菜单项会先关菜单再开应用。
- 菜单高度按行数算，桌面和平板共用同一套 `_toggle_start_menu()`。
- 设置应用是新写的 `_open_settings()`：显示系统名、设备类型、网络状态、磁盘占用条。
- 文本全部走 `L.t()`，新增 key 都有中英两栏。

## 2. 任务栏窗口按钮

- `windows` 数组现在有读取方：`_refresh_window_buttons()` 按数组重建按钮。
- 窗口增删、切窗、最小化、恢复都会调这个函数，按钮和窗口状态始终一致。
- 点按钮的规则：
  - 窗口已最小化 → 恢复并前置；
  - 点的是当前窗口 → 最小化；
  - 其余情况 → 前置。
- 当前窗口的按钮用蓝色底高亮，最小化的按钮整体变暗。
- 前置靠 `parent.move_child(win, 最后一个位置)`，同时更新 `active_win`。

## 3. 窗口最小化

- `_make_window()` 标题栏加「—」按钮，和「✕」并排。
- 最小化只改两件事：窗口 `visible = false`，`minimized` 标记置真；窗口节点和任务栏按钮都保留。
- 恢复时重新显示并前置。
- 手机没有任务栏，最小化按钮直接隐藏，避免窗口收起来以后找不回来。
- 窗口标题栏现在也响应左键点击，点一下就把窗口提到最前。

## 4. 两个确定性 bug

### 4.1 haiku 主题没人用

`level_place.gd` 的据点布置里，L11 城市据点（`group == "city"`，全项目只有这一处）额外摆一台
`Props.computer("haiku")`。位置在据点 `c + (1.5, 0, 1.5)`，朝向和主电脑一致。
原来那台 kolibri 机器保留，两套主题都能看到。

### 4.2 terminal 不是主题 key

`level_indoor.gd:1547` 和 `level_place.gd:453` 原来传 `Props.computer("terminal")`，
`THEMES` 里没有 `terminal`，`_theme()` 静默回落到 ReactOS，于是命令行终端开出了图形桌面。
两处都改成 `"freedos"`，`Props.Computer.build()` 也会按 `os_name == "freedos"` 使用「使用终端」的交互提示。

## 5. 磁盘容量

`VFS` 新增：

- `DEVICE_QUOTA`：手机 8MB、平板 16MB、笔记本 32MB、台式机 64MB、Object 93 4MB；
- `set_device(dev)`：打开设备界面时调用，按机型切换 `quota_bytes`；
- `used_bytes()` / `free_bytes()`：递归统计文件正文的 UTF-8 字节数；
- `has_space_for(incoming, path)`：覆盖同名文件时只算增量；
- `fs_write()`：空间不够直接返回 `false`，已有文件不会被截断，也不会创建半截目录。

界面上的反馈：

- 文件管理器底部状态栏显示「N 项 · 磁盘 已用 / 总容量」；
- 设置应用里有占用百分比和进度条；
- Wiki 下载失败时按钮显示「磁盘已满，写不进去」，鼠标悬停能看到当前占用；
- 记事本保存失败时状态栏用红字提示，不再假装保存成功。

当前实现里整台机器共用一份虚拟磁盘，容量按当前机型计算。换设备只换配额，文件跟着走。

## 6. 下载耗时与进度

`NetState` 新增：

- `transfer_seconds(size_bytes)`：`0.35s` 固定开销 + 层级延迟 + 正文大小 / 有效带宽；
- 有效带宽 `9000 B/s`，按延迟衰减（`1 - ms / 1600`，最低保留 12%）。延迟高的层级明显更慢；
- `wiki_payload(page)`：把标题、正文、原页面链接拼成要保存的纯文本；
- `fetch_wiki(page, progress)`：分 12 步等待，每步回调 0.0~1.0 的进度；离线仍然立刻返回空。

Wiki 窗口里：

- 下载按钮按下后变成百分比，窗口内出现细进度条；
- 在线且未缓存时，按钮的 tooltip 显示页面大小和预计秒数；
- 下载完成后才写盘，写盘失败不会留下半个文件。

以 L11（80ms）的 `level-0` 为例，实测约 0.49 秒，估算 0.48 秒。原来只等 15~80ms 的 ping，现在有真实的传输时间。

## 7. 平板：SlateOS

- `THEMES` 新增 `tablet`，产品名 `SlateOS`，深色外壳 + 浅色窗口。
- `open_ui()` 里，平板如果还带着 `pocket` 就换成 `tablet`，物品数据不用改。
- `_build_tablet()` 是独立的横屏布局：
  - 顶部状态栏：系统名、设备类型、网络延迟、电量；
  - 左侧 64px 应用栏：资料库、文件、终端、记事本、设置；
  - 中间是窗口区域，应用开成可拖动窗口；
  - 底部任务栏：开始按钮、窗口按钮、关机。
- 手机继续用原来的竖屏 PocketOS 网格，两者不再共用同一套布局。
- 平板的启动画面也补了 `SlateOS 3.2` 一行。

## 8. 验证

启动检查：

```
Godot_v4.7.2-stable_mono_win64_console.exe --headless --path . --quit-after 3
```

输出只有引擎版本、Settings、Audio 和 MCP 端口占用提示，没有脚本错误。

临时探针（跑完已删）覆盖：

- 开始菜单弹出 5 项、外部点击关闭、开应用自动关闭；
- 任务栏按钮数量随窗口变化、最小化后按钮保留并变暗、再点恢复；
- 磁盘配额按机型切换、超容量写入被拒且不落盘；
- L11 在线抓取成功、12 次进度回调、耗时接近估算；
- 平板 `os_name == "tablet"`、有任务栏、窗口能最小化恢复；
- 手机窗口的最小化按钮隐藏。

全部通过。

## 9. 已知取舍

- 手机没有任务栏，所以没有最小化；窗口只能关掉重开。
- 任务栏窗口按钮固定 96px 宽，同时开五个窗口会挤，暂时没做横向滚动。
- 磁盘容量按机型算，文件本身不区分设备；以后接真系统时可以按挂载点拆开。

## 10. 复核与补丁（2026-10-26）

本轮先用临时探针实际驱动界面，再跑启动检查。探针 46 项断言全过：

- 开始菜单：5 项、挡板存在、点外部关闭、平板菜单位于任务栏上方；
- 任务栏：窗口按钮数量跟随窗口、点按钮前置、当前窗口再点最小化、按钮变暗、再点恢复、关窗同步；
- 最小化：桌面和平板有可见按钮，手机隐藏；
- 平板：`os_name == "tablet"`、主题名 SlateOS、左侧应用栏、底部任务栏、窗口能收能恢复；
- 磁盘：手机 8MB、4MB 写入成功、5MB 被拒、占用不变、没有半截文件、切回台式机 64MB；
- 下载：L11 在线、4KB 约 0.90 秒、12 次进度回调、最后一次为 1.0。

复核时发现三处边界问题，已修：

1. **连点两次设备会叠出两套桌面。** 开机动画等 0.9 秒，这期间再调一次 `open_ui()`，两个协程醒来都会建界面。`_boot()` 现在领一个自增序号，醒来先核对；`close_all()` 也让序号加一，旧协程直接退出。探针里连续调用两次，最终只有一套界面。
2. **Wiki 下载先跑完传输再查容量。** 磁盘满时玩家白等一整趟。现在按下按钮先算页面字节数，调 `VFS.has_space_for()`，放不下立刻显示「磁盘已满，写不进去」，不发起传输；在线页面悬停时也会提示容量不足。
3. **桌面窗口能拖出屏幕。** 桌面根节点开了 `clip_contents`，拖动时保留 80px 在屏幕内，标题栏不会被拖到找不回来的位置。

启动检查（9090 被本机另一个 Godot 实例占着，用环境变量换到 19090，代码没动）：

```
$ GODOT_BRIDGE_PORT=19090 Godot_v4.7.2-stable_mono_win64_console.exe --headless --path . --quit-after 3
Godot Engine v4.7.2.stable.mono.official.ed1daf0bf - https://godotengine.org

[Settings] 键位就绪：17 个动作，17 个默认
[Audio] 音频素材预加载完成，共 228 个索引键
McpInteractionServer: Listening on 127.0.0.1:19090
McpInteractionServer: Stopped
```

临时探针跑完已删。

## 11. 接口层与模组（2026-10-26）

界面和文件系统之间加了一层门面 `scripts/core/computer_api.gd`（autoload 名
`ComputerAPI`）。`computer.gd` 现在只调这一层，`VFS.` / `NetState.` / `WikiDB.`
的直调和 13 处 `/root/VFS` 守卫都删掉了。

### 11.1 接口契约

七个正式接口，换后端时只需要这七个：

| 方法 | 返回 | 说明 |
| --- | --- | --- |
| `fs_list(path)` | `Array[Dictionary]` | 每项 `{name, dir, size}`，目录在前 |
| `fs_read(path)` | `String` | 不存在或路径是目录时给空串 |
| `fs_write(path, data)` | `bool` | 父目录自动建；写不下返回 false |
| `fs_delete(path)` | `bool` | 不存在返回 false |
| `run_command(cmd)` | `String` | 终端命令，返回要显示的文本 |
| `net_available()` | `bool` | 这台机器现在有没有网 |
| `fetch_wiki(page, progress)` | `String` | 协程，调用方 `await` |

契约之外还有几件界面要用的小工具，不进七个接口，因为换后端时这些数仍要从游戏
自己的数据里取：

- `fs_mkdir(path)`、`set_device(dev)`、`disk_info()`、`has_space_for(bytes, path)`；
- `net_latency_ms()`、`wiki_payload(page)`、`transfer_seconds(bytes)`；
- 资料库只读转发：`page_ids()`、`pages_in(cat)`、`title_of(id)`、`body_of(id)`、
  `url_of(id)`、`search(q)`、`difficulty_of(id)`、`exits_of(id)`、`entrances_of(id)`。

**缺后端时的返回值**：`fs_list` 给空数组，`fs_read` / `fetch_wiki` 给空串，
`fs_write` / `fs_delete` / `net_available` 给 false，`run_command` 走内置命令表。
任何一项缺失都不抛错，界面不会因为后端没挂上就崩。

**命令层的两条副作用**：`cls` 和 `exit` 只返回空串，真正要做的事通过
`command_clear` / `command_exit` 两个信号交给界面。终端窗口自己决定清哪块
文本、关哪个窗口，命令层不碰 UI 节点。

### 11.2 backend 怎么换

`ComputerAPI.backend` 是一个 `Node`。为 `null` 时走内置实现（`VFS` + `NetState`）；
非空时七个接口逐个转给它，某个方法它没实现就自动回落内置实现。

`_ready()` 扫 `res://mods/` 的每个子目录，读 `mod.json`，校验 `implements` 是
`computer`，`load()` 脚本、`new()` 出实例、挂成子节点并赋给 `backend`。
只认第一个能用的，后面的打日志跳过。加载失败（清单坏了、脚本找不到、new 出来
不是 Node）同样跳过并打一行日志，游戏继续用内置实现。

日志长这样：

```
[ComputerAPI] backend 已换成 mod「示例模组（只转发）」(res://mods/example)
[ComputerAPI] mods 目录里没有可用模组，用内置实现
[ComputerAPI] 没有 mods 目录，用内置实现
[ComputerAPI] mod「_bad」跳过：implements 是「graphics」，不是 computer
```

### 11.3 模组格式

一个目录 + 一份清单：

```
mods/example/mod.json          {"name": ..., "implements": "computer", "script": "example_backend.gd"}
mods/example/example_backend.gd  extends Node，实现七个方法
```

细节写在 `mods/README.md`，包含七个方法签名、可选方法、以及导出时要把
`mods/*` 加进包含过滤器这条注意事项。

### 11.4 本轮验收

- `--headless --path . --quit-after 3` 干净通过。
- 临时探针：七接口逐个调通；十条命令返回值与改造前逐条比对全等；
  摘掉 backend 后回落正常；`mods/example` 启用时 `backend_source` 指向
  `res://mods/example`，日志出现替换记录；三种失败路径（目录缺失、空目录、
  清单不合规）都落到内置实现。
- Wiki 侧：34 个 `cat=level` 页都补齐了 `difficulty` / `exits` / `entrances`，
  难度分布 `0×3、1×5、2×2、3×3、4×5、5×3、Blanche×1、Ψ×1、?×11`。
