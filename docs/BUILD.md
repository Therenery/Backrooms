# 打包与体积

## 前置：导出模板

Godot 的导出模板**版本号必须和引擎完全一致**，差一个小版本都不认。
放在：

```
%APPDATA%\Godot\export_templates\4.7.2.stable.mono\
    windows_release_x86_64.exe
    windows_debug_x86_64.exe
    ...
```

机器上原来只有 `4.6.stable.mono`，和 4.7.2 引擎对不上，导不出来。
从官方 release 下 `Godot_v4.7.2-stable_mono_export_templates.tpz`（1.2GB），
解压后把里面的 `templates/` 整个改名为 `4.7.2.stable.mono` 即可。
`.tpz` 就是 zip，但 `Expand-Archive` 不认这个后缀，用 `tar -xf` 解。

编辑器里「编辑器 → 管理导出模板 → 从文件安装」走同一条路，更省事。

## 导出

```powershell
# 目标目录必须先存在，Godot 不会自己建
New-Item -ItemType Directory -Path build\windows -Force

Godot_v4.7.2-stable_mono_win64_console.exe --headless --path . `
    --export-release "Windows Desktop" build/windows/Backrooms.exe
```

预设名带空格，用 `Start-Process -ArgumentList` 时必须写成 `'"Windows Desktop"'`，
否则会被拆成两个参数，报 `Invalid export preset name: Windows`。

产物是两件：`Backrooms.exe`（引擎本体，约 104MB）+ `Backrooms.pck`（全部素材）。
exe 里没有素材，pck 必须和 exe 放在同一目录。

## 体积

2026-10-23 的实测与调优：

| | PCK |
|---|---|
| 首次导出 | 1047 MB |
| 2048² 的 albedo/normal 改 1024² + VRAM 压缩 | 878 MB |
| 模型自带贴图统一 1024² + VRAM 压缩 | 813 MB |
| AO/粗糙度/金属度（`*_arm_1k`、`roughness.*`）降到 512² | 723 MB |

体积几乎全在纹理上（`ctex` 占 86%），模型网格和音频加起来不到 120MB。

### 纹理导入策略

- **albedo / normal 保持 1024²**。一张贴图铺 2 米，1024² 就是 512 px/m；
  再降一档到 512² 在近景会明显发糊，写实风格吃不住。
- **arm（AO/粗糙度/金属度）512²**。这类信息在表面上的变化尺度是分米级，
  减半肉眼看不出来。
- 全部走 **VRAM 压缩**（`compress/mode=2`）并开 mipmap。法线图要额外设
  `compress/normal_map=1`，走 BC5 双通道，否则会压出色带。
- `assets/textures/<surface>/{albedo,normal,roughness}.png` 原来是 2048² 无损，
  单张 6~12MB，42 张就吃掉 300MB —— 这是最值钱的一刀。

### 还能再降的地方

- 模型里**内嵌**的贴图（`*.glb` 自带的 4K 贴图）改不动，得用 Blender 或
  gltf-transform 重新导出。目前 `grass_bermuda_01_4k` 单个就 6.9MB。
- 未引用资源目前是全量打包（`export_filter="all_resources"`）。要剔除得先做
  依赖审计，因为不少资源是代码里按字符串 `load()` 的，静态分析会漏。

## 已知问题

- 启动时 stderr 有 `Failed to open 'user://logs/...'`。不影响游戏，日志文件
  照样会生成，是日志轮转时的一次性告警。
- `Failed to read the root certificate store`：Windows 证书库读取失败，
  游戏本身不走 HTTPS，无影响。
