#!/usr/bin/env python3
"""
Blender 5.3.0 headless builder: generates 11 realistic PBR wuxia nature, river,
and coastal landscape GLBs:
  assets/models/nature/
    - wuxia_bamboo_clump.glb
    - wuxia_pine_tree.glb
    - wuxia_willow_tree.glb
    - wuxia_bush.glb
    - wuxia_moss_rock.glb
    - wuxia_sampan_boat.glb      (NEW: 乌篷小舟)
    - wuxia_wooden_pier.glb      (NEW: 木构渡口栈桥)
    - wuxia_sea_stack.glb        (NEW: 海蚀孤峰礁岩 + 崖顶古松)
    - wuxia_lotus_cluster.glb    (NEW: 荷叶青莲芦苇簇)
    - wuxia_waterfall_cliff.glb  (NEW: 飞瀑崖壁与落水潭石)
  assets/models/landmarks/
    - wuxia_distant_peaks.glb    (NEW: 青绿重峦远山环, 东南海湾留白视野)
"""

import hashlib
import math
import os
import random
import bpy
import bmesh
import hashlib
import mathutils
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_PBR = r"G:\反重力\ai软件\3d_raw\pbr_textures"
OUT_NATURE = os.path.join(ROOT, "assets", "models", "nature")
OUT_LANDMARKS = os.path.join(ROOT, "assets", "models", "landmarks")
ATLAS_DIR = r"C:\Users\Administrator\.gemini\antigravity\brain\b5dc1bf1-20d9-4971-bf5a-8f437bdbbd5b\scratch\nature_atlases"
os.makedirs(OUT_NATURE, exist_ok=True)
os.makedirs(OUT_LANDMARKS, exist_ok=True)
os.makedirs(ATLAS_DIR, exist_ok=True)


# ------------------------------------------------------------------
# Procedural Alpha-Clip Botanical Atlases (512x512 RGBA PNG)
# ------------------------------------------------------------------

def _draw_tapered_leaf(draw, x0, y0, angle_rad, length, width, c_dark, c_light):
    steps = 8
    dx, dy = math.cos(angle_rad), math.sin(angle_rad)
    sx, sy = -dy, dx
    pts_l, pts_r = [], []
    for i in range(steps + 1):
        t = i / float(steps)
        w = width * math.sin(max(0.05, t * 0.94) * math.pi)
        px, py = x0 + dx * length * t, y0 + dy * length * t
        pts_l.append((px + sx * w, py + sy * w))
        pts_r.append((px - sx * w, py - sy * w))
    poly = pts_l + list(reversed(pts_r))
    draw.polygon(poly, fill=c_dark + (255,))
    # Highlight half + center vein
    half_poly = [(x0 + dx * length * (i / float(steps)), y0 + dy * length * (i / float(steps))) for i in range(steps + 1)] + list(reversed(pts_l))
    draw.polygon(half_poly, fill=c_light + (255,))
    draw.line([(x0, y0), (x0 + dx * length * 0.92, y0 + dy * length * 0.92)], fill=(95, 145, 62, 255), width=2)


def generate_botanical_atlases():
    paths = {}

    # 1) Bamboo Leaf Cluster Atlas (base center (256, 480) radiating upward)
    p_bam = os.path.join(ATLAS_DIR, "bamboo_leaves_atlas.png")
    img = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.line([(256, 505), (256, 360)], fill=(52, 84, 34, 255), width=6)
    d.line([(256, 410), (165, 320)], fill=(52, 84, 34, 255), width=4)
    d.line([(256, 410), (347, 320)], fill=(52, 84, 34, 255), width=4)
    rng = random.Random(101)
    clusters = [
        (256, 365, -math.pi * 0.5, 6),
        (165, 325, -math.pi * 0.68, 5),
        (347, 325, -math.pi * 0.32, 5),
    ]
    for cx, cy, base_a, cnt in clusters:
        for i in range(cnt):
            ang = base_a + (i - (cnt - 1) * 0.5) * 0.28 + rng.uniform(-0.06, 0.06)
            _draw_tapered_leaf(d, cx, cy, ang, rng.uniform(165, 225), rng.uniform(18, 25), (38, 86, 30), (62, 128, 44))
    img.save(p_bam)
    paths["bamboo_atlas"] = p_bam

    # 2) Pine Needle Fan Atlas (radiating needles from center twig)
    p_pine = os.path.join(ATLAS_DIR, "pine_needles_atlas.png")
    img = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rng = random.Random(202)
    hubs = [(256, 420, 32), (175, 330, 22), (337, 330, 22), (256, 255, 28)]
    d.line([(256, 495), (256, 240)], fill=(74, 52, 34, 255), width=10)
    d.line([(256, 390), (170, 325)], fill=(74, 52, 34, 255), width=7)
    d.line([(256, 390), (342, 325)], fill=(74, 52, 34, 255), width=7)
    for hx, hy, n_count in hubs:
        for i in range(n_count):
            ang = -math.pi * 0.92 + (i / float(max(1, n_count - 1))) * (math.pi * 0.84) + rng.uniform(-0.05, 0.05)
            ln = rng.uniform(115, 175)
            col = (26, 62, 24, 255) if i % 3 else (44, 88, 34, 255)
            d.line([(hx, hy), (hx + math.cos(ang) * ln, hy + math.sin(ang) * ln)], fill=col, width=4)
    img.save(p_pine)
    paths["pine_atlas"] = p_pine

    # 3) Weeping Willow Fronds (cascading down from top y=20 to y=490)
    p_wil = os.path.join(ATLAS_DIR, "willow_fronds_atlas.png")
    img = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rng = random.Random(303)
    for sx in (118, 256, 394):
        d.line([(sx, 12), (sx + rng.randint(-12, 12), 485)], fill=(72, 102, 42, 255), width=4)
        for step_y in range(38, 455, 32):
            for side in (-1.0, 1.0):
                ang = math.pi * 0.5 + side * rng.uniform(0.32, 0.58)
                _draw_tapered_leaf(d, sx, step_y, ang, rng.uniform(58, 86), rng.uniform(8, 12), (48, 96, 34), (82, 138, 48))
    img.save(p_wil)
    paths["willow_atlas"] = p_wil

    # 4) Wild Shrub Foliage Clusters
    p_shr = os.path.join(ATLAS_DIR, "shrub_leaves_atlas.png")
    img = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.line([(256, 502), (256, 260)], fill=(76, 58, 36, 255), width=8)
    d.line([(256, 380), (160, 270)], fill=(76, 58, 36, 255), width=6)
    d.line([(256, 380), (352, 270)], fill=(76, 58, 36, 255), width=6)
    rng = random.Random(404)
    for cx, cy in [(256, 340), (160, 285), (352, 285), (205, 200), (307, 200), (256, 155)]:
        for i in range(7):
            ang = -math.pi * 0.5 + (i - 3) * 0.42 + rng.uniform(-0.1, 0.1)
            _draw_tapered_leaf(d, cx, cy, ang, rng.uniform(82, 118), rng.uniform(22, 32), (42, 82, 30), (68, 118, 44))
    img.save(p_shr)
    paths["shrub_atlas"] = p_shr

    # 5) Veined Lotus Pad Atlas (circular pad with natural V-notch & radial veins)
    p_lot = os.path.join(ATLAS_DIR, "lotus_pad_atlas.png")
    img = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx, cy, rad = 256, 256, 232
    pts = []
    segs = 64
    for i in range(segs + 1):
        a = math.radians(14.0) + (i / float(segs)) * math.radians(332.0)
        wobble = 1.0 + 0.025 * math.sin(a * 11.0)
        pts.append((cx + math.cos(a) * rad * wobble, cy + math.sin(a) * rad * wobble))
    pts.append((cx, cy))
    d.polygon(pts, fill=(44, 98, 40, 255))
    # Concentric slightly lighter center & radial veins
    d.ellipse([cx - 34, cy - 34, cx + 34, cy + 34], fill=(92, 138, 62, 255))
    for i in range(16):
        a = (i / 16.0) * math.tau
        if abs(a) < 0.25 or abs(a - math.tau) < 0.25:
            continue
        d.line([(cx, cy), (cx + math.cos(a) * (rad * 0.88), cy + math.sin(a) * (rad * 0.88))], fill=(76, 128, 52, 255), width=3)
    img.save(p_lot)
    paths["lotus_atlas"] = p_lot

    return paths


