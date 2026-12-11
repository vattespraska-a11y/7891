#!/usr/bin/env python3
"""
Blender 5.3.0 headless builder: generates 15 authentic Chinese wuxia
architecture GLBs into assets/models/buildings/ using Poly Haven PBR maps,
true Song/Ming swept eaves, barrel-tile ribs, multi-tier dougong brackets,
ornate lattice windows, lotus balustrades, and lean per-asset texture pruning.

Outputs (Z-up in Blender -> Y-up in Godot GLB; -Y is front facing):
  - 14 world buildings (wuxia_cottage .. wuxia_street_lanterns), grounded at min_z=0
  - wuxia_battle_arena.glb (fight deck top flush at z=0.0 for BattleStage)
"""

import hashlib
import math
import os
import bpy
import bmesh
import mathutils
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_PBR = r"G:\反重力\ai软件\3d_raw\pbr_textures"
OUT_BUILDINGS = os.path.join(ROOT, "assets", "models", "buildings")
os.makedirs(OUT_BUILDINGS, exist_ok=True)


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


def make_pbr_mat(
    name,
    asset_id,
    tint=(1.0, 1.0, 1.0, 1.0),
    tint_fac=0.0,
    metallic=0.0,
    normal_strength=0.95,
    rough_bias=0.0,
    emission=None,
    tex_dim=512,
):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = metallic
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    # Diffuse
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

    # Normal Map
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = _load_img(_find_tex(asset_id, "nor_gl"), non_color=True, max_dim=tex_dim)
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = normal_strength
    nt.links.new(tn.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    # Roughness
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

    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = emission[0]
        bsdf.inputs["Emission Strength"].default_value = emission[1]

    return mat


def make_solid_mat(name, base_col, roughness=0.72, metallic=0.0, emission=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = base_col
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = emission[0]
        bsdf.inputs["Emission Strength"].default_value = emission[1]
    return mat


def create_material_palette():
    return {
        "roof": make_pbr_mat("Mat_Roof", "grey_roof_tiles", tint=(0.36, 0.39, 0.44, 1.0), tint_fac=0.68, normal_strength=1.18, rough_bias=-0.10, tex_dim=512),
        "roof_ridge": make_solid_mat("Mat_RoofRidge", (0.16, 0.17, 0.19, 1.0), roughness=0.68, metallic=0.05),
        "stone": make_pbr_mat("Mat_Stone", "castle_wall_slates", tint=(0.74, 0.74, 0.71, 1.0), tint_fac=0.35, normal_strength=1.08, rough_bias=-0.06, tex_dim=512),
        "brick": make_pbr_mat("Mat_Brick", "brick_moss_001", tint=(0.76, 0.78, 0.74, 1.0), tint_fac=0.32, normal_strength=1.08, tex_dim=512),
        "plaster": make_pbr_mat("Mat_Plaster", "beige_wall_002", tint=(0.82, 0.78, 0.70, 1.0), tint_fac=0.52, normal_strength=0.78, rough_bias=0.06, tex_dim=512),
        "plaster_old": make_pbr_mat("Mat_PlasterOld", "beige_wall_002", tint=(0.58, 0.55, 0.48, 1.0), tint_fac=0.76, normal_strength=0.92, rough_bias=0.10, tex_dim=512),
        "wood_dark": make_pbr_mat("Mat_WoodDark", "dark_planks", tint=(0.58, 0.50, 0.44, 1.0), tint_fac=0.45, normal_strength=0.95, tex_dim=512),
        "wood_pillar_dark": make_pbr_mat("Mat_WoodPillarDark", "chinese_cedar_bark", tint=(0.28, 0.22, 0.18, 1.0), tint_fac=0.78, normal_strength=0.68, tex_dim=512),
        "wood_warm": make_pbr_mat("Mat_WoodWarm", "brown_planks_04", tint=(0.72, 0.58, 0.46, 1.0), tint_fac=0.44, normal_strength=0.90, tex_dim=512),
        "wood_red": make_pbr_mat("Mat_WoodRed", "chinese_cedar_bark", tint=(0.46, 0.12, 0.10, 1.0), tint_fac=0.82, normal_strength=0.62, rough_bias=-0.06, tex_dim=512),
        "bronze": make_pbr_mat("Mat_Bronze", "green_metal_rust", tint=(0.78, 0.66, 0.42, 1.0), tint_fac=0.55, metallic=0.78, normal_strength=0.82, rough_bias=-0.12, tex_dim=512),
        "window": make_solid_mat("Mat_PaperWindow", (0.94, 0.80, 0.54, 1.0), roughness=0.75, emission=((1.0, 0.72, 0.38, 1.0), 1.05)),
        "lantern_glow": make_solid_mat("Mat_LanternGlow", (0.98, 0.74, 0.40, 1.0), roughness=0.58, emission=((1.0, 0.62, 0.22, 1.0), 2.1)),
        "banner_red": make_solid_mat("Mat_BannerRed", (0.48, 0.08, 0.07, 1.0), roughness=0.84),
        "bamboo_green": make_solid_mat("Mat_BambooArch", (0.20, 0.36, 0.15, 1.0), roughness=0.46),
        "ember": make_solid_mat("Mat_EmberGlow", (0.95, 0.34, 0.08, 1.0), roughness=0.60, emission=((1.0, 0.38, 0.08, 1.0), 3.2)),
    }


class ArchBuilder:
    def __init__(self, palette):
        self.palette = palette
        self.mat_keys = list(palette.keys())
        self.mat_idx = {k: i for i, k in enumerate(self.mat_keys)}
        self.bm = bmesh.new()
        self.uv_layer = self.bm.loops.layers.uv.new("UVMap")

    def _assign_uv(self, face, uv_scale=0.55, uv_mode="box", rot_deg=0.0):
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        ang = math.radians(rot_deg)
        ca, sa = math.cos(ang), math.sin(ang)
        for loop in face.loops:
            p = loop.vert.co
            if uv_mode == "roof_y":
                u = p.x * uv_scale
                v = math.hypot(p.y, p.z) * uv_scale
            elif uv_mode == "roof_rad":
                r = math.hypot(p.x, p.y)
                a = math.atan2(p.y, p.x)
                u = a * r * 0.45 * uv_scale
                v = (r + p.z * 0.6) * uv_scale
            elif uv_mode == "pillar_z":
                u = p.z * uv_scale
                v = math.atan2(p.y, p.x) * 0.25 + (p.x + p.y) * 0.35
            elif az >= ax and az >= ay:
                u, v = p.x * uv_scale, p.y * uv_scale
            elif ax >= ay:
                u, v = p.y * uv_scale, p.z * uv_scale
            else:
                u, v = p.x * uv_scale, p.z * uv_scale
            if abs(rot_deg) > 0.1:
                u, v = u * ca - v * sa, u * sa + v * ca
            loop[self.uv_layer].uv = (u, v)

    def _finish_faces(self, faces, mat_key, smooth=False, uv_scale=0.55, uv_mode="box"):
        idx = self.mat_idx[mat_key]
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        self.bm.normal_update()
        for f in faces:
            f.material_index = idx
            f.smooth = smooth
            self._assign_uv(f, uv_scale=uv_scale, uv_mode=uv_mode)

    def box(self, center, size, mat_key, rot_deg=(0.0, 0.0, 0.0), bevel=0.0, uv_scale=0.55, uv_mode="box", smooth=False):
        sx, sy, sz = size
        mat = (
            mathutils.Matrix.Translation(center)
            @ mathutils.Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
            @ mathutils.Matrix.Diagonal((sx, sy, sz, 1.0))
        )
        ret = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        verts = ret["verts"]
        faces = list({f for v in verts for f in v.link_faces})
        if bevel > 0.002:
            edges = list({e for f in faces for e in f.edges})
            res = bmesh.ops.bevel(self.bm, geom=edges, offset=bevel, segments=1, affect="EDGES")
            bverts = [v for v in res.get("verts", []) if v.is_valid]
            faces = list({f for v in bverts for f in v.link_faces if f.is_valid} | {f for f in res.get("faces", []) if f.is_valid})
        self._finish_faces(faces, mat_key, smooth=smooth, uv_scale=uv_scale, uv_mode=uv_mode)
        return faces

    def cylinder(self, center, r_bot, r_top, height, segs, mat_key, rot_deg=(0.0, 0.0, 0.0), uv_scale=0.75, uv_mode="pillar_z", smooth=True):
        mat = (
            mathutils.Matrix.Translation(center)
            @ mathutils.Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
        )
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segs,
            radius1=r_bot,
            radius2=r_top,
            depth=height,
            matrix=mat,
        )
        verts = ret["verts"]
        faces = list({f for v in verts for f in v.link_faces})
        self._finish_faces(faces, mat_key, smooth=smooth, uv_scale=uv_scale, uv_mode=uv_mode)
        return faces

    def sphere(self, center, radius, mat_key, scale_xyz=(1.0, 1.0, 1.0), segs=12, rings=8):
        mat = (
            mathutils.Matrix.Translation(center)
            @ mathutils.Matrix.Diagonal((scale_xyz[0], scale_xyz[1], scale_xyz[2], 1.0))
        )
        ret = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=radius, matrix=mat)
        verts = ret["verts"]
        faces = list({f for v in verts for f in v.link_faces})
        self._finish_faces(faces, mat_key, smooth=True, uv_scale=1.0, uv_mode="pillar_z")
        return faces

    def tube_path(self, pts, radii, segs, mat_key, cap_ends=True, uv_scale=0.75):
        rings = []
        n = len(pts)
        prev_r = mathutils.Vector((1.0, 0.0, 0.0))
        for i, pt in enumerate(pts):
            p = mathutils.Vector(pt)
            if i == 0:
                tang = (mathutils.Vector(pts[1]) - p).normalized()
            elif i == n - 1:
                tang = (p - mathutils.Vector(pts[i - 1])).normalized()
            else:
                tang = (mathutils.Vector(pts[i + 1]) - mathutils.Vector(pts[i - 1])).normalized()
            right = tang.cross(mathutils.Vector((0.0, 0.0, 1.0)))
            if right.length < 1e-4:
                right = tang.cross(mathutils.Vector((0.0, 1.0, 0.0)))
            if right.length < 1e-4:
                right = prev_r
            else:
                right.normalize()
            prev_r = right
            fwd = right.cross(tang).normalized()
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
                faces.append(self.bm.faces.new((rings[i][s], rings[i][s2], rings[i + 1][s2], rings[i + 1][s])))
        if cap_ends:
            faces.append(self.bm.faces.new(list(reversed(rings[0]))))
            faces.append(self.bm.faces.new(rings[-1]))
        self._finish_faces(faces, mat_key, smooth=True, uv_scale=uv_scale, uv_mode="pillar_z")
        return faces

    def lantern_silk_ribbed(self, center, scale=1.0):
        cx, cy, cz = center
        self.cylinder((cx, cy, cz + 0.13 * scale), 0.011 * scale, 0.011 * scale, 0.24 * scale, 6, "wood_pillar_dark")
        self.cylinder((cx, cy, cz + 0.055 * scale), 0.08 * scale, 0.105 * scale, 0.045 * scale, 10, "bronze")
        # Ribbed lantern body
        self.sphere((cx, cy, cz - 0.12 * scale), 0.165 * scale, "lantern_glow", scale_xyz=(0.95, 0.95, 1.15), segs=12, rings=8)
        for ri in range(4):
            ang = ri * 45.0
            self.cylinder((cx, cy, cz - 0.12 * scale), 0.168 * scale, 0.168 * scale, 0.016 * scale, 12, "wood_dark", rot_deg=(0.0, 90.0, ang), smooth=False)
        self.cylinder((cx, cy, cz - 0.30 * scale), 0.085 * scale, 0.055 * scale, 0.045 * scale, 10, "bronze")
        # Flowing crimson tassel
        self.cylinder((cx, cy, cz - 0.37 * scale), 0.025 * scale, 0.018 * scale, 0.04 * scale, 8, "bronze")
        self.cylinder((cx, cy, cz - 0.45 * scale), 0.016 * scale, 0.048 * scale, 0.17 * scale, 8, "banner_red")

    def dougong_bracket_set(self, center, rot_z_deg=0.0, scale=1.0, mat_key="wood_red", cap_key="wood_dark"):
        """3-tier stepped Chinese dougong bracket cluster (斗 + 栱 + 昂)."""
        rot_m = mathutils.Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
        base = mathutils.Vector(center)

        def p_box(local_p, sz, mkey):
            wp = base + (rot_m @ (mathutils.Vector(local_p) * scale))
            self.box(tuple(wp), (sz[0] * scale, sz[1] * scale, sz[2] * scale), mkey, rot_deg=(0.0, 0.0, rot_z_deg), bevel=0.008 * scale)

        p_box((0.0, 0.0, 0.0), (0.28, 0.28, 0.12), mat_key)        # LuDou bearing block
        p_box((0.0, -0.06, 0.10), (0.48, 0.20, 0.09), cap_key)     # HuaGong lower arm
        p_box((0.0, -0.14, 0.18), (0.66, 0.24, 0.09), mat_key)     # Upper LingGong cross-arm
        p_box((0.0, -0.20, 0.26), (0.34, 0.42, 0.08), cap_key)     # Cantilevered Ang tip

    def balustrade_section(self, p0, p1, rail_h=0.82, posts=2, mat_post="stone", mat_panel="stone", lotus_finial=True):
        v0 = mathutils.Vector(p0)
        v1 = mathutils.Vector(p1)
        delta = v1 - v0
        length = math.hypot(delta.x, delta.y)
        if length < 0.2:
            return
        yaw = math.degrees(math.atan2(delta.y, delta.x))
        mid = (v0 + v1) * 0.5
        # Bottom curb + waisted carved rail panel + top handrail
        self.box((mid.x, mid.y, mid.z + 0.08), (length, 0.16, 0.16), mat_panel, rot_deg=(0.0, 0.0, yaw), bevel=0.01)
        self.box((mid.x, mid.y, mid.z + rail_h * 0.50), (length - 0.10, 0.09, rail_h * 0.52), mat_panel, rot_deg=(0.0, 0.0, yaw))
        self.box((mid.x, mid.y, mid.z + rail_h), (length + 0.04, 0.15, 0.10), mat_panel, rot_deg=(0.0, 0.0, yaw), bevel=0.012)
        for pi in range(posts):
            t = pi / float(max(1, posts - 1)) if posts > 1 else 0.5
            pp = v0.lerp(v1, t)
            self.box((pp.x, pp.y, pp.z + rail_h * 0.55), (0.20, 0.20, rail_h * 1.10), mat_post, rot_deg=(0.0, 0.0, yaw), bevel=0.015)
            if lotus_finial:
                self.cylinder((pp.x, pp.y, pp.z + rail_h * 1.15), 0.095, 0.045, 0.13, 8, "brick")
                self.sphere((pp.x, pp.y, pp.z + rail_h * 1.24), 0.065, mat_post, segs=8, rings=6)

    def roof_swept_hip_gable(self, width, depth, base_z, ridge_h, overhang=0.72, mat_key="roof", ridge_key="roof_ridge", trim_key="wood_dark"):
        """Authentic Chinese catenary roof (歇山/硬山) with concave slope, flaring corner tips, 3D barrel-tile ribs, and chiwen finials."""
        hw = width * 0.5 + overhang
        hd = depth * 0.5 + overhang
        ny = 7
        nx = 14

        def surf_pos(fx, v, side_y):
            u = abs(fx)
            flare_x = 1.0 + 0.075 * (u ** 3.0) * (v ** 2.2)
            flare_y = 1.0 + 0.060 * (u ** 3.0) * (v ** 2.2)
            x_pos = fx * hw * flare_x
            y_pos = side_y * (v * hd) * flare_y
            sag = 1.0 - v
            slope = (sag ** 1.50) * ridge_h
            corner_kick = 0.32 * (max(0.0, u - 0.45) / 0.55) ** 2.0 * (max(0.0, v - 0.48) / 0.52) ** 2.0
            zt = base_z + slope + corner_kick
            return x_pos, y_pos, zt

        thick = 0.09
        for side_y in (-1.0, 1.0):
            top_grid, bot_grid = [], []
            for iy in range(ny + 1):
                v = iy / float(ny)
                rt, rb = [], []
                for ix in range(nx + 1):
                    fx = -1.0 + 2.0 * (ix / float(nx))
                    xp, yp, zt = surf_pos(fx, v, side_y)
                    rt.append(self.bm.verts.new((xp, yp, zt)))
                    rb.append(self.bm.verts.new((xp, yp, zt - thick)))
                top_grid.append(rt)
                bot_grid.append(rb)
            roof_faces = []
            for iy in range(ny):
                for ix in range(nx):
                    roof_faces.append(self.bm.faces.new((top_grid[iy][ix], top_grid[iy][ix + 1], top_grid[iy + 1][ix + 1], top_grid[iy + 1][ix])))
                    roof_faces.append(self.bm.faces.new((bot_grid[iy][ix], bot_grid[iy + 1][ix], bot_grid[iy + 1][ix + 1], bot_grid[iy][ix + 1])))
            for ix in range(nx):
                roof_faces.append(self.bm.faces.new((top_grid[ny][ix], top_grid[ny][ix + 1], bot_grid[ny][ix + 1], bot_grid[ny][ix])))
            for iy in range(ny):
                roof_faces.append(self.bm.faces.new((top_grid[iy][0], top_grid[iy + 1][0], bot_grid[iy + 1][0], bot_grid[iy][0])))
                roof_faces.append(self.bm.faces.new((top_grid[iy][nx], bot_grid[iy][nx], bot_grid[iy + 1][nx], top_grid[iy + 1][nx])))
            self._finish_faces(roof_faces, mat_key, smooth=True, uv_scale=0.72, uv_mode="roof_y")

            # 3D curved barrel-tile ribs (筒瓦瓦垄) along roof slope
            rib_count = max(7, int(hw * 2.0 / 0.62))
            for ri in range(rib_count):
                fx = -0.94 + (ri / float(max(1, rib_count - 1))) * 1.88
                r_pts = []
                for iy in range(ny + 1):
                    xp, yp, zt = surf_pos(fx, iy / float(ny), side_y)
                    r_pts.append((xp, yp, zt + 0.032))
                self.tube_path(r_pts, [0.032] * len(r_pts), 5, ridge_key if ri in (0, rib_count - 1) else mat_key, cap_ends=True)

        # Ornate main roof ridge (正脊) + Chiwen dragon-fish finials (鸱吻)
        self.box((0.0, 0.0, base_z + ridge_h + 0.11), (hw * 2.05, 0.24, 0.24), ridge_key, bevel=0.025)
        self.box((0.0, 0.0, base_z + ridge_h + 0.25), (hw * 1.98, 0.14, 0.08), "bronze", bevel=0.01)
        for sx in (-1.0, 1.0):
            cx = sx * hw * 1.01
            self.box((cx, 0.0, base_z + ridge_h + 0.30), (0.26, 0.22, 0.38), ridge_key, rot_deg=(0.0, -sx * 18.0, 0.0), bevel=0.025)
            self.sphere((cx + sx * 0.06, 0.0, base_z + ridge_h + 0.50), 0.11, "bronze", segs=8, rings=6)
            # Carved wooden bargeboards (博风板) under gable ends
            self.box((sx * (width * 0.5 + 0.18), 0.0, base_z + ridge_h * 0.48), (0.11, depth * 0.88, 0.18), trim_key, bevel=0.01)
        # Exposed eave rafters (飞椽) under front/back eaves
        n_rafters = max(6, int(hw * 2.0 / 0.52))
        for ri in range(n_rafters):
            rx = -hw * 0.92 + (ri / float(max(1, n_rafters - 1))) * (hw * 1.84)
            for sy in (-1.0, 1.0):
                self.box((rx, sy * (hd - 0.18), base_z - 0.06), (0.065, 0.42, 0.065), trim_key)

    def roof_polygonal_pavilion(self, radius, base_z, ridge_h, sides=6, overhang=0.68, mat_key="roof", ridge_key="roof_ridge", finial_key="bronze"):
        """Authentic polygonal swept pavilion roof (六角/八角重翘攒尖顶) with curved hip ridges & bronze lotus finial."""
        r_eave = radius + overhang
        nr = 6
        segs = sides * 3
        rings_t, rings_b = [], []
        thick = 0.08
        sector = math.tau / float(sides)
        for ir in range(1, nr + 1):
            t = ir / float(nr)
            rt, rb = [], []
            for iseg in range(segs):
                a = (iseg / float(segs)) * math.tau + sector * 0.5
                # Polygonal flat edges between hip ribs
                local_a = ((a - sector * 0.5) % sector) - sector * 0.5
                poly_scale = math.cos(sector * 0.5) / max(0.35, math.cos(local_a))
                rib_factor = max(0.0, 1.0 - abs(local_a) / (sector * 0.5))
                flare = 1.0 + 0.09 * (t ** 2.4) * (1.0 - rib_factor)
                kick = 0.34 * (t ** 2.3) * ((1.0 - rib_factor) ** 1.3)
                rad_here = r_eave * t * poly_scale * flare
                px = math.cos(a) * rad_here
                py = math.sin(a) * rad_here
                zt = base_z + ((1.0 - t) ** 1.48) * ridge_h + kick
                rt.append(self.bm.verts.new((px, py, zt)))
                rb.append(self.bm.verts.new((px, py, zt - thick)))
            rings_t.append(rt)
            rings_b.append(rb)
        apex_t = self.bm.verts.new((0.0, 0.0, base_z + ridge_h))
        apex_b = self.bm.verts.new((0.0, 0.0, base_z + ridge_h - thick))

        faces = []
        for iseg in range(segs):
            s2 = (iseg + 1) % segs
            faces.append(self.bm.faces.new((apex_t, rings_t[0][iseg], rings_t[0][s2])))
            faces.append(self.bm.faces.new((apex_b, rings_b[0][s2], rings_b[0][iseg])))
        for ir in range(nr - 1):
            for iseg in range(segs):
                s2 = (iseg + 1) % segs
                faces.append(self.bm.faces.new((rings_t[ir][iseg], rings_t[ir + 1][iseg], rings_t[ir + 1][s2], rings_t[ir][s2])))
                faces.append(self.bm.faces.new((rings_b[ir][iseg], rings_b[ir][s2], rings_b[ir + 1][s2], rings_b[ir + 1][iseg])))
        for iseg in range(segs):
            s2 = (iseg + 1) % segs
            faces.append(self.bm.faces.new((rings_t[-1][iseg], rings_b[-1][iseg], rings_b[-1][s2], rings_t[-1][s2])))
        self._finish_faces(faces, mat_key, smooth=True, uv_scale=0.68, uv_mode="roof_rad")

        # Sweeping hip ridge ribs radiating from apex to every corner tip (垂脊)
        for ci in range(sides):
            idx_corner = ci * 3
            c_pts = [(0.0, 0.0, base_z + ridge_h + 0.04)]
            for ir in range(nr):
                v = rings_t[ir][idx_corner].co
                c_pts.append((v.x, v.y, v.z + 0.045))
            self.tube_path(c_pts, [0.055 - 0.004 * k for k in range(len(c_pts))], 6, ridge_key, cap_ends=True)

        # Tiered bronze lotus finial (莲花宝顶)
        fz = base_z + ridge_h
        self.cylinder((0.0, 0.0, fz + 0.12), 0.22, 0.15, 0.16, 12, finial_key)
        self.sphere((0.0, 0.0, fz + 0.28), 0.14, finial_key, scale_xyz=(1.0, 1.0, 1.25), segs=12, rings=8)
        self.cylinder((0.0, 0.0, fz + 0.48), 0.07, 0.015, 0.26, 10, finial_key)

    def window_lattice_ornate(self, center, size, facing="front"):
        w, h = size
        yaw = 0.0 if facing == "front" else (180.0 if facing == "back" else (90.0 if facing == "left" else -90.0))
        rot_m = mathutils.Matrix.Rotation(math.radians(yaw), 4, "Z")
        base = mathutils.Vector(center)

        def place(local_off, sz, mkey, r_extra=0.0):
            wp = base + (rot_m @ mathutils.Vector(local_off))
            self.box(tuple(wp), sz, mkey, rot_deg=(0.0, r_extra, yaw))

        place((0.0, 0.0, 0.0), (w + 0.14, 0.12, h + 0.14), "wood_dark")
        place((0.0, -0.025, 0.0), (w, 0.04, h), "window")
        for dx in (-w * 0.28, 0.0, w * 0.28):
            place((dx, -0.052, 0.0), (0.04, 0.05, h), "wood_dark")
        for dz in (-h * 0.26, 0.0, h * 0.26):
            place((0.0, -0.052, dz), (w, 0.05, 0.04), "wood_dark")
        # Diamond center fretwork motif
        place((0.0, -0.056, 0.0), (min(w, h) * 0.42, 0.04, min(w, h) * 0.42), "wood_red", r_extra=45.0)

    def door_double_ornate(self, center, w=1.52, h=2.18, mat_leaf="wood_dark"):
        cx, cy, cz = center
        self.box((cx, cy, cz), (w + 0.22, 0.20, h + 0.14), "wood_dark", bevel=0.012)
        for sx in (-1.0, 1.0):
            lx = cx + sx * w * 0.255
            self.box((lx, cy - 0.03, cz - 0.02), (w * 0.46, 0.10, h - 0.08), mat_leaf, bevel=0.012)
            # Upper lattice grille + lower carved panel + bronze studs & knockers
            self.box((lx, cy - 0.08, cz + h * 0.18), (w * 0.34, 0.03, h * 0.36), "window")
            self.box((lx, cy - 0.095, cz + h * 0.18), (w * 0.34, 0.03, 0.035), "wood_dark")
            self.box((lx, cy - 0.095, cz + h * 0.18), (0.035, 0.03, h * 0.36), "wood_dark")
            self.cylinder((cx + sx * 0.14, cy - 0.105, cz - 0.10), 0.06, 0.06, 0.03, 10, "bronze", rot_deg=(90.0, 0.0, 0.0))


