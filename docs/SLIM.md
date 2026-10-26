# 包体瘦身与冷启动优化报告（SLIM 轮，2026-10-26）

工作分支 `feat/slim`（独立工作树）。工具：`tools/audit_refs.gd`（引用盘点）、
`tools/accept_flow.gd`（冷启动计时）、`tools/shot_levels.gd`（画质 A/B 截图）。

## 前后体积对比

| 项 | 优化前 | 优化后 | 变化 |
|---|---|---|---|
| 导出 exe | 109 MB | 109 MB | 持平（mono 模板自带运行时） |
| 导出 pck | 822 MB | **260 MB** | **-562 MB（-68%）** |
| 分发合计 | 889 MB | **369 MB** | 目标 pck ≤400 MB 达成 |
| assets/models | 432 MB | 344 MB | -88 MB |
| assets/textures | 294 MB | 248 MB | -46 MB |
| assets/fonts | 33 MB | 1.9 MB | 子集化（原件备份 F:/__AI__/_shared/） |
| .godot/imported 缓存 | 719 MB | 521 MB | 见下「压缩策略」 |

主菜单冷启动：3063 ms → **1225 ms**（目标 ≤1500 ms 达成），明细见 `docs/PERFORMANCE.md`。

## 删了什么（留档，可复核 docs/ASSET_AUDIT.md）

引用盘点工具从 main_scene 出发建图：tscn ext_resource、load/preload、models.gd
CATALOG 逻辑名、geom 动态拼路径的 tex_id、gltf/glb 外挂贴图 uri 全部算引用；
运行时字面量池完全找不到的才判未引用（保守）。共删 1522 个文件（含 .import）：

1. **glb 内嵌贴图的散装残留（~60 MB）**：backrooms_kit 72 张、imported/user 78 张
   旁置 jpg/png——glb 的贴图都是 bufferView 内嵌，这些散文件是当年解包提取时的遗留。
2. **kenney 预览图与未用件（~13 MB）**：Car Kit Previews 49 张、food/char 系列 316 个
   glb（无任何调用方）。
3. **没进任何场景的 4k 变体模型（~8 MB）**：adjustable_wrench_4k、concrete_floor_02_4k
   等 26 个 glb（CATALOG 里登记的都是 1k 版，4k 版无调用方）。
4. **未用的 PBR 贴图组（~25 MB）**：wood_floor_worn、brick/plaster/metal/dirty 等
   子目录里的整组 diff+nor+arm，levels 数据与 geom.gd 的映射都不指向它们。
5. tools/ 引用的 5 项（char_character-a/h、food_bread 等）保留未删。

## 导入设置与压缩策略

- **assets/textures（核心 PBR 组，93 张）**：lossless → **VRAM 压缩**
  （PC 导出走 S3TC/BPTC），nor_gl 标记 normal_map=1，全部开启 mipmap
  （此前 mipmap 关闭，远处墙面有莫尔纹闪烁，开启后更真实）。
- **assets/models 下道具贴图（637 张）**：lossless → 有损 WebP q0.8 + mipmap。
  道具贴图逐一 VRAM 会把 pck 推回 500MB 级（1K DXT1 含 mipmap 683KB/张 vs
  WebP ~150KB/张），有损压缩的观感损失远低于降分辨率，故道具走有损。
- **A/B 对比**：同一镜头、同种子下 lossless vs 瘦身后的整帧 PSNR
  L0=38.6 dB / L5=49.1 dB / L11=41.5 dB（>35 dB 属肉眼不可分辨），
  对比图在 docs/shots/AB_*.png / AB_*_zoom.png（上=压缩前，下=压缩后）。
- **字体**：NotoSansSC Regular/Bold 按 2207 个实际用字 pyftsubset 子集化，33M→1.9M。

## 导出配置与实测

- export_presets.cfg（新增，按项目惯例不入库）：exclude_filter 排除
  `tools/*, docs/*, *.md, scenes/_shot*` 等；texture_format 仅 s3tc_bptc。
- 导出命令：`godot --headless --path . --export-release "Windows Desktop" build/windows/TheBackrooms.exe`
- **headless 冒烟**：900 帧 0 脚本错误，279 音频索引键就位。
- **真实窗口实跑**：3 分钟无自退、无脚本错误（日志 F:/__AI__/tmp/slim_export_live2.log）。

## 还能怎么砍（本轮未做，留待后续）

1. ** scn 大件 101 MB**：grass_bermuda（7.2M）、user_hotelhall（6.2M）、
   电力杆（6.0M）、巨石（5.6M）、盆栽（5.6M/2.4M）都是 Poly Haven 扫描件，
   网格密度离谱。tools/decimate_glb.py 可减面，但要逐个核对观感，风险大于收益。
2. **exe 109 MB**：本机只装了 mono 导出模板；项目纯 GDScript，换 non-mono
   模板可省 ~60 MB（需另装模板）。
3. user_partygoer_0.png 等实体贴图 2K 保留（近景特写，压缩观感优先）。
4. McpInteractionServer 仍编进正式包，但非调试构建下 `_ready()` 直接停止处理
   且不监听端口；若要进一步缩包，可在导出前裁掉这个 Autoload。
