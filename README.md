# Backrooms

**当前主工程：[game-godot/](game-godot)——Godot 4 完整游戏《The Backrooms》**。
用 Godot 4.3+ 打开 `game-godot/project.godot`，F5 运行。玩法、层级、键位、联机说明见
[game-godot/README.md](game-godot/README.md)。

以切入、切出为主题：随机生成又随机消失的 z-fighting 明灭墙是主要交通工具；黑屏一下
换层，不玩密室逃脱那套。层级规则、实体与物品忠于英文 Backrooms Wiki（Wikidot）。
收录 0–11、37、94、Hub、Fun、! 共 17 个层级；含理智/生命/饱食/感染、合成系统
（杏仁水炸弹）、交易与冲压币、多操作系统电脑与手持设备（可在游戏里查 Wiki）、
中英双语、键位/亮度设置、难度与生存/创造/观察者模式、单机终端命令、直连式联机。

---

<details>
<summary>旧的浏览器原型（game/，Three.js，仅存档参考）</summary>

一个以第一人称探索、切入和切出为核心的浏览器游戏原型，用 Three.js 渲染场景。

```bash
cd game
npm ci
npm run dev
```

该原型有 17 个层级场景变体，但不含合成、联机、命令、操作系统仿真等系统；Godot 版
已在其调研基础上重写。逐层 Wiki 核对记录见 [game/WIKI_AUDIT.md](game/WIKI_AUDIT.md)。
</details>
