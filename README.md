# The Backrooms

Godot 4.7 主工程在 [game-godot/](game-godot)。浏览器原型存档在 [game/](game/)，仅供对照。

## 现状

- **36 个层级**，其中 **22 个已接入分块无限生成**：L0、L0B、L1、L2、L3、L4、L5、L6、L6.1、L7、L8、L9、L10、L11、L21、L93、L232、L268、L283、L404、L601、L906
- 分块按坐标哈希生成，同一坐标永远得到同一块，走动范围不限
- 已有系统：理智 / 生命 / 饱食 / 感染、合成、交易、联机、可选字幕、多档存档
- 中英双语，界面语言可切

## 运行

1. 装 **Godot 4.7**（mono 版）
2. 用编辑器打开 `game-godot/project.godot`，按 F5

> 模型与贴图已入库：`game-godot/assets/models/` 与 `game-godot/assets/textures/` 合计约 790MB，
> 仓库整体约 1GB，克隆会比较慢。只想看代码可以用 `git clone --depth 1`。

## 目录

| 路径 | 内容 |
|---|---|
| `game-godot/` | Godot 主工程 |
| `game-godot/scripts/world/chunk/` | 分块生成核心：坐标哈希、块数据、流式器、各层生成器 |
| `game-godot/docs/` | 架构与实测文档，见下 |
| `game-godot/tools/` | 无头探针与截图脚本 |
| `game/` | React + Vite 浏览器原型（Arena 一轮生成），存档保留，不再维护 |

## 文档

- [game-godot/docs/CHUNK.md](game-godot/docs/CHUNK.md) —— 分块架构、哈希、接缝、实测表
- [game-godot/docs/ROOMS.md](game-godot/docs/ROOMS.md) —— 房间类层级骨架
- [game-godot/docs/MAZE.md](game-godot/docs/MAZE.md) —— 迷宫类层级骨架
- [game-godot/docs/OUTDOOR.md](game-godot/docs/OUTDOOR.md) —— 室外地形与洞穴
- [game-godot/docs/L1.md](game-godot/docs/L1.md) —— L1 可居区
- [game-godot/docs/AUDIO.md](game-godot/docs/AUDIO.md) —— 音频与字幕
- [game-godot/docs/INTERACT_FIX.md](game-godot/docs/INTERACT_FIX.md) —— 交互缺陷根因记录
- [game-godot/docs/COPY_TONE.md](game-godot/docs/COPY_TONE.md) —— 文案规范与改写对照
- [game-godot/docs/GAP_REVIEW.md](game-godot/docs/GAP_REVIEW.md) —— 缺口复查：改掉的、仍然有的、还没人管的

## 许可

本仓库按内容类型分别授权：

| 范围 | 许可 | 说明 |
|---|---|---|
| 源代码（GDScript、着色器、工具脚本、`game/` 旧原型） | MIT | [LICENSE](LICENSE) |
| 本项目原创的美术、模型、贴图、音频 | CC BY-NC-SA 4.0 | [LICENSE-ASSETS.md](LICENSE-ASSETS.md) |
| 改编自 Backrooms Wiki 的设定与文案 | CC BY-SA 3.0 | [game-godot/NOTICE.md](game-godot/NOTICE.md)、[game-godot/ATTRIBUTION.md](game-godot/ATTRIBUTION.md) |
| 第三方素材（Kenney、Poly Haven、字体等） | 各自原始许可 | [game-godot/CREDITS.md](game-godot/CREDITS.md) |

代码可以自由使用、修改、商用，保留版权声明即可；美术与音频允许非商业的修改和再分发，
但不得用于商业用途，衍生作品须以同样许可发布。商业授权请联系仓库所有者。

## 设计取向

- 层级设定以英文 Backrooms Wiki（Wikidot）原页为准
- 无限层用分块程序化生成，有限层做成独立小场景
- 系统提示只报结果，不写文学描写

## 已知缺失

- 剩余 14 层未接分块（多数是有限层或单体场景：L0A、L26、L33、L37、L52、L94、L388、L3999、L421、L666、L810、L974、HUB、LEX）
- 内容：Clicker 实体未实现，L21 走廊按 Wiki 本该常见，现在不生成
- 玩法：玩家之间的交易与以物易物未开放（只有 NPC 交易）
- 联机：客户端切层是本地的，主机不同步跟着换层，多人分散在不同层时体验不完整
- 发布：导出包未做代码签名；14 个手工层里只有 L26 有进层保底物资，其余靠随机散落，待策划复查

