#!/usr/bin/env python3
"""
Blender 5.3.0 headless builder: generates 6 detailed realistic PBR wuxia props
into assets/models/props/ for hidden encounters & treasure chests:
  - prop_herb_cluster.glb   (药苗石簇)
  - prop_relic_chest.glb    (古风宝箱, ChestBase + ChestLid hinged at back)
  - prop_ancient_stele.glb  (螭首古石碑)
  - prop_sword_stone.glb    (青岩镇剑石 —— 中式直身双刃汉剑)
  - prop_ore_cairn.glb      (玄铁矿簇/古铜炉)
  - prop_scroll_bundle.glb  (残卷竹简木桩)
"""

import hashlib
import math
import os
import random
import bpy
import bmesh
import mathutils
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_PBR = r"G:\反重力\ai软件\3d_raw\pbr_textures"
OUT_PROPS = os.path.join(ROOT, "assets", "models", "props")
os.makedirs(OUT_PROPS, exist_ok=True)


def _find_tex(asset_id, kind):
    d = os.path.join(RAW_PBR, asset_id)
    for ext in ("jpg", "png"):
        p = os.path.join(d, f"{kind}.{ext}")
        if os.path.exists(p):
            return p
    raise FileNotFoundError(f"Missing PBR texture {asset_id}/{kind}")


SCRATCH_TEX_CACHE = r"C:\Users\Administrator\.gemini\antigravity\brain\b5dc1bf1-20d9-4971-bf5a-8f437bdbbd5b\scratch\pbr_clean_cache"


def _load_img(path, non_color=False, max_dim=512):
    os.makedirs(SCRATCH_TEX_CACHE, exist_ok=True)
    key = hashlib.md5(f"{os.path.abspath(path)}:{max_dim}".encode("utf-8")).hexdigest()[:16]
    clean_path = os.path.join(SCRATCH_TEX_CACHE, f"{key}.jpg")
    if not os.path.exists(clean_path):
        with Image.open(path) as im:
            im_rgb = im.convert("RGB")
            w, h = im_rgb.size
            if w > max_dim or h > max_dim:
                sc = max_dim / float(max(w, h))
                im_rgb = im_rgb.resize((max(64, int(w * sc)), max(64, int(h * sc))), Image.Resampling.LANCZOS)
            im_rgb.save(clean_path, format="JPEG", quality=88, subsampling="4:2:0")
    img = bpy.data.images.load(clean_path, check_existing=True)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    if not img.packed_file:
        img.pack()
    return img


