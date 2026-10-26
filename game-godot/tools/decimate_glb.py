"""把面数过高的 glb 减面 + 贴图降到 1K，输出 Godot 可用的 glb。

背景：用户提供的模型面数很高，直接进游戏会拖垮帧率：
    hazmat_guy（玩家）  960,000 三角面
    hotel_hall（大厅） 1,840,711 三角面
    ford_kuga（车）     157,434 三角面
本脚本用 Blender 的 Decimate 修改器把它们压到目标面数，并把贴图缩到 1K、
以 JPEG 重嵌，让文件能进版本库。

用法（由 tools/decimate_user_models.ps1 调用）：
    blender --background --factory-startup --python decimate_glb.py -- <in.glb> <out.glb> <ratio|faces> <texdir> <maxtex>
"""

import sys
import os

import bpy
from mathutils import Vector


def _argv() -> list:
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1:]
    return []


def _clear() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _tri_count(obj) -> int:
    me = obj.data
    me.calc_loop_triangles()
    return len(me.loop_triangles)


def _num(s, default: float) -> float:
    """宽容地把参数转成数字。

    坑：**PowerShell 调原生 exe 时会把空字符串参数丢掉**。
    例如 `-- a.glb b.glb 0.02 "" 1024 20.0` 传进来会变成
    `[a.glb, b.glb, 0.02, 1024, 20.0]`（texdir 没了），于是 maxtex 收到 "20.0"，
    `int("20.0")` 直接 ValueError。这里用 float 兜一层，避免整次任务白跑。
    """
    try:
        return float(s)
    except (TypeError, ValueError):
        return default


def main() -> int:
    args = _argv()
    if len(args) < 3:
        print("[err] 参数不足：<in.glb> <out.glb> <ratio> [texdir] [maxtex] [target_size]")
        return 1
    src, dst = args[0], args[1]
    ratio = _num(args[2], 0.1)
    tex_dir = args[3] if len(args) > 3 else ""
    max_tex = int(_num(args[4], 1024)) if len(args) > 4 else 1024
    # 目标尺寸（米）。>0 时把模型**归一化**：最大边缩放成这个值，并居中到原点。
    # 为什么需要：源模型可能是几万个对象拼的（rec_room 有 45214 个），
    # 合并后包围盒会被某个带极端变换的对象污染 —— 实测测出 438,711,296 米这种
    # 垃圾值，直接摆进关卡就是不可用。
    target_size = _num(args[5], 0.0) if len(args) > 5 else 0.0
    print(f"[arg] ratio={ratio} maxtex={max_tex} target={target_size} texdir='{tex_dir}'")

    _clear()
    bpy.ops.import_scene.gltf(filepath=src)

    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        print("[err] 没导入到网格")
        return 1

    before = sum(_tri_count(o) for o in meshes)
    print(f"[in]  网格 {len(meshes)} 个，三角面 {before}")

    # ---- 关键：先把所有网格合并成一个 ----
    #
    # 有些模型（比如 rec_room）是**几万个独立小对象**拼的。如果给每个对象单独加
    # Decimate 修改器，就是几万次 modifier_apply —— 实测 49 分钟 CPU 还卡在导入阶段。
    # 合并成 1 个对象后只需减面 1 次，快几个数量级。
    if len(meshes) > 8:
        print(f"[join] 网格太多（{len(meshes)}），先合并成一个再减面")
        bpy.ops.object.select_all(action="DESELECT")
        for o in meshes:
            o.select_set(True)
        bpy.context.view_layer.objects.active = meshes[0]
        bpy.ops.object.join()
        meshes = [o for o in bpy.data.objects if o.type == "MESH"]
        print(f"[join] 合并后剩 {len(meshes)} 个对象")

    # 逐网格减面
    for o in meshes:
        t = _tri_count(o)
        if t < 200:
            continue
        bpy.context.view_layer.objects.active = o
        mod = o.modifiers.new(name="Decimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = max(0.01, min(1.0, ratio))
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)

    after = sum(_tri_count(o) for o in bpy.data.objects if o.type == "MESH")
    print(f"[dec] 三角面 {after}（{after / max(1, before) * 100:.1f}%）")

    # ---- 归一化：把最大边缩放到 target_size，并居中到原点 ----
    if target_size > 0.0 and meshes:
        obj = meshes[0]
        # 先把变换烘焙进网格，再加权计算世界包围盒
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        bb = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
        mn = Vector((min(v.x for v in bb), min(v.y for v in bb), min(v.z for v in bb)))
        mx = Vector((max(v.x for v in bb), max(v.y for v in bb), max(v.z for v in bb)))
        dim = mx - mn
        biggest = max(dim.x, dim.y, dim.z)
        print(f"[norm] 归一化前包围盒 = {dim.x:.1f} x {dim.y:.1f} x {dim.z:.1f} 米（最大边 {biggest:.1f}）")
        if biggest > 1e-6:
            k = target_size / biggest
            obj.scale = Vector((k, k, k))
            # 居中：把包围盒中心挪到原点
            ctr = (mn + mx) * 0.5
            obj.location = Vector((-ctr.x * k, -ctr.y * k, -ctr.z * k))
            bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
            bb2 = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
            d2 = Vector((max(v.x for v in bb2) - min(v.x for v in bb2),
                         max(v.y for v in bb2) - min(v.y for v in bb2),
                         max(v.z for v in bb2) - min(v.z for v in bb2)))
            print(f"[norm] 归一化后 = {d2.x:.2f} x {d2.y:.2f} x {d2.z:.2f} 米")

    # 贴图降分辨率（控制文件大小）
    if max_tex > 0:
        n = 0
        for img in bpy.data.images:
            w, h = img.size
            if w > max_tex or h > max_tex:
                sc = max_tex / float(max(w, h))
                img.scale(max(1, int(w * sc)), max(1, int(h * sc)))
                n += 1
        print(f"[tex] 缩放了 {n} 张图（上限 {max_tex}）")

    os.makedirs(os.path.dirname(dst), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=dst,
        export_format="GLB",
        export_apply=True,
        export_materials="EXPORT",
        export_animations=False,
        export_image_format="JPEG",
        export_jpeg_quality=80,
    )
    print(f"[out] {dst}  {os.path.getsize(dst) / 1048576:.1f} MB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