def begin_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    pal = create_material_palette()
    return pal, ArchBuilder(pal)


def export_arch(ab, filename, obj_name, zero_z=True):
    mesh = bpy.data.meshes.new(obj_name + "_Mesh")
    ab.bm.to_mesh(mesh)
    ab.bm.free()
    for k in ab.mat_keys:
        mesh.materials.append(ab.palette[k])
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

    # Prune unused material slots AND all orphan images/materials to keep GLB compact!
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

    out_path = os.path.join(OUT_BUILDINGS, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_image_quality=80,
        export_apply=True,
    )
    pts = [v.co for v in mesh.vertices]
    w = max(p.x for p in pts) - min(p.x for p in pts)
    d = max(p.y for p in pts) - min(p.y for p in pts)
    h = max(p.z for p in pts) - min(p.z for p in pts)
    print(f"ARCH {filename} | {w:.2f}x{d:.2f}x{h:.2f}m | polys={len(mesh.polygons)} | mats={len(mesh.materials)} | {os.path.getsize(out_path)//1024} KB")


def build_cottage():
    _pal, ab = begin_scene()
    w, d, wall_h, plinth = 5.6, 4.3, 2.85, 0.38
    ab.box((0.0, 0.0, plinth * 0.5), (w + 0.9, d + 1.0, plinth), "stone", bevel=0.025)
    # Stone entry steps with cheek blocks
    for si in range(2):
        ab.box((0.0, -d * 0.5 - 0.58 - si * 0.28, 0.24 - si * 0.14), (2.1, 0.32, 0.14), "stone", bevel=0.012)
    for sx in (-1.15, 1.15):
        ab.box((sx, -d * 0.5 - 0.72, 0.18), (0.20, 0.65, 0.36), "brick", bevel=0.015)
    ab.box((0.0, 0.0, plinth + 0.44), (w - 0.10, d - 0.10, 0.88), "brick")
    ab.box((0.0, 0.0, plinth + 0.88 + (wall_h - 0.88) * 0.5), (w - 0.14, d - 0.14, wall_h - 0.88), "plaster")
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            ab.box((sx * (w * 0.5 - 0.04), sy * (d * 0.5 - 0.04), plinth + 0.08), (0.34, 0.34, 0.16), "stone")
            ab.cylinder((sx * (w * 0.5 - 0.04), sy * (d * 0.5 - 0.04), plinth + wall_h * 0.5), 0.125, 0.115, wall_h, 10, "wood_dark")
        ab.box((sx * (w * 0.5 - 0.03), 0.0, plinth + wall_h - 0.10), (0.18, d + 0.14, 0.22), "wood_dark")
    for sy in (-1.0, 1.0):
        ab.box((0.0, sy * (d * 0.5 - 0.03), plinth + wall_h - 0.10), (w + 0.16, 0.18, 0.22), "wood_dark")
    for bx in (-1.65, 0.0, 1.65):
        ab.dougong_bracket_set((bx, -d * 0.5 - 0.02, plinth + wall_h - 0.14), rot_z_deg=0.0, scale=0.82, mat_key="wood_warm")
    ab.door_double_ornate((0.0, -d * 0.5 + 0.02, plinth + 1.08), w=1.46, h=2.16, mat_leaf="wood_warm")
    for sx in (-1.0, 1.0):
        ab.window_lattice_ornate((sx * 1.72, -d * 0.5 + 0.02, plinth + 1.42), (0.90, 1.02), "front")
        ab.window_lattice_ornate((sx * (w * 0.5 - 0.03), 0.0, plinth + 1.42), (0.96, 1.02), "left" if sx < 0 else "right")
        ab.lantern_silk_ribbed((sx * 1.12, -d * 0.5 - 0.44, plinth + wall_h - 0.12), scale=0.82)
    ab.roof_swept_hip_gable(w, d, plinth + wall_h, ridge_h=1.52, overhang=0.72)
    export_arch(ab, "wuxia_cottage.glb", "WuxiaCottage")


