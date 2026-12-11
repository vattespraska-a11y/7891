#!/usr/bin/env python3
"""
Blender 4.2 headless builder:
1) Ensures G:\\ai\\3d模型\\Meshy_AI_Anxious_Adventurer_Pa_1128200207_texture.glb -> assets/models/landmarks/adventurer_statue.glb
2) Normalizes & sets realistic matte/satin roughness on huanghelou_tower.glb
3) Upgrades all CC0 nature & village GLBs in assets/models/nature/ with real Poly Haven
   CC0 PBR textures (bark, cliff stone, weathered planks) and clean box UVs.
"""

import os
import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = r"G:\反重力\ai软件\3d_raw"
RAW_PBR = os.path.join(RAW, "pbr_textures")
MESHY_SRC = r"G:\ai\3d模型\Meshy_AI_Anxious_Adventurer_Pa_1128200207_texture.glb"

OUT_BUILDINGS = os.path.join(ROOT, "assets", "models", "buildings")
OUT_LANDMARKS = os.path.join(ROOT, "assets", "models", "landmarks")
OUT_NATURE = os.path.join(ROOT, "assets", "models", "nature")
for d in (OUT_BUILDINGS, OUT_LANDMARKS, OUT_NATURE):
    os.makedirs(d, exist_ok=True)


def _find_tex(asset_id, kind):
    d = os.path.join(RAW_PBR, asset_id)
    for ext in ("jpg", "png"):
        p = os.path.join(d, f"{kind}.{ext}")
        if os.path.exists(p):
            return p
    return None


def resize_images(max_dim=512):
    for img in bpy.data.images:
        if img.size[0] > 0 and img.size[1] > 0:
            w, h = img.size[0], img.size[1]
            if max(w, h) > max_dim:
                sc = max_dim / max(w, h)
                img.scale(max(64, int(w * sc)), max(64, int(h * sc)))
            img.pack()


