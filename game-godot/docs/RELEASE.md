# 导出与发布步骤（Windows）

本机已装 Godot 4.7.2 mono 导出模板（`%APPDATA%\Godot\export_templates\4.7.2.stable.mono\`），
`export_presets.cfg` 已有 "Windows Desktop" 预设，可直接复现：

```bash
# 1. 命令行导出（preset 名必须与 export_presets.cfg 一致）
E:/Programz/Godot/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe \
  --headless --path . --export-release "Windows Desktop" build/windows/Backrooms.exe

# 产物：Backrooms.exe（109MB，mono 模板）+ Backrooms.pck（约 268MB，共 377MB；
# 2026-10-27 实测。贴图 2048→1024 与资源清理后，从此前的 889MB 降下来）

# 2. 冒烟
Backrooms.exe --headless --quit-after 1800       # ~30s 自退，应退出码 0、无 SCRIPT ERROR
Backrooms.exe                                     # 真实窗口跑 30s 以上，确认主菜单渲染

# 3. 若需要把日志写到指定位置（导出包在开了受控文件夹访问的机器上写 user:// 会被拦）
Backrooms.exe --log-file D:/somewhere/godot.log
```

## 发布前注意

- **包体**：当前 377MB（2026-10-27 导出实测），PBR 贴图已降至 1024、未引用资源已清理。
  如再增资源，用 tools/audit_models.gd 盘点，见 docs/RELEASE_CHECKLIST.md。
- **代码签名**：预设里 codesign/enable=false。商用分发建议签名，避免 SmartScreen / 杀软误报。
- **导出路径**：预设写的是 build/windows/Backrooms.exe；build/ 已在 exclude_filter 里，不会打进 pck。
- **模板版本**：必须用 4.7.2 对应模板（版本不一致会启动失败或渲染异常）。