def build_hall():
    _pal, ab = begin_scene()
    w, d, wall_h, plinth = 8.4, 5.6, 3.35, 0.48
    # Two-tier Xumi terrace + stone stairs & balustrade wings
    ab.box((0.0, 0.0, plinth * 0.30), (w + 1.4, d + 1.6, plinth * 0.60), "stone", bevel=0.025)
    ab.box((0.0, 0.0, plinth * 0.80), (w + 0.7, d + 1.0, plinth * 0.40), "stone", bevel=0.025)
    for si in range(3):
        ab.box((0.0, -d * 0.5 - 0.58 - si * 0.30, 0.36 - si * 0.14), (3.1, 0.34, 0.14), "stone", bevel=0.012)
    ab.balustrade_section((-4.4, -d * 0.5 - 0.42, plinth), (-1.7, -d * 0.5 - 0.42, plinth), rail_h=0.68, posts=3)
    ab.balustrade_section((1.7, -d * 0.5 - 0.42, plinth), (4.4, -d * 0.5 - 0.42, plinth), rail_h=0.68, posts=3)

    hall_y = 0.38
    hall_d = d - 0.90
    ab.box((0.0, hall_y, plinth + 0.48), (w - 0.14, hall_d, 0.96), "brick")
    ab.box((0.0, hall_y, plinth + 0.96 + (wall_h - 0.96) * 0.5), (w - 0.18, hall_d - 0.04, wall_h - 0.96), "plaster")
    for px in (-w * 0.5 + 0.16, -1.45, 1.45, w * 0.5 - 0.16):
        ab.cylinder((px, -d * 0.5 + 0.06, plinth + 0.10), 0.24, 0.20, 0.20, 12, "stone")
        ab.cylinder((px, -d * 0.5 + 0.06, plinth + 0.20 + (wall_h - 0.20) * 0.5), 0.145, 0.135, wall_h - 0.20, 12, "wood_red")
        ab.dougong_bracket_set((px, -d * 0.5 + 0.02, plinth + wall_h - 0.12), rot_z_deg=0.0, scale=0.95)
    for px in (-w * 0.5 + 0.12, w * 0.5 - 0.12):
        ab.cylinder((px, d * 0.5 - 0.12, plinth + wall_h * 0.5), 0.145, 0.135, wall_h, 12, "wood_red")
    for sy_beam in (-d * 0.5 + 0.06, d * 0.5 - 0.12):
        ab.box((0.0, sy_beam, plinth + wall_h - 0.12), (w + 0.25, 0.24, 0.24), "wood_dark")
    # Ornate wooden front plaque
    ab.box((0.0, -d * 0.5 - 0.12, plinth + wall_h - 0.36), (1.9, 0.10, 0.62), "wood_dark", bevel=0.015)
    ab.box((0.0, -d * 0.5 - 0.17, plinth + wall_h - 0.36), (1.72, 0.03, 0.46), "wood_red")
    front_wall_y = hall_y - hall_d * 0.5
    ab.door_double_ornate((0.0, front_wall_y + 0.02, plinth + 1.15), w=1.74, h=2.30, mat_leaf="wood_red")
    for sx in (-1.0, 1.0):
        ab.window_lattice_ornate((sx * 2.65, front_wall_y + 0.02, plinth + 1.52), (1.42, 1.22), "front")
        ab.window_lattice_ornate((sx * (w * 0.5 - 0.08), hall_y, plinth + 1.52), (1.40, 1.22), "left" if sx < 0 else "right")
        ab.lantern_silk_ribbed((sx * 2.20, -d * 0.5 - 0.46, plinth + wall_h - 0.10), scale=0.95)
    ab.roof_swept_hip_gable(w, d, plinth + wall_h, ridge_h=1.95, overhang=0.84)
    export_arch(ab, "wuxia_hall.glb", "WuxiaHall")


