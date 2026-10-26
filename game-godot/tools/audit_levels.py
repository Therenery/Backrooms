import io, os, re
root = r"F:\Projectsz\THE BACKROOMS\项目\Backrooms-main\Backrooms-main\game-godot"
ldb = io.open(os.path.join(root, "scripts", "core", "levels_db.gd"), encoding="utf-8").read()
wdb = io.open(os.path.join(root, "scripts", "core", "wiki_db.gd"), encoding="utf-8").read()

body = ldb[ldb.find("const LEVELS := ["):]
chunks = re.split(r"(?m)^\t\{(?=\t|\n)", body)
levels = {}
for p in chunks:
    m = re.search(r'"id": "([A-Z0-9]+)", "num": "([^"]*)", "title_zh": "([^"]*)", "title_en": "([^"]*)"', p)
    if not m: continue
    lid = m.group(1)
    w = re.search(r'"wiki": "([^"]*)"', p)
    hidden = '"hidden": true' in p
    tos = re.findall(r'"to": "([^"]*)"', p)
    levels[lid] = {"num": m.group(2), "en": m.group(4), "wiki": w.group(1) if w else "", "hidden": hidden, "exits": tos}

pages = set(re.findall(r'^\t"([a-z0-9.-]+)": \{"cat": "level"', wdb, re.M))
print("levels:", len(levels), "| wiki level pages:", len(pages))
playable = {k: v for k, v in levels.items() if not v["hidden"]}
print("playable:", len(playable), "| hidden:", sorted(k for k, v in levels.items() if v["hidden"]))

print("\n[1] 缺 Wiki 页面")
miss = [(k, v["num"], v["en"]) for k, v in playable.items() if v["wiki"] == "" or v["wiki"] not in pages]
print("   ", miss if miss else "无")

print("\n[2] 出口指向不存在的层级")
bad = [(k, t) for k, v in levels.items() for t in v["exits"] if t not in ("ANY", "RANDOM", "DOORS") and t not in levels]
print("   ", bad if bad else "无")

print("\n[3] 可进入层有出口通向隐藏层")
ih = [(k, t) for k, v in playable.items() for t in v["exits"] if t in levels and levels[t]["hidden"]]
print("   ", ih if ih else "无")

print("\n[4] 从 L0 不可达的可进入层")
seen = {"L0"}; queue = ["L0"]
while queue:
    cur = queue.pop()
    for t in levels.get(cur, {}).get("exits", []):
        if t in ("ANY", "RANDOM", "DOORS"):
            for cand in playable:
                if cand not in seen: seen.add(cand); queue.append(cand)
            continue
        if t in levels and t not in seen and not levels[t]["hidden"]:
            seen.add(t); queue.append(t)
unreach = [(k, levels[k]["en"]) for k in playable if k not in seen]
print("   ", unreach if unreach else "无")

print("\n[5] 有页面但没有任何层级引用")
used = {v["wiki"] for v in levels.values() if v["wiki"]}
print("   ", sorted(pages - used) if (pages - used) else "无")