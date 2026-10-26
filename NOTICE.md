# NOTICE — 内容授权与来源声明

本文件说明本项目**哪些部分来自第三方、适用什么许可**。商业发行前必须读。

## 1. 设定文本：改编自 The Backrooms Wiki（CC BY-SA 3.0）

- 来源：https://backrooms-wiki.wikidot.com/
- 授权：**Creative Commons Attribution-ShareAlike 3.0 Unported（CC BY-SA 3.0）**
  （依据：该站 `criticism-policy` 页面明确写出 `CC BY-SA-3.0` / `Creative Commons Attribution-ShareAlike 3.0 License`）
- 涉及范围：游戏内资料库（`scripts/core/wiki_db.gd`）里的层级、实体、物品、组织条目；
  以及各层级的环境设定（`scripts/core/levels_db.gd` 里的描述与生成参数所依据的设定）。

### 这意味着什么

1. **可以商用**。CC BY-SA 不禁止商业使用。
2. **必须署名**：要标明原作者（wiki 上每页的作者），并给出原页链接和许可链接。
3. **必须相同方式共享**：改编后的**文本**必须以 CC BY-SA 3.0（或兼容许可）发布。
   实践上通常这样切分：
   - 引擎代码、美术、音频、关卡几何 → 自有版权，闭源；
   - 由 wiki 文本改编而来的**文字内容** → 单独放在可读的数据文件里，标注 CC BY-SA 3.0。
   本项目已按此切分：设定文本集中在 `scripts/core/wiki_db.gd` 与 `scripts/core/levels_db.gd` 的文本字段，
   二者可单独抽出按 CC BY-SA 3.0 发布。
4. **图片不可复用**：wiki 页面上的配图是各上传者的版权，许可各不相同（见该站 `image-use-policy`）。
   **本项目没有使用任何 wiki 上的图片**，所有贴图为 CC0（见 `CREDITS.md`）或程序化生成。

### 需要人工确认的事

- 正式发行前，把 `wiki_db.gd` 里每个条目对应的原页作者列出来（每页底部的作者栏），
  汇总成 `ATTRIBUTION.md`，随游戏一起分发。
- 若希望整套内容闭源，唯一干净的做法是**重写文本**（不构成演绎），
  或者直接联系 wiki 管理组取得单独授权。

## 2. 素材：CC0 为主

贴图、模型、音频的具体来源与许可见 `CREDITS.md`。当前以 Poly Haven（CC0）、Kenney（CC0）为主，
这两类不需要署名、允许再分发。

## 3. 字体

- Noto Sans SC — SIL Open Font License 1.1（子集化后随包，正文/菜单）
- Noto Sans Symbols 2 — SIL Open Font License 1.1（子集化后随包，符号兜底）
- Noto Emoji — SIL Open Font License 1.1（子集化后随包，单色 emoji 兜底）
- Big Shoulders Display — SIL Open Font License 1.1（可商用、可嵌入）
- JetBrains Mono — SIL Open Font License 1.1（可商用、可嵌入）

OFL 要求：不得单独售卖字体文件本身；嵌入游戏无额外义务，但建议在致谢里列出。
许可证原文见 `assets/fonts/licenses/`，字形覆盖与子集化流程见 `docs/FONTS.md`。

## 4. 名称

"The Backrooms" 是这一题材的通用称呼，源自 2019 年的 4chan 帖文，未注册商标。
但 Steam 上同类作品很多，**商店页需要做区分**，不要用与现有作品近似的名称与图标。