def build_bamboo_pavilion():
    _pal, ab = begin_scene()
    # Authentic hexagonal swept flying-eave pavilion (六角飞檐听竹亭)
    r_plinth = 2.55
    r_col = 2.05
    plinth_h = 0.34
    col_h = 2.90
    sides = 6

    # Stepped hexagonal stone terrace + carved front stair (-Y)
    ab.cylinder((0.0, 0.0, plinth_h * 0.35), r_plinth + 0.35, r_plinth + 0.25, plinth_h * 0.70, sides, "brick")
    ab.cylinder((0.0, 0.0, plinth_h * 0.85), r_plinth, r_plinth - 0.04, plinth_h * 0.30, sides, "stone")
    for si in range(2):
        ab.box((0.0, -r_plinth + 0.05 - si * 0.30, 0.22 - si * 0.12), (1.55, 0.34, 0.12), "stone", bevel=0.01)

    pts = []
    for i in range(sides):
        # Rotate by 30 deg so flat entrance edge faces straight toward -Y (front)
        a = math.radians(-90.0 - 30.0 + i * 60.0)
        pts.append((math.cos(a) * r_col, math.sin(a) * r_col))

    for i in range(sides):
        px, py = pts[i]
        yaw = math.degrees(math.atan2(py, px)) + 90.0
        ab.cylinder((px, py, plinth_h + 0.08), 0.19, 0.16, 0.16, 8, "stone")
        ab.cylinder((px, py, plinth_h + 0.16 + (col_h - 0.16) * 0.5), 0.115, 0.102, col_h - 0.16, 10, "wood_red")
        ab.dougong_bracket_set((px, py, plinth_h + col_h - 0.12), rot_z_deg=yaw, scale=0.82)

    # Ring tie beams + curved Meirenkao bench railings (leave side 0 facing -Y open as entry!)
    for i in range(sides):
        p0 = pts[i]
        p1 = pts[(i + 1) % sides]
        mid_x, mid_y = 0.5 * (p0[0] + p1[0]), 0.5 * (p0[1] + p1[1])
        seg_l = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
        yaw = math.degrees(math.atan2(p1[1] - p0[1], p1[0] - p0[0]))
        ab.box((mid_x, mid_y, plinth_h + col_h - 0.08), (seg_l + 0.16, 0.16, 0.18), "wood_dark", rot_deg=(0.0, 0.0, yaw))
        # Carved fretwork apron under beam
        ab.box((mid_x, mid_y, plinth_h + col_h - 0.26), (seg_l - 0.22, 0.06, 0.16), "wood_warm", rot_deg=(0.0, 0.0, yaw))
        if i != 0:
            # Meirenkao seat & leaned backrest
            nx, ny = math.cos(math.radians(yaw - 90.0)), math.sin(math.radians(yaw - 90.0))
            ab.box((mid_x + nx * 0.08, mid_y + ny * 0.08, plinth_h + 0.40), (seg_l - 0.16, 0.40, 0.09), "wood_warm", rot_deg=(0.0, 0.0, yaw), bevel=0.01)
            ab.box((mid_x + nx * 0.26, mid_y + ny * 0.26, plinth_h + 0.72), (seg_l - 0.16, 0.08, 0.44), "bamboo_green", rot_deg=(0.0, 0.0, yaw), bevel=0.01)
        else:
            # Wooden plaque "听竹" header frame on front beam
            ab.box((mid_x, mid_y - 0.10, plinth_h + col_h - 0.22), (1.15, 0.08, 0.40), "wood_dark", bevel=0.012)
            ab.box((mid_x, mid_y - 0.13, plinth_h + col_h - 0.22), (0.98, 0.03, 0.28), "bronze")

    ab.lantern_silk_ribbed((0.0, 0.0, plinth_h + col_h - 0.28), scale=0.88)
    ab.roof_polygonal_pavilion(r_col, plinth_h + col_h, ridge_h=1.42, sides=6, overhang=0.78)
    export_arch(ab, "wuxia_bamboo_pavilion.glb", "WuxiaBambooPavilion")


