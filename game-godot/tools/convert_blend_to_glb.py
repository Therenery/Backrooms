# Blender 批量转换脚本：把 .blend 另存为 .glb（Godot 直接可用）。
#
# 用法：
#   blender --background --factory-startup --python convert_blend_to_glb.py -- \
#       <in.blend> <out.glb> [<textures_dir>]
#
# 为什么需要 textures_dir：Poly Haven 的 .blend.zip 里，贴图是**外挂**在同级
# textures/ 目录的。不解出来、不重映射路径，Blender 找不到图，
# 导出的 glb 会只有几何没有贴图（日志里是 "has no size and cannot be exported"）。
# 另外导出前必须把图片**打包**进 .blend，否则 glTF 导出器拿不到图数据。
import sys
import os
import bpy


def remap_images(tex_dir: str) -> int:
    """把 .blend 里的图片路径重映射到解出来的 textures 目录。"""
    if not tex_dir or not os.path.isdir(tex_dir):
        return 0
    # 建一个"文件名(小写) -> 完整路径"的索引
    index = {}
    for root, _dirs, files in os.walk(tex_dir):
        for f in files:
            index[f.lower()] = os.path.join(root, f)
    fixed = 0
    for img in bpy.data.images:
        if img.name in ("Render Result", "Viewer Node"):
            continue
        base = os.path.basename(img.filepath) if img.filepath else img.name
        cand = index.get(base.lower())
        if cand is None:
            # 名字可能带扩展差异，再按去扩展名匹配一次
            stem = os.path.splitext(base)[0].lower()
            for k, v in index.items():
                if os.path.splitext(k)[0].lower() == stem:
                    cand = v
                    break
        if cand:
            try:
                img.filepath = cand
                img.source = "FILE"
                img.reload()
                fixed += 1
            except Exception as e:
                print("WARN: 重映射失败 %s: %s" % (base, e))
    return fixed


def downscale_images(max_size: int) -> int:
    """把过大的贴图缩到 max_size。4K 贴图内嵌进 glb 会让单文件到 250MB，
    26 个模型就是 6GB+ —— 所以默认降到 2K。"""
    if max_size <= 0:
        return 0
    n = 0
    for img in bpy.data.images:
        if img.name in ("Render Result", "Viewer Node"):
            continue
        try:
            w, h = img.size
        except Exception:
            continue
        if w <= 0 or h <= 0:
            continue
        if max(w, h) <= max_size:
            continue
        scale = float(max_size) / float(max(w, h))
        nw = max(1, int(w * scale))
        nh = max(1, int(h * scale))
        try:
            img.scale(nw, nh)
            n += 1
        except Exception as e:
            print("WARN: 缩放失败 %s: %s" % (img.name, e))
    return n


def main() -> int:
    argv = sys.argv
    if "--" not in argv:
        print("ERROR: 需要参数：-- <in.blend> <out.glb> [textures_dir] [max_tex]")
        return 2
    rest = argv[argv.index("--") + 1:]
    if len(rest) < 2:
        print("ERROR: 需要 <in.blend> <out.glb> [textures_dir] [max_tex]")
        return 2
    src, dst = rest[0], rest[1]
    tex_dir = rest[2] if len(rest) > 2 else ""
    max_tex = int(rest[3]) if len(rest) > 3 else 1024
    if not os.path.isfile(src):
        print("ERROR: 找不到输入文件:", src)
        return 2

    bpy.ops.wm.open_mainfile(filepath=src)

    n_fixed = remap_images(tex_dir)
    print("INFO: 重映射贴图 %d 张" % n_fixed)

    n_scaled = downscale_images(max_tex)
    print("INFO: 缩放贴图 %d 张（上限 %d）" % (n_scaled, max_tex))

    # 打包：不打包的话 glTF 导出器读不到贴图数据
    try:
        bpy.ops.file.pack_all()
        print("INFO: 已打包贴图")
    except Exception as e:
        print("WARN: pack_all 失败: %s" % e)

    os.makedirs(os.path.dirname(dst), exist_ok=True)

    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    tris = 0
    for o in objs:
        try:
            tris += len(o.data.loop_triangles)
        except Exception:
            pass
    print("INFO: 网格 %d 个，三角面 %d，贴图 %d 张" % (len(objs), tris, len(bpy.data.images)))

    # 导出 glb。注意：Blender 的 Python 导出入口是 bpy.ops.export_scene.gltf
    # （历史上曾出现过 bpy.ops.wm.gltf_export，但 5.x 仍是前者）。
    # 两个都试一下，把关键参数都传上。
    common = dict(
        filepath=dst,
        export_format="GLB",
        export_apply=True,
        export_yup=True,
    )
    exported = False
    for op_name, op in (("export_scene.gltf", getattr(bpy.ops.export_scene, "gltf", None)),
                        ("wm.gltf_export", getattr(bpy.ops.wm, "gltf_export", None))):
        if op is None:
            continue
        try:
            kw = dict(common)
            kw["export_image_format"] = "JPEG"
            kw["export_jpeg_quality"] = 88
            op(**kw)
            exported = True
            print("INFO: 用 %s 导出成功" % op_name)
            break
        except TypeError:
            # 参数名不认，退回只传通用参数
            try:
                op(**common)
                exported = True
                print("INFO: 用 %s 导出成功（未指定贴图格式）" % op_name)
                break
            except Exception as e:
                print("WARN: %s 失败: %s" % (op_name, e))
        except Exception as e:
            print("WARN: %s 失败: %s" % (op_name, e))
    if not exported:
        print("ERROR: 所有导出方式都失败")
        return 1

    if os.path.isfile(dst):
        print("OK: %s -> %s (%d bytes)" % (src, dst, os.path.getsize(dst)))
        return 0
    print("ERROR: 导出后找不到文件")
    return 1


if __name__ == "__main__":
    sys.exit(main())