def make_pbr_mat(name, asset_id, tint=(1.0, 1.0, 1.0, 1.0), tint_fac=0.0, metallic=0.0, rough_bias=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = metallic
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    td = nt.nodes.new("ShaderNodeTexImage")
    td.image = _load_img(_find_tex(asset_id, "diff"), non_color=False)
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

    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = _load_img(_find_tex(asset_id, "nor_gl"), non_color=True)
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = 0.95
    nt.links.new(tn.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    tr = nt.nodes.new("ShaderNodeTexImage")
    tr.image = _load_img(_find_tex(asset_id, "rough"), non_color=True)
    if abs(rough_bias) > 0.001:
        add = nt.nodes.new("ShaderNodeMath")
        add.operation = "ADD"
        add.use_clamp = True
        add.inputs[1].default_value = rough_bias
        nt.links.new(tr.outputs["Color"], add.inputs[0])
        nt.links.new(add.outputs["Value"], bsdf.inputs["Roughness"])
    else:
        nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    return mat


def make_organic_mat(name, base_col, roughness=0.72, metallic=0.0, emission=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = base_col
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = emission[0]
        bsdf.inputs["Emission Strength"].default_value = emission[1]
    return mat


def box_uv(bm, uv_layer, faces, scale=1.2):
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    for f in faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            p = loop.vert.co
            if az >= ax and az >= ay:
                loop[uv_layer].uv = (p.x * scale, p.y * scale)
            elif ax >= ay:
                loop[uv_layer].uv = (p.y * scale, p.z * scale)
            else:
                loop[uv_layer].uv = (p.x * scale, p.z * scale)


def craggy_boulder(bm, uv_layer, mat_idx, center, scale, seed=7):
    rng = random.Random(seed)
    ret = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=0.45)
    verts = ret["verts"]
    for v in verts:
        n = 0.80 + 0.36 * (0.5 + 0.5 * math.sin(v.co.x * 7.1 + seed) * math.cos(v.co.y * 5.9 - seed) + rng.uniform(-0.18, 0.18))
        if v.co.z < 0.0:
            v.co.z *= 0.45
        v.co.x = center[0] + v.co.x * scale[0] * n
        v.co.y = center[1] + v.co.y * scale[1] * n
        v.co.z = center[2] + v.co.z * scale[2] * n
    faces = list({f for v in verts for f in v.link_faces})
    for f in faces:
        f.material_index = mat_idx
        f.smooth = False
    box_uv(bm, uv_layer, faces, scale=1.1)
    return faces


def add_box(bm, uv_layer, mat_idx, center, size, rot_deg=(0, 0, 0), bevel=0.0):
    mat = (
        mathutils.Matrix.Translation(center)
        @ mathutils.Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
        @ mathutils.Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    faces = list({f for v in ret["verts"] for f in v.link_faces})
    if bevel > 0.001:
        edges = list({e for f in faces for e in f.edges})
        res = bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=1, affect="EDGES")
        bverts = [v for v in res.get("verts", []) if v.is_valid]
        faces = list({f for v in bverts for f in v.link_faces if f.is_valid} | {f for f in res.get("faces", []) if f.is_valid})
    bm.normal_update()
    for f in faces:
        f.material_index = mat_idx
    box_uv(bm, uv_layer, faces, scale=1.4)
    return faces


def add_cyl(bm, uv_layer, mat_idx, center, r1, r2, depth, segs=12, rot_deg=(0, 0, 0), smooth=True):
    mat = (
        mathutils.Matrix.Translation(center)
        @ mathutils.Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
    )
    ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=depth, matrix=mat)
    faces = list({f for v in ret["verts"] for f in v.link_faces})
    for f in faces:
        f.material_index = mat_idx
        f.smooth = smooth
    box_uv(bm, uv_layer, faces, scale=1.4)
    return faces


def export_prop(filename, zero_z=True):
    for m in list(bpy.data.materials):
        if m.users == 0:
            bpy.data.materials.remove(m)
    for im in list(bpy.data.images):
        if im.users == 0:
            bpy.data.images.remove(im)
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    if zero_z:
        all_z = [v.co.z for o in bpy.data.objects if o.type == "MESH" for v in o.data.vertices]
        mz = min(all_z)
        if abs(mz) > 1e-4:
            for o in bpy.data.objects:
                if o.type == "MESH":
                    for v in o.data.vertices:
                        v.co.z -= mz
                    o.data.update()
    out_path = os.path.join(OUT_PROPS, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_image_quality=82,
        export_apply=False,
    )
    polys = sum(len(o.data.polygons) for o in bpy.data.objects if o.type == "MESH")
    print(f"PROP {filename} | polys={polys} | {os.path.getsize(out_path)//1024} KB")


def make_scene_obj(name, mats):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    for m in mats:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_herb_cluster():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_soil = make_pbr_mat("HerbSoil", "cliff_side", tint=(0.45, 0.38, 0.30, 1.0), tint_fac=0.7)
    m_leaf = make_organic_mat("HerbLeaf", (0.16, 0.36, 0.14, 1.0), roughness=0.64)
    m_stem = make_organic_mat("HerbStem", (0.28, 0.40, 0.18, 1.0), roughness=0.72)
    m_bud = make_organic_mat("HerbBud", (0.88, 0.86, 0.72, 1.0), roughness=0.50, emission=((0.85, 0.88, 0.72, 1.0), 0.28))
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    craggy_boulder(bm, uv, 0, (0.0, 0.0, 0.04), (0.72, 0.70, 0.26), seed=11)
    craggy_boulder(bm, uv, 0, (0.18, -0.12, 0.04), (0.28, 0.24, 0.20), seed=23)
    for i in range(13):
        ang = (i / 13.0) * math.tau + 0.18 * (i % 2)
        pitch = 26.0 + (i % 3) * 14.0
        length = 0.26 + (i % 3) * 0.06
        dx, dy = math.cos(ang), math.sin(ang)
        sx, sy = -dy, dx
        prev_l, prev_r = None, None
        leaf_faces = []
        for s in range(5):
            t = s / 4.0
            r = t * length
            arch_z = 0.06 + math.sin(t * 2.15) * (0.17 if pitch > 35 else 0.12) + t * 0.04
            w = 0.032 * math.sin(max(0.08, t * 0.92) * math.pi)
            if s == 4:
                tip = bm.verts.new((dx * r, dy * r, arch_z - 0.02))
                leaf_faces.append(bm.faces.new((prev_l, prev_r, tip)))
            else:
                vl = bm.verts.new((dx * r + sx * w, dy * r + sy * w, arch_z))
                vr = bm.verts.new((dx * r - sx * w, dy * r - sy * w, arch_z))
                if prev_l is not None:
                    leaf_faces.append(bm.faces.new((prev_l, prev_r, vr, vl)))
                prev_l, prev_r = vl, vr
        for f in leaf_faces:
            f.material_index = 1
            f.smooth = True
    for k in range(3):
        a = k * 2.1 + 0.4
        px, py = math.cos(a) * 0.05, math.sin(a) * 0.05
        h = 0.36 + k * 0.07
        add_cyl(bm, uv, 2, (px, py, 0.06 + h * 0.5), 0.009, 0.005, h, segs=6, rot_deg=(5 * (k - 1), 4, 0))
        ret = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.026, matrix=mathutils.Matrix.Translation((px, py, 0.06 + h)))
        for v in ret["verts"]:
            for f in v.link_faces:
                f.material_index = 3
                f.smooth = True
    obj = make_scene_obj("PropHerbCluster", [m_soil, m_leaf, m_stem, m_bud])
    bm.to_mesh(obj.data)
    bm.free()
    export_prop("prop_herb_cluster.glb")