def build_village_gate():
    _pal, ab = begin_scene()
    ab.box((-3.3, 0.0, 0.18), (2.7, 2.2, 0.36), "stone", bevel=0.025)
    ab.box((+3.3, 0.0, 0.18), (2.7, 2.2, 0.36), "stone", bevel=0.025)
    for x, h in ((-4.3, 3.45), (-2.1, 4.45), (2.1, 4.45), (4.3, 3.45)):
        ab.box((x, 0.0, 0.45), (0.62, 0.78, 0.34), "stone", bevel=0.025)
        ab.cylinder((x, 0.0, 0.65), 0.25, 0.25, 0.42, 12, "brick", rot_deg=(0.0, 90.0, 0.0))
        ab.cylinder((x, 0.0, 0.34 + h * 0.5), 0.20, 0.175, h, 12, "wood_red", uv_mode="pillar_z")
    ab.box((0.0, 0.0, 3.60), (4.7, 0.28, 0.26), "wood_red")
    ab.box((0.0, 0.0, 4.24), (4.6, 0.26, 0.24), "wood_dark")
    for dx in (-1.4, -0.48, 0.48, 1.4):
        ab.dougong_bracket_set((dx, 0.0, 4.30), rot_z_deg=0.0, scale=0.86)
    ab.box((0.0, -0.18, 3.92), (2.15, 0.12, 0.74), "wood_dark", bevel=0.02)
    ab.box((0.0, -0.22, 4.30), (2.22, 0.12, 0.06), "bronze")
    ab.box((0.0, -0.22, 3.54), (2.22, 0.12, 0.06), "bronze")
    ab.roof_swept_hip_gable(4.7, 1.9, 4.56, ridge_h=1.35, overhang=0.66)
    for sx in (-1.0, 1.0):
        ab.box((sx * 3.2, 0.0, 3.12), (2.5, 0.24, 0.22), "wood_red")
        ab.box((sx * 3.2, 0.0, 3.52), (2.4, 0.22, 0.20), "wood_dark")
        ab.dougong_bracket_set((sx * 3.2, 0.0, 3.58), rot_z_deg=0.0, scale=0.72)
        # Side mini-roof with real concave sweep
        for sy_f in (-1.0, 1.0):
            ab.box((sx * 3.28, sy_f * 0.44, 3.84), (2.8, 1.05, 0.09), "roof", rot_deg=(sy_f * 24.0, -sx * 4.0, 0.0), uv_mode="roof_y")
        ab.box((sx * 3.28, 0.0, 4.08), (2.88, 0.20, 0.18), "roof_ridge", bevel=0.02)
        ab.lantern_silk_ribbed((sx * 1.48, -0.34, 3.38), scale=0.95)
        ab.lantern_silk_ribbed((sx * 3.25, -0.28, 2.94), scale=0.82)
    export_arch(ab, "wuxia_village_gate.glb", "WuxiaVillageGate")


