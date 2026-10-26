# 字体与字形覆盖

UI 默认字体是子集化的 Noto Sans SC（OFL），只保留游戏实际用到的字形；
符号（箭头、齿轮、电源、文件夹等）由两个更小的 OFL 字体兜底。

| 文件 | 用途 | 来源 |
| --- | --- | --- |
| `assets/fonts/NotoSansSC-Regular.otf` | UI 正文（zh/en） | Noto Sans SC，OFL 1.1 |
| `assets/fonts/NotoSansSC-Bold.otf` | 菜单粗体 | Noto Sans SC，OFL 1.1 |
| `assets/fonts/NotoSansSymbols2-Subset.ttf` | 符号兜底 | Noto Sans Symbols 2，OFL 1.1 |
| `assets/fonts/NotoEmoji-Subset.ttf` | emoji 兜底（单色轮廓） | Noto Emoji，OFL 1.1 |
| `assets/fonts/ui_font.tres` | 主题默认字体 = 正文 + 两级 fallback | 本仓库生成 |

许可证原文在 `assets/fonts/licenses/`。

## 重新子集化

依赖 `fonttools`（提供 `pyftsubset`）：

```bash
python -m pip install fonttools
python tools/fonts/subset_fonts.py --source-dir <完整 Noto Sans SC 目录>
python tools/fonts/verify_fonts.py
```

`--source-dir` 需包含完整版 `NotoSansSC-Regular.otf` 与
`NotoSansSC-Bold.otf`。完整字体不入库（单字重约 16 MB），可从
Google Fonts / notofonts 获取；本机备份是
`F:/__AI__/_shared/NotoSansSC-*.otf.bak`，复制并去掉 `.bak` 后缀后
即可直接作为 `--source-dir`。

脚本的取字规则：

1. 读取当前已发布字体的 cmap，保留全部现有 2181 个字符，保证不会把
   已经在用的字删掉；
2. 加上 `EXTRA_CHARS`（新增文案与界面符号）；
3. 用 `pyftsubset --unicodes=...` 重新生成，输出仍为 2183 个 CJK 字符。

Noto Sans SC 本身不含图形符号与 emoji，所以符号由脚本从
Noto Sans Symbols 2 与 Noto Emoji 各取一份子集（源文件首次运行会下载到
`tools/fonts/.cache/`，该目录不入库），再通过 `ui_font.tres` 的
`fallbacks` 挂在默认字体后面。

## 当前补齐的字符

- CJK：`厉` `顾`
- 符号/emoji：`ℹ` `⌨` `⏳` `⏻` `▸` `►` `◄` `◈` `⚙` `✕` `✖` `⬤`
  `📁` `📄` `📖` `📚` `📝` `📶` `🔦` `🌊` `👣` `🎞`

`verify_fonts.py` 会分别检查 CJK 字体与两个 fallback 的 cmap；任何一项
缺字都会以非零退出码失败。
