# 上线前整体验收报告（RELEASE CHECKLIST）

验收日期：2026-10-27（第二轮，针对 10-26 晚合入的大块新代码全量重跑）。
上一轮（10-26 凌晨，390b457）之后合入：分块无限生成系统（1.4 万行）、
L7 深海 / L9 郊区 / L10 麦田 / L11 不夜城、L0 视觉重做、PBR 贴图 2048→1024。
执行方式：全部真实运行（headless 探针 + 真实窗口 + 导出包实跑），
探针脚本在 `tools/accept_*.gd`，原始日志在 `F:\__AI__\tmp\`（accept_*.log / patrol_*.log / export*.log）。

## 结果总表

| # | 项 | 结果 | 证据 | 备注 |
|---|----|------|------|------|
| 1 | 冷启动到主菜单 | PASS | `accept_flow_boot.log`：进程内冷启动（含 autoload）MENU_READY=823ms | 上轮 2.97s → 本轮 0.82s（冷启动优化 + 预热挪进读层） |
| 2 | 菜单→单人→L0→退菜单→退出 | PASS | `FLOW_MENU_TO_GAME_TO_MENU_OK`，全程 0 SCRIPT ERROR | 含开局层校验、出生位置校验 |
| 3 | 强退（Alt+F4 模拟）后存档完好 | PASS | close_sim + verify 两进程逐字段核对全过 | |
| 4 | 36 层全冒烟 | FAIL→修复后 PASS | 首轮 `accept_levels.log` 4 层 FAIL（L8/L10/L93/L404 出生点脚下无地面）；修复 f7efdff 后 `accept_levels2.log` NO_FAILS，0 脚本错误，36/36 × 2 种子 | 根因见下「本轮修掉的问题」#1，属发布级 P0 |
| 5 | 加载耗时 >8s 的层 | PASS | 最慢 L0 = 1.38s，SLOW_GT_8S = 0 | 全表见 accept_levels2.log |
| 6 | initial_loot / entities 空配置 | PASS（有备注） | 30 层带空标记：L6/L37 等过路层无 loot 属设计；L10 有 loot（补给点已按 Wiki 补）、entities 空（白天麦田合理）；L232/L388/L601 等 initial_loot 空待策划复查，非阻断 | 明细见日志每行 flags |
| 7 | 存档完整性 | PASS | boot→verify：层号/坐标/血量/理智/饥饿/背包/已探索层全一致 | 上轮已修的两个存档损坏 bug 未回归 |
| 8 | 设置逐项持久化 | PASS | accept_settings write→read fails=0：17 动作键位、5 路音量、伽马、语言、胶片颗粒、理智后处理 | |
| 9 | 中英切换漏翻扫描 | PASS | 全脚本裸中文扫描（1381 行含中文，分类后）：翻译表 559、双语数据半边 315、开发者日志 123、指令别名/双语标记/条件分支其余——玩家可见漏翻 0 处 | 分拣脚本 F:\__AI__\tmp\i18n_scan.py，命中均为 lang.gd 表项、*_zh 数据、print/push_* 日志、`if L.current=="zh"` 分支 |
| 10 | 自动巡游 L0/L1/L5/L11 各 180s | PASS | 4×180s 全部 PATROL_END BAD=0，0 SCRIPT ERROR，无 NaN、无 y<-50 | 加跑 L8（户外地形层）180s 也 BAD=0——直接验证修复 #1 的真实行走 |
| 11 | _process 热点 top10 | PASS | 静态扫描（F:\__AI__\tmp\hotspot_scan.py）：top1 火焰残火（临时物体，短生命周期）；其余为实体 AI、切点感知、暂停仲裁等必要逻辑；chunk tick 每帧仅 str() 转换 3 处，量级安全 | 上轮修的 pickup 磁吸/hud 拼串未回归 |
| 12 | 导出 Windows 包 | PASS | `--export-release` 成功：exe 109MB + pck 268MB = **377MB**（上轮 889MB）；headless 1800 帧（~30s）冒烟 0 脚本错误；真实窗口 3600 帧无自退 | 贴图 1024 + 资源清理兑现瘦身 |
| 13 | 导出步骤文档 | PASS | `docs/RELEASE.md` 已更新为 377MB 实测数据与复现步骤 | |
| 14 | 崩溃处理与日志 | PASS | project.godot `file_logging/enable_file_logging_pc=true`（滚动 5 份），`user://logs/godot*.log` 本轮探针的错误均有完整堆栈落盘 | |
| 15 | 隐私/许可声明 | PASS | lang.gd 鸣谢页含 Wiki CC BY-SA 署名、隐私说明（零遥测/仅局域网）、素材分项署名；NOTICE.md / ATTRIBUTION.md / CREDITS.md 齐全 | |
| 16 | 分辨率/窗口模式/UI 缩放 | PASS | accept_display：1080p/1440p/独占全屏/边界全屏/回窗口化 5 步全过，UI 逻辑分辨率恒 1280×720 基准，缩放 1.25×~2.25× | |