def build_mountain_gate():
    _pal, ab = begin_scene()
    for sx in (-1.0, 1.0):
        ab.box((sx * 4.25, 0.0, 1.80), (4.3, 4.2, 3.60), "stone", bevel=0.04, uv_scale=0.38)
        ab.box((sx * 4.25, 0.0, 0.45), (4.48, 4.38, 0.90), "brick", bevel=0.03, uv_scale=0.45)
    ab.box((0.0, 0.0, 3.55), (4.6, 4.15, 0.90), "stone", bevel=0.03, uv_scale=0.40)
    ab.box((0.0, 0.0, 3.80), (13.0, 4.42, 0.42), "stone", bevel=0.03, uv_scale=0.40)
    arch_segs = 13
    for i in range(arch_segs):
        a = math.pi * (i + 0.5) / arch_segs
        ax = math.cos(a) * 2.05
        az = 1.45 + math.sin(a) * 1.68
        deg = math.degrees(a) - 90.0
        ab.box((ax, 0.0, az), (0.64, 4.28, 0.36), "brick", rot_deg=(0.0, -deg, 0.0), bevel=0.02)
    for sy in (-1.92, 1.92):
        for bx in (-5.6, -4.4, -3.2, -2.0, -0.8, 0.8, 2.0, 3.2, 4.4, 5.6):
            ab.box((bx, sy, 4.35), (0.78, 0.34, 0.70), "stone", bevel=0.02)
    tw, td, th, base = 7.4, 3.1, 2.65, 4.00
    ab.box((0.0, 0.0, base + 0.14), (tw + 0.6, td + 0.5, 0.28), "brick")
    for px in (-tw * 0.46, -1.25, 1.25, tw * 0.46):
        for py in (-td * 0.45, td * 0.45):
            ab.cylinder((px, py, base + 0.28 + th * 0.5), 0.145, 0.135, th, 10, "wood_red")
            ab.dougong_bracket_set((px, py, base + 0.28 + th - 0.12), rot_z_deg=0.0 if py < 0 else 180.0, scale=0.82)
    ab.box((0.0, 0.0, base + 0.28 + th * 0.52), (tw - 0.5, td - 0.5, th * 0.92), "wood_dark")
    for sx in (-2.2, 0.0, 2.2):
        ab.window_lattice_ornate((sx, -td * 0.5 + 0.22, base + 0.28 + th * 0.50), (0.95, 0.85), "front")
    ab.box((0.0, -td * 0.5 - 0.02, base + 0.28 + th - 0.10), (tw + 0.25, 0.22, 0.22), "wood_red")
    ab.box((0.0, +td * 0.5 + 0.02, base + 0.28 + th - 0.10), (tw + 0.25, 0.22, 0.22), "wood_red")
    ab.roof_swept_hip_gable(tw, td, base + 0.28 + th, ridge_h=1.55, overhang=0.76)
    export_arch(ab, "wuxia_mountain_gate.glb", "WuxiaMountainGate")


def build_waystation():
    _pal, ab = begin_scene()
    w, d, h, plinth = 4.6, 4.6, 3.00, 0.38
    ab.box((0.0, 0.0, plinth * 0.5), (w + 0.5, d + 0.5, plinth), "stone", bevel=0.025)
    for si in range(2):
        ab.box((0.0, -d * 0.5 - 0.34 - si * 0.26, 0.22 - si * 0.12), (2.2, 0.32, 0.12), "brick", bevel=0.012)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            ab.box((sx * 1.72, sy * 1.72, plinth + 0.08), (0.44, 0.44, 0.16), "stone")
            ab.cylinder((sx * 1.72, sy * 1.72, plinth + 0.16 + (h - 0.16) * 0.5), 0.135, 0.12, h - 0.16, 12, "wood_red")
            ab.dougong_bracket_set((sx * 1.72, sy * 1.72, plinth + h - 0.12), rot_z_deg=0.0 if sy < 0 else 180.0, scale=0.85)
    ab.box((0.0, +1.72, plinth + 0.42), (3.44, 0.46, 0.12), "wood_warm", bevel=0.01)
    ab.box((0.0, +1.92, plinth + 0.72), (3.44, 0.10, 0.42), "wood_dark")
    for sx in (-1.0, 1.0):
        ab.box((sx * 1.72, 0.0, plinth + 0.42), (0.46, 3.24, 0.12), "wood_warm", bevel=0.01)
        ab.box((sx * 1.92, 0.0, plinth + 0.72), (0.10, 3.24, 0.42), "wood_dark")
    ab.cylinder((0.0, 0.0, plinth + 0.32), 0.16, 0.20, 0.64, 12, "brick")
    ab.cylinder((0.0, 0.0, plinth + 0.69), 0.58, 0.56, 0.10, 14, "stone")
    for sx in (-0.78, 0.78):
        ab.cylinder((sx, -0.10, plinth + 0.20), 0.22, 0.20, 0.40, 10, "brick")
    for sy in (-1.72, 1.72):
        ab.box((0.0, sy, plinth + h - 0.06), (3.9, 0.20, 0.22), "wood_dark")
    for sx in (-1.72, 1.72):
        ab.box((sx, 0.0, plinth + h - 0.06), (0.20, 3.9, 0.22), "wood_dark")
    ab.lantern_silk_ribbed((0.0, 0.0, plinth + h - 0.28), scale=0.85)
    ab.roof_polygonal_pavilion(2.35, plinth + h, ridge_h=1.22, sides=4, overhang=0.78)
    ab.roof_polygonal_pavilion(1.15, plinth + h + 0.96, ridge_h=0.98, sides=4, overhang=0.45)
    export_arch(ab, "wuxia_waystation.glb", "WuxiaWaystation")