def build_relic_chest():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_wood = make_pbr_mat("ChestWood", "dark_planks", tint=(0.68, 0.48, 0.38, 1.0), tint_fac=0.48)
    m_bronze = make_pbr_mat("ChestBronze", "green_metal_rust", tint=(0.82, 0.68, 0.42, 1.0), tint_fac=0.58, metallic=0.78, rough_bias=-0.12)

    bm_base = bmesh.new()
    uv_b = bm_base.loops.layers.uv.new("UVMap")
    add_box(bm_base, uv_b, 0, (0.0, 0.0, 0.17), (0.74, 0.46, 0.34), bevel=0.015)
    for sx in (-0.34, 0.34):
        add_box(bm_base, uv_b, 1, (sx, 0.0, 0.17), (0.065, 0.48, 0.355), bevel=0.005)
    for sx in (-0.375, 0.375):
        add_cyl(bm_base, uv_b, 1, (sx, 0.0, 0.22), 0.024, 0.024, 0.095, segs=8, rot_deg=(0, 90, 0))
    add_box(bm_base, uv_b, 1, (0.0, -0.235, 0.25), (0.15, 0.03, 0.14), bevel=0.005)
    add_box(bm_base, uv_b, 1, (0.0, 0.0, 0.34), (0.76, 0.48, 0.032), bevel=0.004)
    base_obj = make_scene_obj("ChestBase", [m_wood, m_bronze])
    bm_base.to_mesh(base_obj.data)
    bm_base.free()

    bm_lid = bmesh.new()
    uv_l = bm_lid.loops.layers.uv.new("UVMap")
    add_box(bm_lid, uv_l, 0, (0.0, -0.23, 0.05), (0.76, 0.48, 0.10), bevel=0.015)
    add_box(bm_lid, uv_l, 0, (0.0, -0.23, 0.108), (0.70, 0.37, 0.045), bevel=0.014)
    for sx in (-0.34, 0.0, 0.34):
        w = 0.065 if abs(sx) > 0.1 else 0.11
        add_box(bm_lid, uv_l, 1, (sx, -0.23, 0.06), (w, 0.49, 0.12), bevel=0.004)
    lid_obj = make_scene_obj("ChestLid", [m_wood, m_bronze])
    lid_obj.location = (0.0, 0.23, 0.34)
    bm_lid.to_mesh(lid_obj.data)
    bm_lid.free()
    export_prop("prop_relic_chest.glb", zero_z=False)


def build_ancient_stele():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_stone = make_pbr_mat("SteleStone", "castle_wall_slates", tint=(0.82, 0.80, 0.76, 1.0), tint_fac=0.35)
    m_rock = make_pbr_mat("SteleBase", "cliff_side", tint=(0.74, 0.76, 0.70, 1.0), tint_fac=0.38)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    craggy_boulder(bm, uv, 1, (0.0, 0.0, 0.14), (1.12, 0.90, 0.44), seed=31)
    # Stepped carved lotus plinth + beveled granite monolith + arched Chiwen cap
    add_box(bm, uv, 1, (0.0, 0.0, 0.24), (0.86, 0.42, 0.16), bevel=0.02)
    add_box(bm, uv, 0, (0.0, 0.0, 0.86), (0.68, 0.24, 1.24), bevel=0.028)
    add_cyl(bm, uv, 0, (0.0, 0.0, 1.48), 0.36, 0.22, 0.24, segs=8, rot_deg=(90, 0, 0), smooth=False)
    for sx in (-0.26, 0.26):
        add_box(bm, uv, 1, (sx, -0.11, 0.86), (0.06, 0.04, 0.96), bevel=0.006)
    obj = make_scene_obj("PropAncientStele", [m_stone, m_rock])
    bm.to_mesh(obj.data)
    bm.free()
    export_prop("prop_ancient_stele.glb")