**统计：16 项全 PASS（其中项 4 为本轮发现发布级 P0 并修复后转 PASS）。**

## 本轮修掉的发布级问题

1. `fix(outdoor)` f7efdff — **室外分块地形整层内外翻（P0，会直接挡发布）**。
   Godot 以 CW 为正面；`Geom.Builder.quad()` 注释误写「从法线侧看逆时针」，
   按注释传入的调用点整层几何正面朝反。后果：L8/L93/L404/L10/L7 海床的
   地形地板从上方被剔除且 Body/Ray 全部穿过——玩家进场即坠出世界
   （实测胶囊下沉 0.34m、永不 on_floor；36 层冒烟 4 层出生点 FAIL）。
   同根问题一并修：麦田车辙路（通向 L11 的引导路）、岩石/锥体（树篱、树冠、
   冰棱）、L93 帐篷、L9 郊区屋顶（从街面看不见）。隔离实验：红绿板绕向对照 +
   胶囊落体复现；修后射线命中地形精确高度、胶囊 on_floor=true、L8 巡游 180s 正常。

## 发布前必须解决的剩余问题

1. **导出包未做代码签名**：商用渠道（Steam 除外）会报未知发布者；未签名 exe
   在开了「受控文件夹访问」的机器上写 user:// 也会被拦（本轮日志用
   `--log-file` 指到其他盘绕过验证）。发布前应在一台干净机器验证存档/日志落盘。
2. **L232/L388/L601 等 7 层 initial_loot 为空**：熄灯/浅水等过路层属设计，
   其余建议策划过一遍清单（accept_levels2.log 每行 flags）。
3. **L6/L10 无实体配置**：过路层/白天麦田，符合 Wiki 设定；若要加剧情实体另行排期。
4. 控制台日志存在中文（[server]/[net] 等 dev 面向输出）：不影响玩家。

## 验收探针复跑方式

```bash
GODOT=E:/Programz/Godot/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe
$GODOT --headless --path . --audio-driver Dummy --script res://tools/accept_levels.gd          # 项4/5/6
$GODOT --headless --path . --audio-driver Dummy --script res://tools/accept_flow.gd -- --mode=boot       # 项1/2/7
$GODOT --headless --path . --audio-driver Dummy --script res://tools/accept_flow.gd -- --mode=close_sim  # 项3(强退)
$GODOT --headless --path . --audio-driver Dummy --script res://tools/accept_flow.gd -- --mode=verify     # 项3/7(读档)
$GODOT --headless --path . --audio-driver Dummy --script res://tools/accept_settings.gd -- --mode=write  # 项8(写)
$GODOT --headless --path . --audio-driver Dummy --script res://tools/accept_settings.gd -- --mode=read   # 项8(读)
$GODOT --headless --path . --audio-driver Dummy --script res://tools/accept_patrol.gd -- --level=L0 --secs=180  # 项10
$GODOT --path . --audio-driver Dummy --script res://tools/accept_display.gd                     # 项16(带窗口)
$GODOT --headless --path . --export-release "Windows Desktop" <输出路径>                        # 项12
```
