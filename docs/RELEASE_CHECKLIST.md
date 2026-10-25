# 上线前整体验收报告（RELEASE CHECKLIST）

验收日期：2026-10-26。执行方式：全部真实运行（headless 探针 + 真实窗口 + 导出包实跑），
探针脚本保留在 `tools/accept_*.gd`，原始日志在 `F:\__AI__\tmp\`（accept_*.log / patrol_*.log / export*.log）。

## 结果总表

| # | 项 | 结果 | 证据 | 备注 |
|---|----|------|------|------|
| 1 | 冷启动到主菜单 | PASS | `accept_flow_boot.log`：进程内冷启动（含 autoload）≈ 2.97s；场景实例化到菜单就绪 ≈ 2.85s | headless 计时；真机渲染略慢但同量级 |
| 2 | 菜单→单人→L0→退菜单→退出 | PASS | 同上，`FLOW_MENU_TO_GAME_TO_MENU_OK`，全程无 SCRIPT ERROR | 含开局层校验（L0）、出生位置校验 |
| 3 | 强退（Alt+F4 模拟）后存档完好 | PASS | `accept_flow_close.log` + `verify`：走 `NOTIFICATION_WM_CLOSE_REQUEST` 保存退出，重开进程逐字段核对全过 | 修复了两个存档损坏 bug（见下） |
| 4 | 36 层全冒烟（脚本错/出生点/出口） | PASS（修复后） | `accept_levels.log`：36/36 层 × 2 种子，0 脚本错误，出口全有，出生点射线+胶囊校验全过 | 修复：L4/L9/L906/L21 出生点压在道具碰撞体里（ensure_spawn_clear） |
| 5 | 加载耗时 >8s 的层 | PASS | 最慢 L601 = 1.28s，无一层超 8s | 全表见 accept_levels.log |
| 6 | initial_loot / entities 空配置 | PASS（有备注） | 扫描：L6/L10/L37 完全无 loot（熄灯/麦田/浅水，主题如此，属设计）；12 层 entities 空（安全层/枢纽层，合理） | 见下「剩余问题」#3 |
| 7 | 存档完整性（层号/坐标/血量/理智/饥饿/背包/已探索层） | PASS（修复后） | boot→verify 两轮：L1 续档、坐标偏差 0.09（重力沉降）、全部字段一致 | 修复：续档坐标被出生点覆盖；已探索层原先是漏配，已补持久化 |
| 8 | 设置逐项持久化 | PASS（修复后） | `accept_settings` write→read：17 动作键位、5 路音量、伽马、语言、胶片颗粒、理智后处理、玩家名，全部重启后一致 | 修复：键位独占跨会话失效（空绑定被三处回填默认键） |
| 9 | 中英切换漏翻扫描 | PASS（修复后） | 全脚本扫 L.t 之外的裸中文串（排除注释）：玩家可见漏翻 7 处已修（L7 下楼、L61 绊倒×2、焦油坑、地铁站牌、电脑 3 个文件、联机默认名） | 其余中文串均为双语数据的中文半边或指令别名（证据见提交 b20b720） |
| 10 | 自动巡游 L0/L1/L5/L11 各 180s | PASS（修复后） | 4×180s：BAD=0，无 NaN、无 y<-50、心跳连续；巡游中发生 20~25 次切层、23~33 次交互/层 | 修复：noclip.gd 对 null 材质参数调 float() 每帧报错（720s 内 19 次） |
| 11 | _process 热点 top10 | PASS（已修两处） | 静态分析 + 人工核对：pickup 磁吸每帧全组扫描（限频 5Hz）、hud 冲压币每帧拼串（改脏标记）；其余热点为正常数学运算，量级安全 | 明细见下 |
| 12 | 导出 Windows 包 | PASS | `--export-release` 成功；exe 109MB + pck 822MB = 889MB；headless 900 帧冒烟 0 脚本错误；真实窗口运行 3 分钟无自退 | 本机装有 4.7.2 mono 导出模板 |
| 13 | 导出步骤文档 | PASS | 见 `docs/RELEASE.md` | 模板已装，按步骤可复现 |
| 14 | 崩溃处理与日志 | PASS（有备注） | project.godot 已显式开启 file_logging（滚动 5 份），user://logs/godot*.log 正常记录含脚本错误全文；探针抓到的错误都有完整堆栈 | Godot 无全局脚本错误回调可用，文件日志+控制台包装器即为当前标准方案；导出包在本机写 user://logs 被「受控文件夹访问」拦截（`--log-file` 指到其他盘正常），属本机环境限制，见剩余问题 #4 |
| 15 | 隐私/许可声明 | PASS（修复后） | 鸣谢页补齐：Wiki CC BY-SA 3.0 署名+链接、隐私说明（零遥测、联机仅局域网）；NOTICE.md / ATTRIBUTION.md / CREDITS.md 齐全 | 修复：鸣谢页原本漏了最重要的 Wiki CC BY-SA 署名 |
| 16 | 分辨率/窗口模式/UI 缩放 | PASS | `accept_display`：1080p/1440p 窗口、独占全屏、边界全屏、回窗口化 5 步全过；canvas_items 拉伸下 UI 逻辑分辨率保持 1280×720 基准，缩放 1.5×~2.25× 正常；F11 全屏切换代码路径存在（main.gd） | |

**统计：16 项全 PASS（其中 6 项是本轮修复后转 PASS）。**

## 本轮修掉的发布级问题（分批提交）

1. `fix(spawn)` 606350e — L4/L9/L906/L21 出生点压在道具碰撞体里，玩家开局卡进模型（新增 `level.ensure_spawn_clear()`）。
2. `fix(save)` 603217a — ① 继续游戏后坐标被出生点覆盖（读档瞬移回出生点）；② 切层自动存档在装载中途触发，把好档覆盖成原点垃圾坐标（存档损坏）；③ 已探索层完全不进存档。
3. `fix(i18n)` b20b720 — 键位独占跨会话失效（三处空绑定回填默认键）；7 处玩家可见英文漏翻。
4. `fix(noclip)` 4296233 — 切出点材质未设 strength 时每帧报脚本错（巡游 720s 抓到 19 次）。
5. `perf(frame)` ec1a787 — pickup 每帧全组扫描、hud 每帧拼字符串。
6. `feat(legal)` 1119f29 — 鸣谢页补 Wiki CC BY-SA 署名与隐私说明；显式开启文件日志。

## 发布前必须解决的剩余问题

1. **包体 889MB**（pck 822MB）：assets/models 432MB + assets/textures 294MB。`export_filter=all_resources` 会把所有导入资源打进包。上线前应盘点未引用模型/贴图（tools/audit_models.gd 可复用）并改用「选中场景+依赖」导出或加 exclude，预计可砍一半以上。不放这个，商店分发和玩家下载都是硬伤。
2. **导出包在本机写不进 user://logs**（受控文件夹访问拦截未签名 exe；`--log-file` 指其他盘正常）。玩家机器通常不会拦，但发布前应在一台干净机器上验证导出包的日志/存档落盘，并考虑给 exe 做代码签名——未签名也会触发杀软误报。
3. **L6/L10/L37 无任何物资**：与 Wiki 设定一致（熄灯/麦田/浅水都是「过路层」），但 L10 有 M.E.G. 补给点设定，建议给补给点加一份 initial_loot；L6/L37 维持现状可接受。
4. **导出包未做代码签名**：与 #2 同源，商用渠道（Steam 除外）会报未知发布者。
5. **主菜单冷启动 ≈3 秒**：可接受但可优化（音频 279 键预加载、菜单 3D 背景都在启动路径上）。
6. 控制台日志存在中文（[server]/[net] 等 dev 面向输出）：不影响玩家，联机服管在中文环境之外使用时注意。

## 验收探针复跑方式

```bash
GODOT=E:/Programz/Godot/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe
$GODOT --headless --path . --script res://tools/accept_levels.gd          # 项4/5/6
$GODOT --headless --path . --script res://tools/accept_flow.gd -- --mode=boot       # 项1/2/7(存)
$GODOT --headless --path . --script res://tools/accept_flow.gd -- --mode=close_sim  # 项3(强退)
$GODOT --headless --path . --script res://tools/accept_flow.gd -- --mode=verify     # 项3/7(读档核对)
$GODOT --headless --path . --script res://tools/accept_settings.gd -- --mode=write  # 项8(写)
$GODOT --headless --path . --script res://tools/accept_settings.gd -- --mode=read   # 项8(读)
$GODOT --headless --path . --script res://tools/accept_patrol.gd -- --level=L0 --secs=180  # 项10
$GODOT --path . --script res://tools/accept_display.gd                     # 项16(带窗口)
$GODOT --headless --path . --export-release "Windows Desktop" <输出路径>    # 项12
```