def apply_pbr_to_mat(mat, asset_id, tint=(1.0, 1.0, 1.0, 1.0), tint_fac=0.35, rough_bias=0.05):
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    diff_p = _find_tex(asset_id, "diff")
    nor_p = _find_tex(asset_id, "nor_gl")
    rough_p = _find_tex(asset_id, "rough")

    if diff_p:
        td = nt.nodes.new("ShaderNodeTexImage")
        img_d = bpy.data.images.load(diff_p, check_existing=True)
        img_d.colorspace_settings.name = "sRGB"
        if max(img_d.size) > 512:
            img_d.scale(512, 512)
        img_d.pack()
        td.image = img_d
        if tint_fac > 0.001:
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = tint_fac
            mix.inputs["B"].default_value = tint
            nt.links.new(td.outputs["Color"], mix.inputs["A"])
            nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
        else:
            nt.links.new(td.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = tint

    if nor_p:
        tn = nt.nodes.new("ShaderNodeTexImage")
        img_n = bpy.data.images.load(nor_p, check_existing=True)
        img_n.colorspace_settings.name = "Non-Color"
        if max(img_n.size) > 512:
            img_n.scale(512, 512)
        img_n.pack()
        tn.image = img_n
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = 0.85
        nt.links.new(tn.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    if rough_p:
        tr = nt.nodes.new("ShaderNodeTexImage")
        img_r = bpy.data.images.load(rough_p, check_existing=True)
        img_r.colorspace_settings.name = "Non-Color"
        if max(img_r.size) > 512:
            img_r.scale(512, 512)
        img_r.pack()
        tr.image = img_r
        add = nt.nodes.new("ShaderNodeMath")
        add.operation = "ADD"
        add.use_clamp = True
        add.inputs[1].default_value = rough_bias
        nt.links.new(tr.outputs["Color"], add.inputs[0])
        nt.links.new(add.outputs["Value"], bsdf.inputs["Roughness"])
    else:
        bsdf.inputs["Roughness"].default_value = 0.86


def process_sculpted_glb(src_path, dst_path, target_tris=18000, target_height=None, target_width=None, tex_size=1024, force_rough=None):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src_path)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    if not meshes:
        raise RuntimeError("No meshes in " + src_path)

    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.active_object
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    polys = len(obj.data.polygons)
    if polys > target_tris:
        mod = obj.modifiers.new("Decimate", "DECIMATE")
        mod.ratio = max(0.005, float(target_tris) / float(polys))
        bpy.ops.object.modifier_apply(modifier="Decimate")

    pts = [v.co for v in obj.data.vertices]
    min_x = min(p.x for p in pts); max_x = max(p.x for p in pts)
    min_y = min(p.y for p in pts); max_y = max(p.y for p in pts)
    min_z = min(p.z for p in pts); max_z = max(p.z for p in pts)
    cx = (min_x + max_x) * 0.5
    cy = (min_y + max_y) * 0.5
    for v in obj.data.vertices:
        v.co.x -= cx
        v.co.y -= cy
        v.co.z -= min_z
    obj.data.update()

    w = max_x - min_x
    d = max_y - min_y
    h = max_z - min_z
    sc = 1.0
    if target_height is not None and h > 1e-4:
        sc = target_height / h
    elif target_width is not None and max(w, d) > 1e-4:
        sc = target_width / max(w, d)
    if abs(sc - 1.0) > 1e-4:
        obj.scale = (sc, sc, sc)
        bpy.ops.object.transform_apply(scale=True)

    if force_rough is not None:
        for m in obj.data.materials:
            if m and m.use_nodes:
                bsdf = m.node_tree.nodes.get("Principled BSDF")
                if bsdf:
                    inp = bsdf.inputs["Roughness"]
                    for lk in list(inp.links):
                        m.node_tree.links.remove(lk)
                    inp.default_value = force_rough

    resize_images(tex_size)
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    bpy.ops.export_scene.gltf(
        filepath=dst_path,
        export_format="GLB",
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_image_quality=84,
        export_apply=True,
    )
    print(f"WORLD_GLB {os.path.basename(dst_path)} | polys={len(obj.data.polygons)} | size={os.path.getsize(dst_path)//1024} KB")


def upgrade_nature_glb(src_path, dst_path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src_path)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    if not meshes:
        return

    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.active_object
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # Generate clean cube-projected UVs scaled in real-world units if none or untextured
    if len(obj.data.uv_layers) == 0:
        obj.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.cube_project(cube_size=1.8)
    bpy.ops.object.mode_set(mode="OBJECT")

    fn = os.path.basename(src_path).lower()
    for m in obj.data.materials:
        if not m:
            continue
        mn = m.name.lower()
        if "wood" in mn or "bark" in mn or "trunk" in mn:
            if "cart" in fn or "barrel" in fn or "market" in fn or "well" in fn:
                asset = "dark_planks" if "dark" in mn else "brown_planks_04"
                apply_pbr_to_mat(m, asset, tint=(0.82, 0.72, 0.62, 1.0), tint_fac=0.35, rough_bias=0.05)
            else:
                apply_pbr_to_mat(m, "chinese_cedar_bark", tint=(0.76, 0.68, 0.60, 1.0), tint_fac=0.38, rough_bias=0.08)
        elif "stone" in mn or "rock" in mn or "grey" in mn:
            if "rock" in fn:
                # Mossy granite rock surface
                apply_pbr_to_mat(m, "cliff_side", tint=(0.76, 0.80, 0.72, 1.0), tint_fac=0.45, rough_bias=0.08)
            else:
                apply_pbr_to_mat(m, "castle_wall_slates", tint=(0.86, 0.85, 0.82, 1.0), tint_fac=0.25, rough_bias=0.06)
        elif "moss" in mn or "green" in mn or "leaf" in mn or "leaves" in mn:
            # Realistic textured botanical foliage (soft natural pine/willow greens via cliff/bark micro-detail)
            is_dark = "dark" in mn or "pine" in fn
            tint = (0.20, 0.30, 0.16, 1.0) if is_dark else (0.28, 0.38, 0.21, 1.0)
            if "bamboo" in fn:
                tint = (0.34, 0.44, 0.22, 1.0) if not is_dark else (0.24, 0.35, 0.17, 1.0)
            apply_pbr_to_mat(m, "chinese_cedar_bark", tint=tint, tint_fac=0.88, rough_bias=0.14)
        elif "roof" in mn:
            apply_pbr_to_mat(m, "grey_roof_tiles", tint=(0.68, 0.68, 0.70, 1.0), tint_fac=0.5, rough_bias=0.04)
        elif "beige" in mn or "cloth" in mn:
            apply_pbr_to_mat(m, "beige_wall_002", tint=(0.84, 0.78, 0.66, 1.0), tint_fac=0.45, rough_bias=0.08)
        elif "red" in mn:
            apply_pbr_to_mat(m, "dark_planks", tint=(0.50, 0.16, 0.13, 1.0), tint_fac=0.80, rough_bias=0.0)
        else:
            apply_pbr_to_mat(m, "cliff_side", tint=(0.76, 0.74, 0.70, 1.0), tint_fac=0.35, rough_bias=0.06)

    bpy.ops.outliner.orphans_purge(do_recursive=True)
    bpy.ops.export_scene.gltf(
        filepath=dst_path,
        export_format="GLB",
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_image_quality=80,
        export_apply=True,
    )
    print(f"NATURE_PBR {os.path.basename(dst_path)} | polys={len(obj.data.polygons)} | size={os.path.getsize(dst_path)//1024} KB")


def main():
    statue_dst = os.path.join(OUT_LANDMARKS, "adventurer_statue.glb")
    if os.path.exists(MESHY_SRC) and (not os.path.exists(statue_dst) or os.path.getsize(statue_dst) < 500_000):
        process_sculpted_glb(
            MESHY_SRC,
            statue_dst,
            target_tris=24000,
            target_height=2.6,
            tex_size=1024,
        )

    # Realistic distant northern cliff landmark tower (with softened matte roughness)
    hl_src = os.path.join(RAW, "arch/huanghelou.glb")
    if os.path.exists(hl_src):
        process_sculpted_glb(
            hl_src,
            os.path.join(OUT_BUILDINGS, "huanghelou_tower.glb"),
            target_tris=20000,
            target_height=14.5,
            tex_size=512,
            force_rough=0.84,
        )

    nature_src = os.path.join(RAW, "nature")
    for fn in sorted(os.listdir(nature_src)):
        if fn.endswith(".glb"):
            upgrade_nature_glb(os.path.join(nature_src, fn), os.path.join(OUT_NATURE, fn))


if __name__ == "__main__":
    main()