def build_shrine():
    _pal, ab = begin_scene()
    ab.box((0.0, 0.0, 0.18), (10.6, 9.8, 0.36), "stone", bevel=0.025, uv_scale=0.38)
    ab.box((0.0, +4.4, 1.38), (8.6, 0.42, 2.38), "plaster_old", bevel=0.02)
    ab.box((0.0, +4.4, 0.56), (8.65, 0.46, 0.80), "brick")
    ab.box((-4.7, +2.0, 1.18), (0.42, 5.2, 1.98), "plaster_old", bevel=0.02)
    ab.box((+4.7, +0.9, 0.85), (0.42, 3.8, 1.32), "brick", bevel=0.02)
    ab.box((-2.8, -4.4, 0.58), (2.8, 0.42, 0.80), "brick")
    ab.box((+3.0, -4.4, 1.00), (3.0, 0.42, 1.64), "plaster_old")
    for px in (-3.2, 3.2):
        ab.cylinder((px, -2.0, 1.74), 0.18, 0.16, 3.1, 10, "wood_dark")
        ab.dougong_bracket_set((px, -2.0, 3.16), rot_z_deg=0.0, scale=0.90)
    ab.box((0.0, -2.0, 3.26), (7.2, 0.24, 0.24), "wood_dark")
    ab.roof_swept_hip_gable(7.2, 4.4, 3.24, ridge_h=1.48, overhang=0.74)
    ab.box((0.0, +2.3, 0.56), (2.5, 1.4, 0.76), "brick", bevel=0.02)
    ab.box((0.0, +2.6, 1.50), (1.05, 0.72, 1.28), "stone", bevel=0.03)
    ab.box((0.0, +1.55, 0.68), (1.65, 0.85, 0.18), "wood_dark")
    ab.cylinder((0.0, +0.85, 0.58), 0.36, 0.30, 0.48, 12, "stone")
    ab.cylinder((0.0, +0.94, 0.90), 0.28, 0.34, 0.36, 12, "bronze")
    ab.sphere((0.0, +0.94, 1.02), 0.18, "ember", scale_xyz=(1.0, 1.0, 0.38))
    ab.box((-1.3, -1.2, 0.48), (4.6, 0.22, 0.22), "wood_dark", rot_deg=(0.0, 8.0, 26.0))
    export_arch(ab, "wuxia_shrine.glb", "WuxiaShrine")


def build_bridge():
    _pal, ab = begin_scene()
    # Authentic Chinese single-arch humpback bridge along X (span = 12.8m, width = 3.2m)
    span, w, segs = 12.8, 3.2, 13
    seg_dx = span / float(segs)
    # Stone abutment piers at both banks
    for sx in (-1.0, 1.0):
        ab.box((sx * (span * 0.49), 0.0, 0.22), (1.45, w + 0.35, 0.90), "brick", bevel=0.02)
    for i in range(segs):
        t = (i + 0.5) / float(segs) - 0.5
        arch_z = 1.25 * math.cos(t * math.pi)
        slope = math.degrees(math.atan2(-1.25 * math.pi * math.sin(t * math.pi) / span, 1.0))
        ab.box((t * span, 0.0, arch_z + 0.30), (seg_dx + 0.14, w, 0.34), "stone", rot_deg=(0.0, -slope, 0.0), bevel=0.015)
        # Arch barrel rib underneath deck
        ab.box((t * span, 0.0, arch_z + 0.05), (seg_dx + 0.16, w - 0.18, 0.26), "brick", rot_deg=(0.0, -slope, 0.0))
        for sy in (-w * 0.44, w * 0.44):
            ab.box((t * span, sy, arch_z + 0.62), (seg_dx + 0.08, 0.12, 0.36), "stone", rot_deg=(0.0, -slope, 0.0))
            ab.box((t * span, sy, arch_z + 0.84), (seg_dx + 0.12, 0.22, 0.14), "brick", rot_deg=(0.0, -slope, 0.0))
    for pi in range(7):
        u = (pi / 6.0) - 0.5
        px = u * (span - 0.8)
        pz = 1.25 * math.cos(u * math.pi)
        for sy in (-w * 0.44, w * 0.44):
            ab.box((px, sy, pz + 0.72), (0.24, 0.24, 0.82), "stone", bevel=0.018)
            ab.cylinder((px, sy, pz + 1.18), 0.11, 0.06, 0.16, 10, "brick")
            ab.sphere((px, sy, pz + 1.28), 0.075, "stone", segs=8, rings=6)
    export_arch(ab, "wuxia_bridge.glb", "WuxiaBridge")


def build_well():
    _pal, ab = begin_scene()
    ab.cylinder((0.0, 0.0, 0.40), 1.04, 0.98, 0.80, 8, "stone", uv_scale=0.75, smooth=False)
    ab.cylinder((0.0, 0.0, 0.82), 1.10, 1.10, 0.12, 8, "brick", uv_scale=0.75, smooth=False)
    for sx in (-0.86, 0.86):
        ab.box((sx, 0.0, 1.18), (0.14, 0.14, 1.88), "wood_dark", bevel=0.012)
        ab.dougong_bracket_set((sx, 0.0, 2.04), rot_z_deg=0.0, scale=0.58)
    ab.box((0.0, 0.0, 2.12), (2.10, 0.18, 0.16), "wood_dark")
    ab.cylinder((0.0, 0.0, 1.48), 0.09, 0.09, 1.76, 10, "wood_warm", rot_deg=(0.0, 90.0, 0.0))
    ab.cylinder((0.18, 0.0, 1.04), 0.16, 0.20, 0.30, 10, "wood_warm")
    ab.cylinder((0.18, 0.0, 1.32), 0.015, 0.015, 0.32, 6, "wood_dark")
    ab.roof_swept_hip_gable(1.90, 1.30, 2.20, ridge_h=0.60, overhang=0.38)
    export_arch(ab, "wuxia_well.glb", "WuxiaWell")


def build_stall():
    _pal, ab = begin_scene()
    w, d = 3.5, 2.1
    for sx in (-1.58, 1.58):
        for sy in (-0.88, 0.88):
            h = 2.08 if sy < 0 else 2.52
            ab.cylinder((sx, sy, h * 0.5), 0.08, 0.072, h, 8, "wood_pillar_dark")
    ab.roof_swept_hip_gable(w, d, 2.26, ridge_h=0.62, overhang=0.40)
    ab.box((0.0, -0.46, 0.44), (w - 0.18, 0.74, 0.88), "wood_warm", bevel=0.012)
    ab.box((0.0, -0.46, 0.90), (w - 0.06, 0.84, 0.08), "wood_dark", bevel=0.01)
    for jx in (-0.98, -0.44, 0.68, 1.08):
        ab.cylinder((jx, -0.48, 1.10), 0.11, 0.145, 0.28, 10, "brick")
        ab.cylinder((jx, -0.48, 1.26), 0.08, 0.06, 0.05, 8, "wood_red")
    ab.box((0.15, -0.52, 1.06), (0.44, 0.34, 0.22), "wood_warm", bevel=0.01)
    # Tall bamboo tea-pennant pole (茶幌) beside stall
    ab.cylinder((1.88, -0.88, 1.55), 0.035, 0.025, 3.10, 6, "bamboo_green")
    ab.box((2.16, -0.88, 2.70), (0.50, 0.025, 0.82), "banner_red")
    for sx in (-1.0, 1.0):
        ab.lantern_silk_ribbed((sx * 1.35, -1.10, 2.05), scale=0.72)
    export_arch(ab, "wuxia_stall.glb", "WuxiaStall")


def build_stone_lantern():
    _pal, ab = begin_scene()
    ab.cylinder((0.0, 0.0, 0.12), 0.50, 0.42, 0.24, 6, "brick", smooth=False)
    ab.cylinder((0.0, 0.0, 0.30), 0.36, 0.28, 0.12, 6, "stone", smooth=False)
    ab.cylinder((0.0, 0.0, 0.80), 0.18, 0.15, 0.90, 6, "stone", smooth=False)
    ab.cylinder((0.0, 0.0, 1.30), 0.28, 0.38, 0.14, 6, "brick", smooth=False)
    for i in range(6):
        a = i * math.tau / 6.0
        ab.box((math.cos(a) * 0.20, math.sin(a) * 0.20, 1.54), (0.06, 0.06, 0.36), "stone", rot_deg=(0.0, 0.0, math.degrees(a)), bevel=0.008)
    ab.cylinder((0.0, 0.0, 1.54), 0.13, 0.13, 0.28, 6, "lantern_glow")
    ab.roof_polygonal_pavilion(0.36, 1.72, ridge_h=0.34, sides=6, overhang=0.14, mat_key="roof", ridge_key="stone", finial_key="brick")
    export_arch(ab, "wuxia_stone_lantern.glb", "WuxiaStoneLantern")