def build_sword_stone():
    """Mossy rock boulder pierced by a straight double-edged Chinese Jian (直身汉剑)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_rock = make_pbr_mat("SwordBoulder", "cliff_side", tint=(0.74, 0.76, 0.72, 1.0), tint_fac=0.38)
    m_steel = make_pbr_mat("SwordSteel", "green_metal_rust", tint=(0.72, 0.76, 0.82, 1.0), tint_fac=0.60, metallic=0.88, rough_bias=-0.25)
    m_brass = make_pbr_mat("SwordBrass", "green_metal_rust", tint=(0.82, 0.66, 0.38, 1.0), tint_fac=0.62, metallic=0.82, rough_bias=-0.16)
    m_grip = make_pbr_mat("SwordGrip", "dark_planks")
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    craggy_boulder(bm, uv, 0, (0.0, 0.0, 0.24), (1.15, 0.98, 0.64), seed=43)
    craggy_boulder(bm, uv, 0, (0.30, 0.16, 0.12), (0.60, 0.50, 0.38), seed=47)
    # Straight faceted Chinese Jian planted diagonally
    tilt = (8.0, -13.0, 6.0)
    add_box(bm, uv, 1, (0.03, -0.02, 0.66), (0.062, 0.016, 0.76), rot_deg=tilt, bevel=0.004)
    # Brass wing-shaped Jian guard + octagonal pommel
    add_box(bm, uv, 2, (-0.05, -0.06, 0.98), (0.21, 0.060, 0.048), rot_deg=tilt, bevel=0.006)
    add_cyl(bm, uv, 3, (-0.08, -0.08, 1.11), 0.024, 0.020, 0.24, segs=8, rot_deg=tilt)
    add_cyl(bm, uv, 2, (-0.11, -0.095, 1.24), 0.036, 0.026, 0.055, segs=8, rot_deg=tilt)
    obj = make_scene_obj("PropSwordStone", [m_rock, m_steel, m_brass, m_grip])
    bm.to_mesh(obj.data)
    bm.free()
    export_prop("prop_sword_stone.glb")


def build_ore_cairn():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_rock = make_pbr_mat("CairnRock", "cliff_side", tint=(0.80, 0.78, 0.74, 1.0), tint_fac=0.35)
    m_bronze = make_pbr_mat("CairnBronze", "green_metal_rust", tint=(0.74, 0.64, 0.44, 1.0), tint_fac=0.58, metallic=0.75, rough_bias=-0.12)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    craggy_boulder(bm, uv, 0, (0.0, 0.0, 0.16), (0.98, 0.88, 0.48), seed=61)
    craggy_boulder(bm, uv, 0, (-0.12, 0.06, 0.34), (0.60, 0.54, 0.36), seed=67)
    add_cyl(bm, uv, 1, (0.06, -0.04, 0.48), 0.14, 0.17, 0.18, segs=12)
    add_cyl(bm, uv, 1, (0.06, -0.04, 0.59), 0.16, 0.11, 0.07, segs=12)
    obj = make_scene_obj("PropOreCairn", [m_rock, m_bronze])
    bm.to_mesh(obj.data)
    bm.free()
    export_prop("prop_ore_cairn.glb")


def build_scroll_bundle():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    m_bark = make_pbr_mat("StumpBark", "chinese_cedar_bark")
    m_wood = make_pbr_mat("ScrollWood", "dark_planks")
    m_paper = make_pbr_mat("ScrollPaper", "beige_wall_002", tint=(0.90, 0.84, 0.70, 1.0), tint_fac=0.6)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    add_cyl(bm, uv, 0, (0.0, 0.0, 0.17), 0.31, 0.26, 0.34, segs=12)
    add_cyl(bm, uv, 2, (-0.04, 0.0, 0.37), 0.056, 0.056, 0.36, segs=12, rot_deg=(0, 90, 22))
    add_cyl(bm, uv, 1, (-0.04, 0.0, 0.37), 0.022, 0.022, 0.45, segs=8, rot_deg=(0, 90, 22))
    add_cyl(bm, uv, 2, (0.05, 0.08, 0.37), 0.048, 0.048, 0.34, segs=12, rot_deg=(0, 90, -14))
    obj = make_scene_obj("PropScrollBundle", [m_bark, m_wood, m_paper])
    bm.to_mesh(obj.data)
    bm.free()
    export_prop("prop_scroll_bundle.glb")


def main():
    build_herb_cluster()
    build_relic_chest()
    build_ancient_stele()
    build_sword_stone()
    build_ore_cairn()
    build_scroll_bundle()
    print("ALL_6_BLENDER53_PROPS_EXPORTED")


if __name__ == "__main__":
    main()
