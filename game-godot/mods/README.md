# 电脑功能模组

游戏启动时，`ComputerAPI` 会扫一遍 `res://mods/` 下的每个子目录。找到声明了
`implements: computer` 的模组，就把它当成电脑后端，文件操作、终端命令、联网
全部走它。一个都没找到时用内置的 `VFS` + `NetState`。

## 目录结构

```
mods/
  example/            一个模组一个目录
    mod.json          清单
    example_backend.gd 实现脚本
```

## mod.json

```json
{
  "name": "示例模组（只转发）",
  "implements": "computer",
  "script": "example_backend.gd"
}
```

| 字段 | 说明 |
| --- | --- |
| `name` | 显示名，只进日志和排查信息 |
| `implements` | 必须是 `computer`，写别的会被跳过 |
| `script` | 相对模组目录的脚本路径，必须存在 |

## 脚本要实现的接口

脚本 `extends Node`。下面七个方法按需实现，签名照抄：

```gdscript
func fs_list(path: String) -> Array            # 每项 {name, dir, size}
func fs_read(path: String) -> String
func fs_write(path: String, data: String) -> bool
func fs_delete(path: String) -> bool
func run_command(cmd: String) -> String        # 返回要显示在终端里的文本
func net_available() -> bool
func fetch_wiki(page: String, progress := Callable()) -> String
```

`fetch_wiki` 里有等待时写成协程（函数体里 `await`），调用方本来就是 `await` 的。

没实现的方法自动回落到内置实现，所以可以先只写 `fs_*`，命令照旧能用。
一个方法都不写也行，那样跟没装模组一个效果。

还有几个可选方法，界面会用到，缺了就用内置 `VFS` 的数：

```gdscript
func fs_mkdir(path: String) -> bool
func set_device(dev: String) -> void           # phone / tablet / laptop / desktop / obj93
func disk_info() -> Dictionary                 # {used, quota, free}，单位字节
func has_space_for(incoming: int, path := "") -> bool
func net_latency_ms() -> int
func wiki_payload(page: String) -> String
func transfer_seconds(size_bytes: int) -> float
```

## 几条约定

- 同时放多个模组时只认第一个能加载的，后面的会打一行日志跳过。想看另一个就把前一个挪走。
- 加载失败（清单缺失、`implements` 不对、脚本找不到、脚本 new 出来不是 Node）一律跳过并打日志，游戏继续用内置实现。
- `run_command` 里遇到 `cls` / `exit` 这类要动界面的命令，发 `ComputerAPI.command_clear` / `command_exit` 信号，别直接摸 UI 节点。
- 导出版要把 `mods/*` 加进导出过滤器的包含列表，否则打包时 `mod.json` 这种非资源文件会被漏掉。
- 示例模组默认就在跑，它把七个接口原样转给内置实现，行为跟没装一样。不想要就删掉 `mods/example/`。