def build_fence():
    _pal, ab = begin_scene()
    span = 2.4
    for sx in (-span * 0.5, 0.0, span * 0.5):
        ab.box((sx, 0.0, 0.12), (0.18, 0.18, 0.24), "stone", bevel=0.015)
        ab.cylinder((sx, 0.0, 0.64), 0.065, 0.058, 1.04, 8, "wood_pillar_dark")
        ab.cylinder((sx, 0.0, 1.19), 0.072, 0.035, 0.07, 8, "bronze")
    for hz in (0.36, 0.88):
        ab.box((0.0, 0.0, hz), (span + 0.06, 0.07, 0.08), "wood_dark", bevel=0.01)
    for i in range(9):
        px = -span * 0.44 + i * (span * 0.88 / 8.0)
        if abs(px) < 0.08:
            continue
        ab.cylinder((px, 0.0, 0.56), 0.026, 0.023, 0.96, 6, "bamboo_green")
    export_arch(ab, "wuxia_fence.glb", "WuxiaFence")


def build_notice_board():
    _pal, ab = begin_scene()
    for sx in (-0.84, 0.84):
        ab.box((sx, 0.0, 0.14), (0.28, 0.32, 0.28), "brick", bevel=0.02)
        ab.cylinder((sx, 0.0, 1.24), 0.088, 0.078, 2.06, 8, "wood_pillar_dark")
    ab.box((0.0, 0.0, 1.48), (1.78, 0.10, 1.08), "wood_dark", bevel=0.015)
    ab.box((0.0, -0.055, 1.48), (1.50, 0.03, 0.82), "plaster", bevel=0.005)
    ab.box((-0.34, -0.075, 1.50), (0.50, 0.02, 0.62), "plaster_old")
    ab.box((+0.36, -0.075, 1.46), (0.48, 0.02, 0.56), "plaster")
    ab.box((0.0, 0.0, 2.04), (1.94, 0.20, 0.14), "wood_red")
    ab.roof_swept_hip_gable(1.92, 0.68, 2.12, ridge_h=0.45, overhang=0.28)
    export_arch(ab, "wuxia_notice_board.glb", "WuxiaNoticeBoard")


def build_street_lanterns():
    _pal, ab = begin_scene()
    span, h = 8.4, 4.40
    for sx in (-1.0, 1.0):
        ab.box((sx * (span * 0.5), 0.0, 0.18), (0.46, 0.46, 0.36), "stone", bevel=0.025)
        ab.cylinder((sx * (span * 0.5), 0.0, 0.36 + h * 0.5), 0.115, 0.095, h, 8, "wood_pillar_dark")
        ab.box((sx * (span * 0.5 - 0.25), 0.0, h - 0.15), (0.60, 0.14, 0.14), "wood_dark")
        # Mini rain cap above post
        ab.roof_polygonal_pavilion(0.32, h + 0.34, ridge_h=0.26, sides=4, overhang=0.14)
    # Smooth catenary cord (no chunky red planks) + 5 warm silk lanterns
    cord_pts = []
    segs = 14
    for i in range(segs + 1):
        t = i / float(segs)
        x = -span * 0.5 + t * span
        z = h - 0.18 - 0.42 * math.sin(t * math.pi)
        cord_pts.append((x, 0.0, z))
    ab.tube_path(cord_pts, [0.022] * len(cord_pts), 6, "wood_dark", cap_ends=True)
    for lx in (-2.8, -1.4, 0.0, 1.4, 2.8):
        t = (lx + span * 0.5) / span
        lz = h - 0.30 - 0.42 * math.sin(t * math.pi)
        ab.lantern_silk_ribbed((lx, 0.0, lz), scale=0.88)
    export_arch(ab, "wuxia_street_lanterns.glb", "WuxiaStreetLanterns")


def build_battle_arena():
    """Sculpted 9.6m octagonal wuxia martial arena (演武台): deck top flush at Z=0.0 for BattleStage."""
    _pal, ab = begin_scene()
    sides = 8
    # Top deck flush at Z=0.0; lower skirt reaches Z=-0.42
    ab.cylinder((0.0, 0.0, -0.10), 4.25, 4.15, 0.20, sides, "stone", smooth=False)
    ab.cylinder((0.0, 0.0, -0.31), 4.70, 4.40, 0.22, sides, "brick", smooth=False)
    # Inlaid bronze ring border flush with arena deck
    ring_segs = 32
    r_in, r_out = 2.65, 2.82
    r_pts_in, r_pts_out = [], []
    faces = []
    for i in range(ring_segs):
        a = (i / float(ring_segs)) * math.tau
        c, s = math.cos(a), math.sin(a)
        r_pts_in.append(ab.bm.verts.new((c * r_in, s * r_in, 0.008)))
        r_pts_out.append(ab.bm.verts.new((c * r_out, s * r_out, 0.008)))
    for i in range(ring_segs):
        i2 = (i + 1) % ring_segs
        faces.append(ab.bm.faces.new((r_pts_in[i], r_pts_out[i], r_pts_out[i2], r_pts_in[i2])))
    ab._finish_faces(faces, "bronze", smooth=True)

    # Rear semicircle carved lotus stone balustrade (+Y back, keeping -Y camera view open!)
    pts = []
    for i in range(sides):
        a = math.radians(22.5 + i * 45.0)
        pts.append((math.cos(a) * 3.92, math.sin(a) * 3.92, 0.0))
    # Rear 5 segments (angles ~22.5°..157.5° -> i=0..3) plus side arms
    for i in (0, 1, 2, 3, 7):
        ab.balustrade_section(pts[i], pts[(i + 1) % sides], rail_h=0.68, posts=2, mat_post="stone", mat_panel="brick", lotus_finial=True)

    # Four corner bronze tripod incense braziers (青铜鼎炉) with glowing embers
    for bx, by in ((-3.35, 1.65), (3.35, 1.65), (-3.10, -2.05), (3.10, -2.05)):
        ab.cylinder((bx, by, 0.10), 0.34, 0.30, 0.20, 8, "stone", smooth=False)
        for li in range(3):
            la = li * math.tau / 3.0
            ab.cylinder((bx + math.cos(la) * 0.18, by + math.sin(la) * 0.18, 0.28), 0.05, 0.04, 0.18, 6, "bronze")
        ab.cylinder((bx, by, 0.44), 0.22, 0.28, 0.24, 12, "bronze")
        ab.sphere((bx, by, 0.56), 0.18, "ember", scale_xyz=(1.0, 1.0, 0.42))

    # Front stone stair approach (-Y) descending below deck
    for si in range(2):
        ab.box((0.0, -4.38 - si * 0.36, -0.14 - si * 0.16), (2.6, 0.40, 0.16), "stone", bevel=0.015)

    export_arch(ab, "wuxia_battle_arena.glb", "WuxiaBattleArena", zero_z=False)


def main():
    build_cottage()
    build_hall()
    build_village_gate()
    build_mountain_gate()
    build_waystation()
    build_shrine()
    build_bridge()
    build_well()
    build_stall()
    build_stone_lantern()
    build_fence()
    build_notice_board()
    build_bamboo_pavilion()
    build_street_lanterns()
    build_battle_arena()
    print("ALL_15_BLENDER53_BUILDINGS_EXPORTED")


if __name__ == "__main__":
    main()