ATLAS_PATHS = generate_botanical_atlases()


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


def make_tex_pbr(name, asset_id, tint=(1.0, 1.0, 1.0, 1.0), tint_fac=0.5, normal_strength=0.95, rough_bias=0.0, metallic=0.0, tex_dim=512):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = metallic
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    td = nt.nodes.new("ShaderNodeTexImage")
    td.image = _load_img(_find_tex(asset_id, "diff"), non_color=False, max_dim=tex_dim)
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
    tn.image = _load_img(_find_tex(asset_id, "nor_gl"), non_color=True, max_dim=tex_dim)
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = normal_strength
    nt.links.new(tn.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    tr = nt.nodes.new("ShaderNodeTexImage")
    tr.image = _load_img(_find_tex(asset_id, "rough"), non_color=True, max_dim=tex_dim)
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


def make_alpha_leaf_mat(name, atlas_key, roughness=0.55):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    if hasattr(mat, "blend_method"):
        mat.blend_method = "CLIP"
    if hasattr(mat, "alpha_threshold"):
        mat.alpha_threshold = 0.45
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Specular IOR Level"].default_value = 0.25
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = _load_img(ATLAS_PATHS[atlas_key], non_color=False, max_dim=512)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    # Binary round/threshold node ensures glTF exporter emits alphaMode=MASK cleanly in Blender 5.3!
    clip = nt.nodes.new("ShaderNodeMath")
    clip.operation = "GREATER_THAN"
    clip.inputs[1].default_value = 0.45
    nt.links.new(tex.outputs["Alpha"], clip.inputs[0])
    nt.links.new(clip.outputs["Value"], bsdf.inputs["Alpha"])
    return mat


def make_solid_mat(name, base_rgba, roughness=0.56, metallic=0.0, emission=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = base_rgba
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = emission[0]
        bsdf.inputs["Emission Strength"].default_value = emission[1]
    return mat


def create_nature_palette():
    return {
        "bark": make_tex_pbr("Mat_CedarBark", "chinese_cedar_bark", tint=(0.56, 0.46, 0.38, 1.0), tint_fac=0.45, normal_strength=0.90),
        "rock": make_tex_pbr("Mat_GraniteRock", "cliff_side", tint=(0.66, 0.68, 0.70, 1.0), tint_fac=0.55, normal_strength=1.18, rough_bias=-0.05),
        "rock_wet": make_tex_pbr("Mat_WetSeaRock", "castle_wall_slates", tint=(0.34, 0.36, 0.38, 1.0), tint_fac=0.72, normal_strength=1.15, rough_bias=-0.35),
        "wood_boat": make_tex_pbr("Mat_BoatWood", "dark_planks", tint=(0.56, 0.46, 0.38, 1.0), tint_fac=0.45, normal_strength=0.92),
        "wood_warm": make_tex_pbr("Mat_PierWood", "brown_planks_04", tint=(0.70, 0.56, 0.44, 1.0), tint_fac=0.46, normal_strength=0.92),
        "bronze": make_tex_pbr("Mat_NatureBronze", "green_metal_rust", tint=(0.76, 0.64, 0.42, 1.0), tint_fac=0.55, metallic=0.72),
        "moss_top": make_solid_mat("Mat_MossCap", (0.16, 0.27, 0.11, 1.0), roughness=0.86),
        "bamboo_culm": make_solid_mat("Mat_BambooCulm", (0.18, 0.36, 0.13, 1.0), roughness=0.42),
        "bamboo_node": make_solid_mat("Mat_BambooNode", (0.10, 0.22, 0.08, 1.0), roughness=0.55),
        "bamboo_leaf": make_alpha_leaf_mat("Mat_BambooLeafClip", "bamboo_atlas", roughness=0.50),
        "pine_needle": make_alpha_leaf_mat("Mat_PineNeedleClip", "pine_atlas", roughness=0.60),
        "willow_leaf": make_alpha_leaf_mat("Mat_WillowLeafClip", "willow_atlas", roughness=0.50),
        "shrub_leaf": make_alpha_leaf_mat("Mat_ShrubLeafClip", "shrub_atlas", roughness=0.56),
        "lotus_pad": make_alpha_leaf_mat("Mat_LotusPadClip", "lotus_atlas", roughness=0.42),
        "lotus_petal": make_solid_mat("Mat_LotusPetal", (0.94, 0.66, 0.75, 1.0), roughness=0.44),
        "lotus_core": make_solid_mat("Mat_LotusCore", (0.92, 0.78, 0.22, 1.0), roughness=0.60),
        "reed_stalk": make_solid_mat("Mat_ReedStalk", (0.28, 0.42, 0.18, 1.0), roughness=0.62),
        "reed_plume": make_solid_mat("Mat_ReedPlume", (0.78, 0.72, 0.58, 1.0), roughness=0.88),
        "awning_dark": make_solid_mat("Mat_WuPengAwning", (0.15, 0.14, 0.13, 1.0), roughness=0.82),
        "rope": make_solid_mat("Mat_MooringRope", (0.58, 0.48, 0.34, 1.0), roughness=0.92),
        "lantern_glow": make_solid_mat("Mat_BoatLantern", (0.98, 0.74, 0.40, 1.0), roughness=0.55, emission=((1.0, 0.62, 0.22, 1.0), 2.1)),
        "peak_rock": make_solid_mat("Mat_PeakGradient", (0.18, 0.26, 0.24, 1.0), roughness=0.92),
        "peak_mist": make_solid_mat("Mat_PeakMistCap", (0.26, 0.36, 0.34, 1.0), roughness=0.95),
    }


class NatureBuilder:
    def __init__(self, palette):
        self.palette = palette
        self.mat_keys = list(palette.keys())
        self.mat_idx = {k: i for i, k in enumerate(self.mat_keys)}
        self.bm = bmesh.new()
        self.uv_layer = self.bm.loops.layers.uv.new("UVMap")

    def _assign(self, faces, mat_key, smooth=True):
        idx = self.mat_idx[mat_key]
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        for f in faces:
            f.material_index = idx
            f.smooth = smooth

    def add_box(self, center, size, mat_key, rot_deg=(0.0, 0.0, 0.0), bevel=0.0, uv_scale=0.65, smooth=False):
        mat = (
            mathutils.Matrix.Translation(center)
            @ mathutils.Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
            @ mathutils.Matrix.Diagonal((size[0], size[1], size[2], 1.0))
        )
        ret = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        faces = list({f for v in ret["verts"] for f in v.link_faces})
        if bevel > 0.002:
            edges = list({e for f in faces for e in f.edges})
            res = bmesh.ops.bevel(self.bm, geom=edges, offset=bevel, segments=1, affect="EDGES")
            bverts = [v for v in res.get("verts", []) if v.is_valid]
            faces = list({f for v in bverts for f in v.link_faces if f.is_valid} | {f for f in res.get("faces", []) if f.is_valid})
        self._assign(faces, mat_key, smooth=smooth)
        self.bm.normal_update()
        for f in faces:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for lp in f.loops:
                p = lp.vert.co
                if az >= ax and az >= ay:
                    lp[self.uv_layer].uv = (p.x * uv_scale, p.y * uv_scale)
                elif ax >= ay:
                    lp[self.uv_layer].uv = (p.y * uv_scale, p.z * uv_scale)
                else:
                    lp[self.uv_layer].uv = (p.x * uv_scale, p.z * uv_scale)
        return faces

    def add_segmented_tube(self, points, radii, segs, mat_key, ring_mat=None):
        rings = []
        n = len(points)
        prev_right = mathutils.Vector((1.0, 0.0, 0.0))
        for i, pt in enumerate(points):
            p = mathutils.Vector(pt)
            if i == 0:
                tangent = (mathutils.Vector(points[1]) - p).normalized()
            elif i == n - 1:
                tangent = (p - mathutils.Vector(points[i - 1])).normalized()
            else:
                tangent = (mathutils.Vector(points[i + 1]) - mathutils.Vector(points[i - 1])).normalized()
            right = tangent.cross(mathutils.Vector((0.0, 1.0, 0.0)))
            if right.length < 1e-4:
                right = prev_right
            else:
                right.normalize()
            prev_right = right
            fwd = right.cross(tangent).normalized()
            r = radii[i]
            ring = []
            for s in range(segs):
                a = math.tau * s / float(segs)
                ring.append(self.bm.verts.new(p + (right * math.cos(a) + fwd * math.sin(a)) * r))
            rings.append(ring)
        faces = []
        for i in range(n - 1):
            for s in range(segs):
                s2 = (s + 1) % segs
                f = self.bm.faces.new((rings[i][s], rings[i][s2], rings[i + 1][s2], rings[i + 1][s]))
                faces.append(f)
                for lp in f.loops:
                    lp[self.uv_layer].uv = (lp.vert.co.z * 0.45, math.atan2(lp.vert.co.y, lp.vert.co.x) * 0.35)
        faces.append(self.bm.faces.new(list(reversed(rings[0]))))
        faces.append(self.bm.faces.new(rings[-1]))
        self._assign(faces, mat_key, smooth=True)

        if ring_mat is not None:
            r_idx = self.mat_idx[ring_mat]
            for i in range(1, n - 1):
                p = mathutils.Vector(points[i])
                tang = (mathutils.Vector(points[i + 1]) - mathutils.Vector(points[i - 1])).normalized()
                rot_q = mathutils.Vector((0.0, 0.0, 1.0)).rotation_difference(tang)
                mat = mathutils.Matrix.Translation(p) @ rot_q.to_matrix().to_4x4()
                ret = bmesh.ops.create_cone(
                    self.bm, cap_ends=True, cap_tris=False, segments=segs,
                    radius1=radii[i] * 1.18, radius2=radii[i] * 1.18, depth=radii[i] * 0.60, matrix=mat
                )
                for v in ret["verts"]:
                    for f in v.link_faces:
                        f.material_index = r_idx
                        f.smooth = True

    def add_foliage_card(self, origin, direction, length, width, arch_drop, mat_key, roll_deg=0.0):
        """Double-faced curved Alpha-Clip botanical card (back + front normals so visible from any 360 angle)."""
        o = mathutils.Vector(origin)
        d = mathutils.Vector(direction).normalized()
        up = mathutils.Vector((0.0, 0.0, 1.0))
        side = d.cross(up)
        if side.length < 1e-4:
            side = mathutils.Vector((1.0, 0.0, 0.0))
        else:
            side.normalize()
        card_up = side.cross(d).normalized()
        if abs(roll_deg) > 0.1:
            rr = math.radians(roll_deg)
            side = side * math.cos(rr) + card_up * math.sin(rr)
        hw = width * 0.5
        rows_f = []
        rows_b = []
        segs = 3
        # Offset backface vertices by 0.002m along card normal so front/back keep distinct vertices and valid opposed normals
        n_off = card_up * 0.002
        for s in range(segs + 1):
            t = s / float(segs)
            mid = o + d * (length * t) - mathutils.Vector((0.0, 0.0, arch_drop * (t ** 1.7)))
            vl_f = self.bm.verts.new(mid - side * hw)
            vr_f = self.bm.verts.new(mid + side * hw)
            vl_b = self.bm.verts.new(mid - side * hw - n_off)
            vr_b = self.bm.verts.new(mid + side * hw - n_off)
            rows_f.append((vl_f, vr_f, t))
            rows_b.append((vl_b, vr_b, t))
        idx = self.mat_idx[mat_key]
        for s in range(segs):
            vl0, vr0, t0 = rows_f[s]
            vl1, vr1, t1 = rows_f[s + 1]
            bl0, br0, _ = rows_b[s]
            bl1, br1, _ = rows_b[s + 1]
            for verts_quad, uvs in (
                ((vl0, vr0, vr1, vl1), ((0.0, t0), (1.0, t0), (1.0, t1), (0.0, t1))),
                ((bl0, bl1, br1, br0), ((0.0, t0), (0.0, t1), (1.0, t1), (1.0, t0))),
            ):
                f = self.bm.faces.new(verts_quad)
                f.material_index = idx
                f.smooth = True
                for lp, uv_val in zip(f.loops, uvs):
                    lp[self.uv_layer].uv = uv_val


def begin_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    pal = create_nature_palette()
    return pal, NatureBuilder(pal)


def export_glb(nb, out_dir, filename, obj_name, zero_z=True):
    mesh = bpy.data.meshes.new(obj_name + "_Mesh")
    nb.bm.to_mesh(mesh)
    nb.bm.free()
    for k in nb.mat_keys:
        mesh.materials.append(nb.palette[k])
    obj = bpy.data.objects.new(obj_name, mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    if zero_z:
        min_z = min(v.co.z for v in mesh.vertices)
        if abs(min_z) > 1e-4:
            for v in mesh.vertices:
                v.co.z -= min_z
            mesh.update()

    used_idx = {p.material_index for p in mesh.polygons}
    for i in range(len(mesh.materials) - 1, -1, -1):
        if i not in used_idx:
            obj.active_material_index = i
            bpy.ops.object.material_slot_remove()
    for m in list(bpy.data.materials):
        if m.users == 0:
            bpy.data.materials.remove(m)
    for im in list(bpy.data.images):
        if im.users == 0:
            bpy.data.images.remove(im)
    bpy.ops.outliner.orphans_purge(do_recursive=True)

    out_path = os.path.join(out_dir, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_image_quality=82,
        export_apply=True,
    )
    pts = [v.co for v in mesh.vertices]
    w = max(p.x for p in pts) - min(p.x for p in pts)
    d = max(p.y for p in pts) - min(p.y for p in pts)
    h = max(p.z for p in pts) - min(p.z for p in pts)
    print(f"NATURE {filename} | {w:.2f}x{d:.2f}x{h:.2f}m | polys={len(mesh.polygons)} | mats={len(mesh.materials)} | {os.path.getsize(out_path)//1024} KB")


# ------------------------------------------------------------------
# Upgraded Existing 5 Nature GLBs
# ------------------------------------------------------------------

def build_bamboo_clump():
    _pal, nb = begin_scene()
    rng = random.Random(701)
    offsets = [
        (0.0, 0.0, 8.4, 0.062), (-0.45, 0.28, 7.8, 0.056), (0.48, 0.22, 7.5, 0.054),
        (-0.28, -0.45, 6.8, 0.050), (0.36, -0.38, 6.2, 0.048), (-0.58, -0.10, 5.4, 0.045),
        (0.18, 0.56, 6.5, 0.048), (-0.12, 0.44, 7.1, 0.050),
    ]
    for ox, oy, ch, base_r in offsets:
        lean_ang = rng.uniform(0.0, math.tau)
        lean_mag = rng.uniform(0.35, 0.90)
        steps = 11
        pts, rads = [], []
        for i in range(steps):
            t = i / float(steps - 1)
            bend = (t * t) * lean_mag
            pts.append((ox + math.cos(lean_ang) * bend, oy + math.sin(lean_ang) * bend, t * ch))
            rads.append(base_r * (1.0 - 0.58 * t))
        nb.add_segmented_tube(pts, rads, 8, "bamboo_culm", ring_mat="bamboo_node")

        for i in range(4, steps):
            p = mathutils.Vector(pts[i])
            tier_cards = 3 if i < 7 else 4
            for k in range(tier_cards):
                az = rng.uniform(0.0, math.tau)
                ldir = mathutils.Vector((math.cos(az), math.sin(az), rng.uniform(0.05, 0.35))).normalized()
                nb.add_foliage_card(p, ldir, length=rng.uniform(0.85, 1.25), width=rng.uniform(0.75, 1.05), arch_drop=0.22, mat_key="bamboo_leaf", roll_deg=rng.uniform(-25, 25))
    export_glb(nb, OUT_NATURE, "wuxia_bamboo_clump.glb", "WuxiaBambooClump")


def _build_pine_into(nb, offset=(0.0, 0.0, 0.0), scale=1.0, seed=702):
    rng = random.Random(seed)
    ox, oy, oz = offset
    trunk_pts = [
        (ox, oy, oz),
        (ox + 0.14 * scale, oy + 0.06 * scale, oz + 1.3 * scale),
        (ox - 0.22 * scale, oy + 0.16 * scale, oz + 2.8 * scale),
        (ox + 0.10 * scale, oy - 0.08 * scale, oz + 4.2 * scale),
        (ox + 0.26 * scale, oy - 0.12 * scale, oz + 5.5 * scale),
        (ox + 0.12 * scale, oy - 0.04 * scale, oz + 6.3 * scale),
    ]
    nb.add_segmented_tube(trunk_pts, [r * scale for r in (0.25, 0.20, 0.16, 0.12, 0.08, 0.04)], 8, "bark")
    boughs = [
        (trunk_pts[2], (ox - 1.55 * scale, oy + 0.70 * scale, oz + 3.45 * scale), 1.9 * scale),
        (trunk_pts[3], (ox + 1.65 * scale, oy - 0.80 * scale, oz + 4.55 * scale), 2.0 * scale),
        (trunk_pts[3], (ox - 0.80 * scale, oy - 1.60 * scale, oz + 4.65 * scale), 1.7 * scale),
        (trunk_pts[4], (ox + 1.20 * scale, oy + 1.20 * scale, oz + 5.75 * scale), 1.6 * scale),
        (trunk_pts[4], (ox - 1.25 * scale, oy + 0.45 * scale, oz + 5.90 * scale), 1.6 * scale),
        (trunk_pts[5], (ox + 0.06 * scale, oy + 0.06 * scale, oz + 6.55 * scale), 1.7 * scale),
    ]
    for s_pt, e_pt, pad_r in boughs:
        s, e = mathutils.Vector(s_pt), mathutils.Vector(e_pt)
        mid = s.lerp(e, 0.5) + mathutils.Vector((0.0, 0.0, 0.22 * scale))
        nb.add_segmented_tube([s, mid, e], [0.09 * scale, 0.06 * scale, 0.03 * scale], 6, "bark")
        # Layered Alpha-Clip pine needle umbrella pads
        for layer in range(2):
            hub = e + mathutils.Vector((0.0, 0.0, layer * 0.22 * scale))
            for k in range(6):
                a = k * math.tau / 6.0 + rng.uniform(-0.25, 0.25)
                d = mathutils.Vector((math.cos(a), math.sin(a), rng.uniform(0.05, 0.22))).normalized()
                nb.add_foliage_card(hub, d, length=pad_r * 0.72, width=pad_r * 0.62, arch_drop=0.14 * scale, mat_key="pine_needle", roll_deg=rng.uniform(-22, 22))


def build_pine_tree():
    _pal, nb = begin_scene()
    _build_pine_into(nb, (0.0, 0.0, 0.0), scale=1.0, seed=702)
    export_glb(nb, OUT_NATURE, "wuxia_pine_tree.glb", "WuxiaPineTree")


def build_willow_tree():
    _pal, nb = begin_scene()
    rng = random.Random(703)
    trunk_pts = [(0.0, 0.0, 0.0), (0.09, 0.05, 1.2), (-0.08, -0.06, 2.5), (0.04, 0.06, 3.5)]
    nb.add_segmented_tube(trunk_pts, [0.24, 0.20, 0.16, 0.11], 8, "bark")
    limbs = [
        (trunk_pts[2], (1.40, 0.80, 4.20), (2.15, 1.25, 4.50)),
        (trunk_pts[2], (-1.30, 0.90, 4.30), (-2.05, 1.35, 4.60)),
        (trunk_pts[3], (0.70, -1.35, 4.55), (1.15, -2.10, 4.75)),
        (trunk_pts[3], (-1.00, -1.00, 4.70), (-1.70, -1.65, 4.85)),
        (trunk_pts[3], (0.12, 0.28, 4.95), (0.18, 0.38, 5.55)),
    ]
    for p0, p1, p2 in limbs:
        nb.add_segmented_tube([p0, p1, p2], [0.095, 0.065, 0.035], 6, "bark")
        for anchor in (p1, p2):
            av = mathutils.Vector(anchor)
            for k in range(5):
                ox = av.x + rng.uniform(-0.70, 0.70)
                oy = av.y + rng.uniform(-0.70, 0.70)
                oz = av.z + rng.uniform(-0.10, 0.20)
                drop_dir = mathutils.Vector((rng.uniform(-0.15, 0.15), rng.uniform(-0.15, 0.15), -1.0)).normalized()
                # Crossed twin cascading willow curtain cards
                for rdeg in (0.0, 82.0):
                    nb.add_foliage_card((ox, oy, oz), drop_dir, length=rng.uniform(2.0, 2.8), width=rng.uniform(0.95, 1.25), arch_drop=0.0, mat_key="willow_leaf", roll_deg=rdeg + rng.uniform(-18, 18))
    export_glb(nb, OUT_NATURE, "wuxia_willow_tree.glb", "WuxiaWillowTree")


def build_bush():
    _pal, nb = begin_scene()
    rng = random.Random(704)
    for k in range(16):
        az = k * math.tau / 8.0 + rng.uniform(-0.3, 0.3)
        elev = rng.uniform(0.25, 0.85)
        d = mathutils.Vector((math.cos(az), math.sin(az), elev)).normalized()
        ox, oy = math.cos(az) * rng.uniform(0.02, 0.18), math.sin(az) * rng.uniform(0.02, 0.18)
        nb.add_foliage_card((ox, oy, 0.06), d, length=rng.uniform(0.65, 0.95), width=rng.uniform(0.55, 0.82), arch_drop=0.18, mat_key="shrub_leaf", roll_deg=rng.uniform(-35, 35))
    export_glb(nb, OUT_NATURE, "wuxia_bush.glb", "WuxiaBush")


def _add_stratified_rock(nb, center, scale_xyz, seed=705, mat_side="rock", mat_top="moss_top"):
    bm_tmp = bmesh.new()
    subdivs = 3 if max(scale_xyz) >= 2.0 else 2
    bmesh.ops.create_icosphere(bm_tmp, subdivisions=subdivs, radius=0.85)
    min_z = min(v.co.z for v in bm_tmp.verts)
    for v in bm_tmp.verts:
        nx, ny, nz = v.co.x, v.co.y, v.co.z
        strata = 0.16 * math.sin(nx * 3.1 + ny * 2.4 + seed) + 0.11 * math.cos(nz * 4.5 - nx * 2.8)
        step = round((nz - min_z) * 3.2) * 0.045
        vx = (nx * (1.15 + strata)) * scale_xyz[0] + center[0]
        vy = (ny * (0.95 + strata * 0.8)) * scale_xyz[1] + center[1]
        vz = (max(-0.22, nz * 0.76 + step)) * scale_xyz[2] + center[2]
        v.co = mathutils.Vector((vx, vy, vz))
    bm_tmp.normal_update()
    max_z = max(v.co.z for v in bm_tmp.verts)
    min_z2 = min(v.co.z for v in bm_tmp.verts)
    vmap = {}
    for v in bm_tmp.verts:
        vmap[v.index] = nb.bm.verts.new(v.co)
    for f in bm_tmp.faces:
        nf = nb.bm.faces.new([vmap[v.index] for v in f.verts])
        nf.smooth = False
        fz = sum(v.co.z for v in nf.verts) / len(nf.verts)
        rel_h = (fz - min_z2) / max(0.01, max_z - min_z2)
        nf.material_index = nb.mat_idx[mat_top] if (f.normal.z > 0.45 and rel_h > 0.42) else nb.mat_idx[mat_side]
        for lp in nf.loops:
            p = lp.vert.co
            lp[nb.uv_layer].uv = (p.x * 0.55 + p.z * 0.25, p.y * 0.55 + p.z * 0.45)
    bm_tmp.free()


def build_moss_rock():
    _pal, nb = begin_scene()
    _add_stratified_rock(nb, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0), seed=705)
    export_glb(nb, OUT_NATURE, "wuxia_moss_rock.glb", "WuxiaMossRock")


# ------------------------------------------------------------------
# 6 NEW Sea, River, Waterfall & Horizon Landscape GLBs
# ------------------------------------------------------------------

def build_distant_peaks():
    """360-degree layered Chinese ink mountain ring (inner r=148m, outer r=245m), leaving a wide SE sea-vista channel!"""
    _pal, nb = begin_scene()
    rng = random.Random(808)
    n_peaks = 28
    for i in range(n_peaks):
        ang = (i / float(n_peaks)) * math.tau
        # Leave an open maritime sea horizon toward SE (+X / +Y in Blender -> +X / -Z or +Z in Godot)
        deg = math.degrees(ang)
        if 295.0 <= deg <= 345.0:
            continue
        r = 165.0 + (i % 3) * 26.0 + rng.uniform(-6.0, 8.0)
        cx, cy = math.cos(ang) * r, math.sin(ang) * r
        peak_h = 28.0 + (i % 4) * 11.5 + rng.uniform(-3.0, 6.0)
        span_w = 54.0 + (i % 3) * 14.0
        span_d = 38.0 + (i % 2) * 10.0

        # Sculpted faceted asymmetric mountain ridge mesh aligned tangentially to ring
        tang_ang = ang + math.pi * 0.5
        ca, sa = math.cos(tang_ang), math.sin(tang_ang)
        nx, ny = 10, 6
        grid = []
        for iy in range(ny + 1):
            fy = (iy / float(ny)) - 0.5
            row = []
            for ix in range(nx + 1):
                fx = (ix / float(nx)) - 0.5
                radial = max(0.0, 1.0 - math.sqrt(fx * fx * 3.2 + fy * fy * 3.4))
                ridge = 0.20 * math.sin((fx + 0.5) * math.pi * 3.0 + i) + 0.12 * math.cos(fy * 6.0)
                h = max(0.0, (radial ** 1.15) * (0.72 + ridge) * peak_h)
                if ix in (0, nx) or iy in (0, ny):
                    h = 0.0
                lx, ly = fx * span_w, fy * span_d
                wx = cx + lx * ca - ly * sa
                wy = cy + lx * sa + ly * ca
                row.append(nb.bm.verts.new((wx, wy, h - 4.0)))
            grid.append(row)
        faces = []
        for iy in range(ny):
            for ix in range(nx):
                f = nb.bm.faces.new((grid[iy][ix], grid[iy][ix + 1], grid[iy + 1][ix + 1], grid[iy + 1][ix]))
                faces.append(f)
                fz = sum(v.co.z for v in f.verts) / 4.0
                f.material_index = nb.mat_idx["peak_mist"] if fz > peak_h * 0.45 else nb.mat_idx["peak_rock"]
                f.smooth = True
    export_glb(nb, OUT_LANDMARKS, "wuxia_distant_peaks.glb", "WuxiaDistantPeaks", zero_z=False)


def build_sampan_boat():
    """Authentic Jianghu wooden canopy sampan boat (乌篷小舟 ~5.2m long along X)."""
    _pal, nb = begin_scene()
    stations = [
        (-2.55, 0.06, 0.24, 0.52),
        (-1.85, 0.46, -0.08, 0.34),
        (-0.85, 0.72, -0.18, 0.30),
        (0.00, 0.76, -0.20, 0.30),
        (0.85, 0.72, -0.18, 0.30),
        (1.85, 0.44, -0.06, 0.36),
        (2.60, 0.04, 0.30, 0.58),
    ]
    rings = []
    for x, hw, z_bot, z_top in stations:
        pts = [
            (x, -hw, z_top),
            (x, -hw * 0.78, z_bot),
            (x, 0.0, z_bot - 0.04),
            (x, hw * 0.78, z_bot),
            (x, hw, z_top),
            (x, hw * 0.88, z_top - 0.05),
            (x, 0.0, z_bot + 0.08),
            (x, -hw * 0.88, z_top - 0.05),
        ]
        rings.append([nb.bm.verts.new(p) for p in pts])
    faces = []
    for i in range(len(rings) - 1):
        for s in range(8):
            s2 = (s + 1) % 8
            f = nb.bm.faces.new((rings[i][s], rings[i][s2], rings[i + 1][s2], rings[i + 1][s]))
            faces.append(f)
            for lp in f.loops:
                lp[nb.uv_layer].uv = (lp.vert.co.x * 0.45, lp.vert.co.y * 0.45 + lp.vert.co.z * 0.45)
    nb._assign(faces, "wood_boat", smooth=False)

    # Interior floor planks & crossbench thwarts
    nb.add_box((0.0, 0.0, -0.04), (3.4, 1.05, 0.05), "wood_warm")
    for tx in (-1.35, 1.35):
        nb.add_box((tx, 0.0, 0.20), (0.30, 1.15, 0.06), "wood_warm")

    # Arched woven black-bamboo Wupeng canopy (乌篷) across center (real 3cm thick shell)
    nx_c, na_c = 8, 9
    c_grid_out, c_grid_in = [], []
    for ix in range(nx_c + 1):
        cx = -1.05 + (ix / float(nx_c)) * 2.10
        row_o, row_i = [], []
        for ia in range(na_c + 1):
            a = math.radians(15.0 + (ia / float(na_c)) * 150.0)
            ca, sa = math.cos(a), math.sin(a)
            row_o.append(nb.bm.verts.new((cx, ca * 0.72, 0.24 + sa * 0.82)))
            row_i.append(nb.bm.verts.new((cx, ca * 0.69, 0.24 + sa * 0.79)))
        c_grid_out.append(row_o)
        c_grid_in.append(row_i)
    c_faces = []
    for ix in range(nx_c):
        for ia in range(na_c):
            c_faces.append(nb.bm.faces.new((c_grid_out[ix][ia], c_grid_out[ix + 1][ia], c_grid_out[ix + 1][ia + 1], c_grid_out[ix][ia + 1])))
            c_faces.append(nb.bm.faces.new((c_grid_in[ix][ia], c_grid_in[ix][ia + 1], c_grid_in[ix + 1][ia + 1], c_grid_in[ix + 1][ia])))
    nb._assign(c_faces, "awning_dark", smooth=True)
    # Bamboo arch ribs along canopy
    for rx in (-1.02, -0.34, 0.34, 1.02):
        r_pts = [(rx, math.cos(math.radians(15 + k * 15)) * 0.735, 0.24 + math.sin(math.radians(15 + k * 15)) * 0.835) for k in range(11)]
        nb.add_segmented_tube(r_pts, [0.02] * len(r_pts), 5, "wood_warm")

    # Wooden oars resting on gunwales + bow lantern pole
    nb.add_segmented_tube([(-0.4, 0.62, 0.34), (1.4, 0.82, 0.16)], [0.025, 0.022], 6, "wood_warm")
    nb.add_box((1.55, 0.84, 0.14), (0.55, 0.14, 0.03), "wood_warm", rot_deg=(0.0, 5.0, 6.0))
    nb.add_segmented_tube([(2.25, 0.0, 0.32), (2.42, 0.0, 1.38)], [0.032, 0.024], 6, "wood_boat")
    nb.add_box((2.58, 0.0, 1.35), (0.36, 0.05, 0.05), "wood_boat")
    ret = bmesh.ops.create_uvsphere(nb.bm, u_segments=10, v_segments=6, radius=0.12, matrix=mathutils.Matrix.Translation((2.72, 0.0, 1.15)))
    nb._assign(list({f for v in ret["verts"] for f in v.link_faces}), "lantern_glow", smooth=True)

    export_glb(nb, OUT_NATURE, "wuxia_sampan_boat.glb", "WuxiaSampanBoat", zero_z=False)


def build_wooden_pier():
    """Weathered timber river/sea ferry pier (8.6m long along +Y -> -Z in Godot, 3.0m wide)."""
    _pal, nb = begin_scene()
    length, width, deck_z = 8.6, 3.0, 1.25
    # Heavy submerged timber pilings & cross-braces
    for py in (-3.6, -1.2, 1.2, 3.6):
        for sx in (-1.25, 1.25):
            nb.add_segmented_tube([(sx, py, -1.8), (sx, py, deck_z + 0.85)], [0.13, 0.115], 8, "wood_boat")
            # Rope binding cap
            nb.add_segmented_tube([(sx, py, deck_z + 0.55), (sx, py, deck_z + 0.70)], [0.128, 0.128], 8, "rope")
        nb.add_box((0.0, py, deck_z - 0.16), (width - 0.15, 0.18, 0.18), "wood_boat")
    # Longitudinal stringers + weathered plank deck
    for sx in (-1.05, 0.0, 1.05):
        nb.add_box((sx, 0.0, deck_z - 0.06), (0.16, length, 0.14), "wood_boat")
    n_planks = 24
    for i in range(n_planks):
        py = -length * 0.48 + i * (length * 0.96 / float(n_planks - 1))
        nb.add_box((0.0, py, deck_z + 0.03), (width, 0.30, 0.07), "wood_warm", bevel=0.008)
    # Tall corner pier lantern post
    nb.add_segmented_tube(((-1.32, 3.6, deck_z + 0.85), (-1.32, 3.6, deck_z + 2.85)), [0.09, 0.065], 8, "wood_boat")
    nb.add_box((-0.95, 3.6, deck_z + 2.75), (0.85, 0.09, 0.09), "wood_boat")
    ret = bmesh.ops.create_uvsphere(nb.bm, u_segments=10, v_segments=6, radius=0.16, matrix=mathutils.Matrix.Translation((-0.62, 3.6, deck_z + 2.48)))
    nb._assign(list({f for v in ret["verts"] for f in v.link_faces}), "lantern_glow", smooth=True)
    export_glb(nb, OUT_NATURE, "wuxia_wooden_pier.glb", "WuxiaWoodenPier", zero_z=False)


def build_sea_stack():
    """Wave-carved stratified coastal sea stack (~11m tall) crowned by a wind-bent cliff pine."""
    _pal, nb = begin_scene()
    _add_stratified_rock(nb, (0.0, 0.0, 1.8), (3.4, 2.8, 3.6), seed=901, mat_side="rock_wet", mat_top="rock")
    _add_stratified_rock(nb, (0.2, -0.1, 5.4), (2.2, 1.9, 4.4), seed=902, mat_side="rock", mat_top="moss_top")
    _add_stratified_rock(nb, (-1.6, 0.9, 1.0), (1.8, 1.6, 1.9), seed=903, mat_side="rock_wet", mat_top="moss_top")
    _build_pine_into(nb, offset=(0.25, -0.1, 7.15), scale=0.68, seed=904)
    export_glb(nb, OUT_NATURE, "wuxia_sea_stack.glb", "WuxiaSeaStack", zero_z=False)


def build_lotus_cluster():
    """Floating veined lotus pads, sculpted blooming pink-white lotus flowers, and riverbank reeds."""
    _pal, nb = begin_scene()
    rng = random.Random(711)
    # 7 floating Alpha-Clip lotus pads
    pads = [
        (0.0, 0.0, 0.04, 0.72), (-0.75, 0.42, 0.03, 0.58), (0.72, 0.34, 0.04, 0.62),
        (-0.42, -0.68, 0.03, 0.52), (0.58, -0.58, 0.04, 0.66), (-1.12, -0.22, 0.03, 0.46),
        (1.05, -0.05, 0.04, 0.50),
    ]
    for px, py, pz, r in pads:
        ang = rng.uniform(0.0, math.tau)
        nb.add_foliage_card((px - math.cos(ang) * r * 0.5, py - math.sin(ang) * r * 0.5, pz), (math.cos(ang), math.sin(ang), 0.0), length=r, width=r, arch_drop=0.0, mat_key="lotus_pad", roll_deg=0.0)

    # 3 sculpted 3D lotus flowers on stems
    for fx, fy, fh in ((0.12, 0.15, 0.36), (-0.52, -0.22, 0.30), (0.64, -0.18, 0.34)):
        nb.add_segmented_tube([(fx, fy, 0.0), (fx + 0.02, fy, fh)], [0.014, 0.010], 5, "reed_stalk")
        ret_c = bmesh.ops.create_uvsphere(nb.bm, u_segments=8, v_segments=5, radius=0.045, matrix=mathutils.Matrix.Translation((fx + 0.02, fy, fh + 0.04)))
        nb._assign(list({f for v in ret_c["verts"] for f in v.link_faces}), "lotus_core", smooth=True)
        for ring_i, (tilt, p_len, p_wid) in enumerate(((58.0, 0.12, 0.075), (34.0, 0.10, 0.062))):
            cnt = 6
            for k in range(cnt):
                a = k * math.tau / cnt + ring_i * 0.5
                p_mat = (
                    mathutils.Matrix.Translation((fx + 0.02 + math.cos(a) * 0.04, fy + math.sin(a) * 0.04, fh + 0.03))
                    @ mathutils.Euler((0.0, math.radians(tilt), a), "XYZ").to_matrix().to_4x4()
                    @ mathutils.Matrix.Diagonal((p_wid, p_wid * 0.3, p_len, 1.0))
                )
                rp = bmesh.ops.create_uvsphere(nb.bm, u_segments=6, v_segments=4, radius=0.5, matrix=p_mat)
                nb._assign(list({f for v in rp["verts"] for f in v.link_faces}), "lotus_petal", smooth=True)

    # Shoreline reed stalks & golden-tan plumes
    for k in range(12):
        rx = rng.uniform(-1.25, 1.25)
        ry = rng.uniform(0.35, 1.35)
        rh = rng.uniform(1.15, 1.85)
        nb.add_segmented_tube([(rx, ry, -0.15), (rx + rng.uniform(-0.12, 0.12), ry + rng.uniform(-0.08, 0.08), rh)], [0.016, 0.008], 5, "reed_stalk")
        if k % 2 == 0:
            nb.add_segmented_tube([(rx, ry, rh - 0.12), (rx, ry, rh + 0.18)], [0.028, 0.008], 6, "reed_plume")

    export_glb(nb, OUT_NATURE, "wuxia_lotus_cluster.glb", "WuxiaLotusCluster", zero_z=False)


def build_waterfall_cliff():
    """14m tiered dark-slate waterfall cliff flanking a recessed chute (+Y back -> -Y spill)."""
    _pal, nb = begin_scene()
    # Left & right jagged cliff buttresses framing central cascade chute
    _add_stratified_rock(nb, (-4.4, 0.6, 5.2), (3.8, 3.2, 6.8), seed=921, mat_side="rock", mat_top="moss_top")
    _add_stratified_rock(nb, (4.4, 0.6, 5.2), (3.8, 3.2, 6.8), seed=922, mat_side="rock", mat_top="moss_top")
    _add_stratified_rock(nb, (0.0, 2.2, 5.6), (4.2, 2.6, 6.6), seed=923, mat_side="rock_wet", mat_top="moss_top")
    _add_stratified_rock(nb, (-3.6, -1.6, 1.2), (2.2, 1.8, 1.8), seed=924, mat_side="rock_wet", mat_top="moss_top")
    _add_stratified_rock(nb, (3.6, -1.6, 1.2), (2.2, 1.8, 1.8), seed=925, mat_side="rock_wet", mat_top="moss_top")
    _build_pine_into(nb, offset=(-4.2, 0.8, 9.8), scale=0.75, seed=926)
    _build_pine_into(nb, offset=(4.0, 0.5, 9.6), scale=0.70, seed=927)
    export_glb(nb, OUT_NATURE, "wuxia_waterfall_cliff.glb", "WuxiaWaterfallCliff", zero_z=False)


def main():
    build_bamboo_clump()
    build_pine_tree()
    build_willow_tree()
    build_bush()
    build_moss_rock()
    build_distant_peaks()
    build_sampan_boat()
    build_wooden_pier()
    build_sea_stack()
    build_lotus_cluster()
    build_waterfall_cliff()
    print("ALL_11_BLENDER53_NATURE_LANDSCAPE_GLBS_EXPORTED")


if __name__ == "__main__":
    main()
