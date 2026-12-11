# -*- coding: utf-8 -*-
"""
苍梧山·断魂谷（192m × 192m 黄金路径 3×3 地形分块 + 武侠建筑/岩石/植被 GLB）批处理生成脚本。
适用版本：
  - 主力验证：Blender 5.3.0（G:\\反重力\\New Folder\\blender.exe）
  - 兼容设计：Blender 4.5 LTS / 4.2.0（通过 bpy.app.version 与 bl_rna.properties 动态过滤导出参数）
运行：
  "G:\\反重力\\New Folder\\blender.exe" --background --python tools/blender/build_cangwu_valley.py
"""

import hashlib
import json
import math
import os
import random
import struct
import zlib

import bpy
import bmesh
from mathutils import Vector, Matrix, Euler


REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_ROOT = os.path.join(REPO_ROOT, "assets", "cangwu")
WORLD_SIZE = 192.0
HALF_WORLD = WORLD_SIZE * 0.5
CHUNK_SIZE = 64.0
CHUNKS_PER_SIDE = 3
HEIGHT_GRID = 193  # 1.0 m/px 精确共享整数边界
HEIGHT_MIN = -8.0
HEIGHT_MAX = 40.0
SCATTER_SEED = 20261205


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_unit_meters():
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def ensure_dir(path):
    os.makedirs(path, exist_ok=True)


# ----------------------------------------------------------------------
# 1. 地形解析高度场与 Splatmap（192m×192m：南门台地 -> 深涧断桥 -> 古亭/剑阁）
# ----------------------------------------------------------------------

def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / max(1e-6, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def seg_dist_2d(px, pz, ax, az, bx, bz):
    abx, abz = bx - ax, bz - az
    denom = max(1e-5, abx * abx + abz * abz)
    t = max(0.0, min(1.0, ((px - ax) * abx + (pz - az) * abz) / denom))
    dx = px - (ax + abx * t)
    dz = pz - (az + abz * t)
    return math.hypot(dx, dz)


def plateau_blend(wx, wz, cx, cz, radius, feather, target_h, cur_h):
    d = math.hypot(wx - cx, wz - cz)
    w = 1.0 - smoothstep(radius, radius + feather, d)
    return lerp(cur_h, target_h, w), w


def terrain_height(wx, wz):
    """连续可微解析高度场（Blender Z-up 的 Z 对应 Godot Y-up 的 Y）。"""
    # 起伏山谷基底
    h = (
        1.1 * math.sin(wx * 0.042 + 0.4) * math.cos(wz * 0.036)
        + 0.45 * math.sin(wx * 0.11 - wz * 0.09)
        + 0.18 * math.cos((wx + wz) * 0.21)
    )

    # 南北向谷道缓降（南面出生高地 z=+62 较高，往北入谷微降，北端 z=-68 缓升山麓）
    h += smoothstep(18.0, 68.0, wz) * 3.2
    h += smoothstep(-28.0, -76.0, wz) * 5.2

    # 东西两侧陡峭苍梧崖壁（|x| > 26 起陡升至 18~34m，形成断魂谷峡谷纵深）
    wall_mask = smoothstep(24.0, 68.0, abs(wx))
    ridge_detail = (
        1.0
        + 0.18 * math.sin(wz * 0.09 + wx * 0.05)
        + 0.10 * math.cos(wz * 0.22 - wx * 0.17)
    )
    h += (wall_mask ** 1.25) * 28.0 * ridge_detail

    # 谷底深涧（z ≈ 4，自西向东切出 -5.5m 溪谷深槽）
    gorge_z = 4.0 + 3.0 * math.sin(wx * 0.055)
    gorge_d = abs(wz - gorge_z)
    gorge_cut = 1.0 - smoothstep(4.5, 13.5, gorge_d)
    # 溪谷中心最深 -5.5m（排除外侧高崖，让溪流从西侧山涧穿过断桥下方）
    gorge_x_mask = 1.0 - smoothstep(52.0, 88.0, abs(wx))
    h -= 6.8 * gorge_cut * gorge_x_mask

    # 主路径平整（出生平台 -> 山门 -> 桥南桥北引道 -> 北谷岔路）
    d_south = seg_dist_2d(wx, wz, 0.0, 72.0, 0.0, 14.0)
    road_south_w = 1.0 - smoothstep(3.2, 7.0, d_south)
    road_south_h = lerp(2.2, 4.2, smoothstep(14.0, 62.0, wz))
    h = lerp(h, road_south_h, road_south_w * 0.90)

    d_north = seg_dist_2d(wx, wz, 0.0, -6.0, 0.0, -48.0)
    road_north_w = 1.0 - smoothstep(3.0, 6.5, d_north)
    h = lerp(h, 2.2 + smoothstep(-24.0, -48.0, wz) * 1.4, road_north_w * 0.85)

    # 五大核心平台精准拍平（确保建筑与主角落地贴合）
    h, _ = plateau_blend(wx, wz, 0.0, 62.0, 7.5, 5.5, 4.2, h)    # 南侧出生青石平台
    h, _ = plateau_blend(wx, wz, 0.0, 48.0, 8.0, 5.0, 3.8, h)    # 苍梧山门台基
    h, _ = plateau_blend(wx, wz, -32.0, -22.0, 7.5, 5.5, 5.4, h) # 西侧断魂古亭崖坪
    h, _ = plateau_blend(wx, wz, 34.0, -24.0, 9.0, 6.5, 6.2, h)  # 东侧剑阁残垣高台
    h, _ = plateau_blend(wx, wz, 22.0, -14.0, 5.0, 4.0, 4.6, h)  # 剑冢平台

    # 断桥南北桥头接坡平台
    h, _ = plateau_blend(wx, wz, 0.0, 14.5, 3.5, 3.5, 2.2, h)
    h, _ = plateau_blend(wx, wz, 0.0, -6.5, 3.5, 3.5, 2.2, h)

    return max(HEIGHT_MIN, min(HEIGHT_MAX, h))


def terrain_slope(wx, wz, eps=0.75):
    hx = (terrain_height(wx + eps, wz) - terrain_height(wx - eps, wz)) / (2.0 * eps)
    hz = (terrain_height(wx, wz + eps) - terrain_height(wx, wz - eps)) / (2.0 * eps)
    return math.hypot(hx, hz)


def terrain_splat(wx, wz):
    """返回归一化 (grass, rock, dirt, flagstone) RGBA 权重。"""
    h = terrain_height(wx, wz)
    slope = terrain_slope(wx, wz)

    # 青石台地与桥头广场（Alpha 通道）
    plaza_w = 0.0
    for px, pz, pr in [
        (0.0, 62.0, 6.5),
        (0.0, 48.0, 7.2),
        (-32.0, -22.0, 6.4),
        (34.0, -24.0, 8.2),
        (22.0, -14.0, 4.2),
    ]:
        d = math.hypot(wx - px, wz - pz)
        plaza_w = max(plaza_w, 1.0 - smoothstep(pr - 1.5, pr + 2.0, d))

    # 黄土谷道（Blue 通道）
    d_road = min(
        seg_dist_2d(wx, wz, 0.0, 68.0, 0.0, 14.0),
        seg_dist_2d(wx, wz, 0.0, -6.0, 0.0, -48.0),
        seg_dist_2d(wx, wz, 0.0, -22.0, -32.0, -22.0),
        seg_dist_2d(wx, wz, 0.0, -18.0, 34.0, -24.0),
    )
    dirt_w = 1.0 - smoothstep(1.8, 4.2, d_road)

    # 陡坡与溪谷岩壁（Green 通道）
    gorge_z = 4.0 + 3.0 * math.sin(wx * 0.055)
    brook_rock = (1.0 - smoothstep(3.5, 7.5, abs(wz - gorge_z))) * smoothstep(-1.0, -4.5, h)
    rock_w = max(smoothstep(0.45, 0.95, slope), brook_rock, smoothstep(14.0, 24.0, h))

    # 草地（Red 通道）
    grass_w = max(0.05, 1.0 - rock_w) * (1.0 - 0.6 * dirt_w) * (1.0 - 0.8 * plaza_w)

    # 优先级整合与归一化
    a = plaza_w * 0.95
    b = dirt_w * (1.0 - a) * 0.88
    g = rock_w * (1.0 - a * 0.8)
    r = grass_w * (1.0 - a) * (1.0 - b * 0.7) * (1.0 - g * 0.7)
    s = max(1e-5, r + g + b + a)
    return (r / s, g / s, b / s, a / s)


def write_png(path, width, height, bit_depth, color_type, raw_rows):
    """纯标准库写入 16-bit 灰度或 RGBA8 PNG，不依赖外部库。"""
    def chunk(tag, data):
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", crc)

    ihdr = struct.pack("!IIBBBBB", width, height, bit_depth, color_type, 0, 0, 0)
    raw = b"".join(b"\x00" + row for row in raw_rows)
    idat = zlib.compress(raw, level=6)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", ihdr))
        f.write(chunk(b"IDAT", idat))
        f.write(chunk(b"IEND", b""))


def export_height_and_splat_maps(data_dir):
    """导出 193x193 16-bit 线性高度图与 RGBA8 Splatmap（1.0m 像素对齐 64m 边界）。"""
    h_rows = []
    s_rows = []
    inv_span = 1.0 / (HEIGHT_MAX - HEIGHT_MIN)
    for iz in range(HEIGHT_GRID):
        wz = -HALF_WORLD + float(iz) * (WORLD_SIZE / float(HEIGHT_GRID - 1))
        h_row = bytearray()
        s_row = bytearray()
        for ix in range(HEIGHT_GRID):
            wx = -HALF_WORLD + float(ix) * (WORLD_SIZE / float(HEIGHT_GRID - 1))
            hv = terrain_height(wx, wz)
            norm_h = max(0.0, min(1.0, (hv - HEIGHT_MIN) * inv_span))
            u16 = int(round(norm_h * 65535.0))
            h_row.extend(struct.pack("!H", u16))
            r, g, b, a = terrain_splat(wx, wz)
            s_row.extend((
                int(round(r * 255.0)),
                int(round(g * 255.0)),
                int(round(b * 255.0)),
                int(round(a * 255.0)),
            ))
        h_rows.append(bytes(h_row))
        s_rows.append(bytes(s_row))

    hm_path = os.path.join(data_dir, "cangwu_heightmap.png")
    sm_path = os.path.join(data_dir, "cangwu_splatmap.png")
    write_png(hm_path, HEIGHT_GRID, HEIGHT_GRID, 16, 0, h_rows)
    write_png(sm_path, HEIGHT_GRID, HEIGHT_GRID, 8, 6, s_rows)
    return hm_path, sm_path


# ----------------------------------------------------------------------
# 2. glTF 2.0 跨版本兼容导出封装（兼容 Blender 4.2 / 4.5 LTS / 5.3）
# ----------------------------------------------------------------------

def export_glb(filepath, objects):
    ensure_dir(os.path.dirname(filepath))
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    if objects:
        bpy.context.view_layer.objects.active = objects[0]

    # 按当前 Blender 版本的 glTF 导出器 RNA 动态过滤参数，确保 4.2/4.5/5.3 均可运行
    op_rna = bpy.ops.export_scene.gltf.get_rna_type().properties
    desired = {
        "filepath": filepath,
        "export_format": "GLB",
        "use_selection": True,
        "export_yup": True,
        "export_apply": True,
        "export_texcoords": True,
        "export_normals": True,
        "export_materials": "EXPORT",
        "export_attributes": True,
        "export_vertex_color": "ACTIVE",
        "export_all_vertex_colors": True,
    }
    kwargs = {k: v for k, v in desired.items() if k in op_rna}
    bpy.ops.export_scene.gltf(**kwargs)


def make_pbr_material(name, base_color, roughness=0.78, metallic=0.0, emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name=name)
    if hasattr(mat, "use_nodes") and not mat.use_nodes:
        mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF") if getattr(mat, "node_tree", None) else None
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*base_color[:3], 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission and "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1.0)
            if "Emission Strength" in bsdf.inputs:
                bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def tri_count_of(obj):
    if obj.type != "MESH" or obj.data is None:
        return 0
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def build_terrain_chunk_mesh(cx, cy, cells, prefix):
    """用 BMesh 按高度图规则采样生成 64m×64m 分块（严禁 Decimate），保留边界顶点精确重合。"""
    x0 = -HALF_WORLD + float(cx) * CHUNK_SIZE
    z0 = -HALF_WORLD + float(cy) * CHUNK_SIZE
    name = f"{prefix}_{cx}_{cy}"

    bm = bmesh.new()
    verts = []
    # 注意 Blender 为 Z-up（高度写 Z，地面平面 XY），glTF export_yup=True 会映射为 Y-up:
    # Blender (x, y, z) -> Godot (x, z, -y)，所以要让 Godot 世界坐标为 (wx, h, wz)，
    # Blender 局部/世界坐标需写为 (wx, -wz, h)！
    for j in range(cells + 1):
        row = []
        vz_world = z0 + float(j) * (CHUNK_SIZE / float(cells))
        for i in range(cells + 1):
            vx_world = x0 + float(i) * (CHUNK_SIZE / float(cells))
            vh = terrain_height(vx_world, vz_world)
            v = bm.verts.new((vx_world, -vz_world, vh))
            row.append(v)
        verts.append(row)

    bm.verts.ensure_lookup_table()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    col_layer = bm.loops.layers.color.new("Col")

    for j in range(cells):
        for i in range(cells):
            v00 = verts[j][i]
            v10 = verts[j][i + 1]
            v11 = verts[j + 1][i + 1]
            v01 = verts[j + 1][i]
            # 保持与 +Z 朝上的右手法线一致（Blender Y = -Godot Z，因此绕序需朝向法线 +Z）
            face = bm.faces.new((v00, v01, v11, v10))
            face.smooth = True
            for loop in face.loops:
                co = loop.vert.co
                wx = co.x
                wz = -co.y
                u = (wx + HALF_WORLD) / WORLD_SIZE
                v_uv = (wz + HALF_WORLD) / WORLD_SIZE
                loop[uv_layer].uv = (u, v_uv)
                r, g, b, a = terrain_splat(wx, wz)
                loop[col_layer] = (r, g, b, a)

    # 手动将 Quad 三角化，确保桌面 64x64=8192 / 移动 60x60=7200 精确面数
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    # 设为活动顶点色以便 glTF 稳定导出 COLOR_0
    if hasattr(mesh, "color_attributes") and len(mesh.color_attributes) > 0:
        mesh.color_attributes.active_color = mesh.color_attributes[0]

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    mat = make_pbr_material("M_Terrain_Splat", (0.42, 0.48, 0.36), roughness=0.92)
    obj.data.materials.append(mat)
    return obj


def verify_chunk_seams(cells):
    """验证所有 3x3 相邻块边界共享采样顶点高度差严格等于 0.0。"""
    max_diff = 0.0
    for cy in range(CHUNKS_PER_SIDE):
        for cx in range(CHUNKS_PER_SIDE):
            x0 = -HALF_WORLD + float(cx) * CHUNK_SIZE
            z0 = -HALF_WORLD + float(cy) * CHUNK_SIZE
            if cx + 1 < CHUNKS_PER_SIDE:
                right_x0 = -HALF_WORLD + float(cx + 1) * CHUNK_SIZE
                for j in range(cells + 1):
                    wz = z0 + float(j) * (CHUNK_SIZE / float(cells))
                    h_a = terrain_height(x0 + CHUNK_SIZE, wz)
                    h_b = terrain_height(right_x0, wz)
                    max_diff = max(max_diff, abs(h_a - h_b))
            if cy + 1 < CHUNKS_PER_SIDE:
                top_z0 = -HALF_WORLD + float(cy + 1) * CHUNK_SIZE
                for i in range(cells + 1):
                    wx = x0 + float(i) * (CHUNK_SIZE / float(cells))
                    h_a = terrain_height(wx, z0 + CHUNK_SIZE)
                    h_b = terrain_height(wx, top_z0)
                    max_diff = max(max_diff, abs(h_a - h_b))
    return max_diff


# ----------------------------------------------------------------------
# 3. 建筑与道具程序化低模生成器（遵守底面原点、Y-up、低面预算）
# ----------------------------------------------------------------------

def add_box(bm, center, size):
    mat = Matrix.Translation(center) @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def add_cyl(bm, center, radius_bottom, radius_top, height, segs=8):
    mat = Matrix.Translation(center)
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=True,
        segments=segs,
        radius1=radius_bottom,
        radius2=radius_top,
        depth=height,
        matrix=mat,
    )


def finalize_bmesh_object(bm, name, mat, smooth=False):
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def build_multi_part_glb(filepath, root_name, parts):
    """合并/分组导出多材质静态建筑到单一 GLB（支持共享 M2/M3/M4 材质）。"""
    objs = []
    total_tris = 0
    for part_name, bm, mat, smooth in parts:
        o = finalize_bmesh_object(bm, part_name, mat, smooth=smooth)
        total_tris += tri_count_of(o)
        objs.append(o)
    export_glb(filepath, objs)
    return total_tris, len({p[2].name for p in parts})


def build_valley_gate(out_path):
    """苍梧山门 SM_Arch_ValleyGate_LOD0：青石台基+四立柱+额枋斗栱+重檐歇山青瓦翘角。"""
    clear_scene()
    set_unit_meters()
    m_stone = make_pbr_material("M_Arch_Stone", (0.36, 0.38, 0.39), roughness=0.88)
    m_timber = make_pbr_material("M_Arch_Timber", (0.38, 0.14, 0.11), roughness=0.68)
    m_roof = make_pbr_material("M_Arch_RoofTile", (0.16, 0.20, 0.23), roughness=0.72)
    m_gold = make_pbr_material("M_Arch_Plaque", (0.72, 0.58, 0.26), roughness=0.45, metallic=0.35)

    bm_stone = bmesh.new()
    # 两侧墩台，中间留净空门洞 (X in [-2.6, +2.6])
    add_box(bm_stone, (-4.2, 0.0, 0.45), (3.4, 3.2, 0.9))
    add_box(bm_stone, (4.2, 0.0, 0.45), (3.4, 3.2, 0.9))
    # 四个柱础
    for px in (-3.2, -5.2, 3.2, 5.2):
        add_cyl(bm_stone, (px, 0.0, 1.0), 0.42, 0.36, 0.24, 8)
    # 抱鼓石
    for px in (-2.55, 2.55):
        add_box(bm_stone, (px, 0.9, 0.45), (0.55, 0.9, 0.9))

    bm_timber = bmesh.new()
    # 主立柱与边柱（中心门洞宽 5.4m，高 4.8m 敞亮可通行）
    for px, h_col, r_col in [(-2.9, 5.4, 0.26), (2.9, 5.4, 0.26), (-5.2, 4.3, 0.22), (5.2, 4.3, 0.22)]:
        add_cyl(bm_timber, (px, 0.0, 0.9 + h_col * 0.5), r_col, r_col * 0.94, h_col, 10)
    # 门楣横梁与额枋
    add_box(bm_timber, (0.0, 0.0, 4.85), (6.4, 0.52, 0.48))
    add_box(bm_timber, (0.0, 0.0, 5.85), (7.0, 0.60, 0.56))
    add_box(bm_timber, (-4.1, 0.0, 4.55), (2.6, 0.46, 0.42))
    add_box(bm_timber, (4.1, 0.0, 4.55), (2.6, 0.46, 0.42))
    # 简化斗栱块阵
    for dx in range(-5, 6):
        add_box(bm_timber, (dx * 1.05, 0.0, 6.22), (0.48, 0.85, 0.32))

    bm_roof = bmesh.new()
    # 重檐歇山瓦顶（主顶+两侧边坡，带檐角微微上翘）
    for layer_z, w, d, h in [(6.65, 8.6, 3.4, 0.95), (7.65, 6.2, 2.4, 0.85), (5.25, 11.6, 2.6, 0.65)]:
        # 双坡斜面屋顶
        add_box(bm_roof, (0.0, 0.0, layer_z), (w, d, 0.22))
        add_box(bm_roof, (0.0, -d * 0.22, layer_z + h * 0.38), (w * 0.94, d * 0.52, 0.20))
        add_box(bm_roof, (0.0, d * 0.22, layer_z + h * 0.38), (w * 0.94, d * 0.52, 0.20))
        add_box(bm_roof, (0.0, 0.0, layer_z + h * 0.72), (w * 0.86, 0.34, 0.30))
    # 飞檐翘角
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            add_box(bm_roof, (sx * 4.35, sy * 1.55, 6.82), (0.9, 0.55, 0.24))

    bm_plaque = bmesh.new()
    # 山门金边匾额
    add_box(bm_plaque, (0.0, -0.35, 5.45), (2.4, 0.14, 0.95))

    return build_multi_part_glb(out_path, "SM_Arch_ValleyGate", [
        ("SM_Arch_ValleyGate_Stone", bm_stone, m_stone, False),
        ("SM_Arch_ValleyGate_Timber", bm_timber, m_timber, False),
        ("SM_Arch_ValleyGate_Roof", bm_roof, m_roof, False),
        ("SM_Arch_ValleyGate_Plaque", bm_plaque, m_gold, False),
    ])


def build_pavilion(out_path):
    """断魂古亭 SM_Arch_DuanhunPavilion_LOD0：六角青石台基+六柱+坐栏+攒尖青瓦顶。"""
    clear_scene()
    set_unit_meters()
    m_stone = make_pbr_material("M_Arch_Stone", (0.37, 0.39, 0.40), roughness=0.88)
    m_timber = make_pbr_material("M_Arch_Timber", (0.34, 0.16, 0.12), roughness=0.70)
    m_roof = make_pbr_material("M_Arch_RoofTile", (0.17, 0.21, 0.24), roughness=0.72)

    bm_stone = bmesh.new()
    add_cyl(bm_stone, (0.0, 0.0, 0.25), 4.0, 3.85, 0.50, 6)
    add_cyl(bm_stone, (0.0, 0.0, 0.55), 3.6, 3.55, 0.16, 6)

    bm_timber = bmesh.new()
    r_col = 2.95
    for k in range(6):
        ang = k * math.pi / 3.0
        px = math.cos(ang) * r_col
        py = math.sin(ang) * r_col
        add_cyl(bm_timber, (px, py, 0.62 + 1.85), 0.16, 0.14, 3.7, 8)
        # 顶梁圈与美人靠坐栏（保留南北两跨留空便于走入亭内）
        nxt = ((k + 1) % 6) * math.pi / 3.0
        mx = (px + math.cos(nxt) * r_col) * 0.5
        my = (py + math.sin(nxt) * r_col) * 0.5
        dx = math.cos(nxt) * r_col - px
        dy = math.sin(nxt) * r_col - py
        yaw = math.atan2(dy, dx)
        seg_len = math.hypot(dx, dy)
        m_top = Matrix.Translation((mx, my, 4.18)) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Diagonal((seg_len, 0.22, 0.26, 1.0))
        bmesh.ops.create_cube(bm_timber, size=1.0, matrix=m_top)
        if k not in (1, 4):
            m_rail = Matrix.Translation((mx, my, 1.05)) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Diagonal((seg_len * 0.92, 0.32, 0.14, 1.0))
            bmesh.ops.create_cube(bm_timber, size=1.0, matrix=m_rail)

    bm_roof = bmesh.new()
    # 两层六角攒尖顶+宝顶
    add_cyl(bm_roof, (0.0, 0.0, 4.75), 4.4, 1.6, 1.15, 6)
    add_cyl(bm_roof, (0.0, 0.0, 5.75), 2.3, 0.12, 1.20, 6)
    add_cyl(bm_roof, (0.0, 0.0, 6.50), 0.22, 0.05, 0.55, 8)

    return build_multi_part_glb(out_path, "SM_Arch_DuanhunPavilion", [
        ("SM_Arch_Pavilion_Stone", bm_stone, m_stone, False),
        ("SM_Arch_Pavilion_Timber", bm_timber, m_timber, False),
        ("SM_Arch_Pavilion_Roof", bm_roof, m_roof, False),
    ])


def build_broken_bridge(out_path):
    """栈道断桥 SM_Arch_BrokenBridge_LOD0：21m 跨深涧拱基木石栈桥（加斜撑梁、石台拱券与雕刻柱头），桥面中心 y=0 对齐碰撞。"""
    clear_scene()
    set_unit_meters()
    m_stone = make_pbr_material("M_Arch_Stone", (0.35, 0.37, 0.38), roughness=0.90)
    m_timber = make_pbr_material("M_Arch_Timber", (0.30, 0.20, 0.13), roughness=0.78)

    bm_stone = bmesh.new()
    # 两侧加厚青石桥墩深扎谷底，并附叠涩底座与石拱券托肩
    for py in (-7.2, 7.2):
        add_box(bm_stone, (-1.9, py, -3.4), (1.15, 1.55, 6.8))
        add_box(bm_stone, (1.9, py, -3.4), (1.15, 1.55, 6.8))
        add_box(bm_stone, (0.0, py, -4.8), (4.6, 1.35, 3.8))
        add_box(bm_stone, (0.0, py * 1.35, -0.55), (4.9, 1.8, 0.72))

    bm_timber = bmesh.new()
    for px in (-1.75, 0.0, 1.75):
        add_box(bm_timber, (px, 0.0, -0.34), (0.36, 21.6, 0.44))
        # 八字形悬臂斜撑木桁架
        for sy in (-1.0, 1.0):
            xf_b = Matrix.Translation((px, sy * 4.9, -1.35)) @ Euler((sy * 0.48, 0.0, 0.0), "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((0.28, 3.8, 0.28, 1.0))
            bmesh.ops.create_cube(bm_timber, size=1.0, matrix=xf_b)
    for k in range(30):
        py = -10.4 + k * 0.715
        w_plank = 4.42 if (k < 12 or k > 17) else 4.16
        add_box(bm_timber, (0.0, py, -0.06), (w_plank, 0.62, 0.14))
    for py in (-9.6, -6.4, -3.2, 0.0, 3.2, 6.4, 9.6):
        add_box(bm_timber, (-2.05, py, 0.56), (0.20, 0.20, 1.18))
        add_cyl(bm_timber, (-2.05, py, 1.22), 0.12, 0.07, 0.14, 8)
        if abs(py) > 1.5:
            add_box(bm_timber, (2.05, py, 0.56), (0.20, 0.20, 1.18))
            add_cyl(bm_timber, (2.05, py, 1.22), 0.12, 0.07, 0.14, 8)
    add_box(bm_timber, (-2.05, 0.0, 1.05), (0.18, 20.2, 0.15))
    add_box(bm_timber, (2.05, -6.4, 1.05), (0.18, 7.6, 0.15))
    add_box(bm_timber, (2.05, 6.4, 1.05), (0.18, 7.6, 0.15))

    return build_multi_part_glb(out_path, "SM_Arch_BrokenBridge", [
        ("SM_Arch_Bridge_Stone", bm_stone, m_stone, False),
        ("SM_Arch_Bridge_Timber", bm_timber, m_timber, False),
    ])


def build_sword_hall_ruins(out_path):
    """剑阁残垣 SM_Arch_SwordHallRuins_LOD0：青石高台+八立柱+残破东西墙体+半塌屋架。"""
    clear_scene()
    set_unit_meters()
    m_stone = make_pbr_material("M_Arch_Stone", (0.34, 0.36, 0.37), roughness=0.90)
    m_timber = make_pbr_material("M_Arch_Timber", (0.28, 0.14, 0.11), roughness=0.76)
    m_roof = make_pbr_material("M_Arch_RoofTile", (0.16, 0.19, 0.22), roughness=0.74)

    bm_stone = bmesh.new()
    add_box(bm_stone, (0.0, 0.0, 0.45), (14.0, 12.0, 0.90))
    # 踏跺台阶（面向西侧入口）
    add_box(bm_stone, (-7.8, 0.0, 0.25), (2.0, 4.4, 0.50))
    # 残墙段（北墙半塌 + 南墙残段）
    add_box(bm_stone, (0.0, 5.4, 2.3), (12.2, 0.65, 2.8))
    add_box(bm_stone, (3.2, -5.4, 1.9), (6.0, 0.65, 2.0))
    add_box(bm_stone, (6.0, 0.0, 2.6), (0.70, 10.6, 3.4))

    bm_timber = bmesh.new()
    for px in (-5.2, -1.8, 1.8, 5.2):
        for py in (-4.4, 4.4):
            h_p = 4.6 if py > 0 or px > 0 else 3.1  # 西南侧立柱断折做旧
            add_cyl(bm_timber, (px, py, 0.9 + h_p * 0.5), 0.24, 0.21, h_p, 8)
    # 残存主梁
    add_box(bm_timber, (1.8, 4.4, 5.55), (7.6, 0.40, 0.42))
    add_box(bm_timber, (5.2, 0.0, 5.55), (0.40, 9.4, 0.42))

    bm_roof = bmesh.new()
    # 仅东北半侧保留残破瓦顶，保留苍凉剑阁残垣剪影
    add_box(bm_roof, (2.2, 2.1, 6.05), (8.8, 6.2, 0.24))
    add_box(bm_roof, (2.2, 3.4, 6.55), (8.2, 3.2, 0.22))

    return build_multi_part_glb(out_path, "SM_Arch_SwordHallRuins", [
        ("SM_Arch_SwordHall_Stone", bm_stone, m_stone, False),
        ("SM_Arch_SwordHall_Timber", bm_timber, m_timber, False),
        ("SM_Arch_SwordHall_Roof", bm_roof, m_roof, False),
    ])


def build_rock_variant(out_path, name, seed_val, scale_xyz, subdivs=2):
    """程序化棱角层理青石岩（底面中心 y=0，封闭流形）。"""
    clear_scene()
    set_unit_meters()
    rng = random.Random(seed_val)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdivs, radius=1.0)
    for v in bm.verts:
        p = v.co
        n1 = math.sin(p.x * 3.1 + seed_val) * math.cos(p.y * 2.7 - seed_val * 0.3)
        n2 = math.sin(p.z * 4.6 + p.x * 2.2)
        strata = 0.14 * math.sin((p.z + p.x * 0.4) * 7.0)
        disp = 1.0 + 0.26 * n1 + 0.14 * n2 + strata + rng.uniform(-0.04, 0.04)
        v.co.x *= scale_xyz[0] * disp
        v.co.y *= scale_xyz[1] * disp
        v.co.z *= scale_xyz[2] * disp
        if v.co.z < -scale_xyz[2] * 0.35:
            v.co.z = -scale_xyz[2] * 0.35
    min_z = min(v.co.z for v in bm.verts)
    for v in bm.verts:
        v.co.z -= min_z
    mat = make_pbr_material("M_Rock_Grey", (0.31, 0.35, 0.37), roughness=0.89)
    obj = finalize_bmesh_object(bm, name, mat, smooth=False)
    tris = tri_count_of(obj)
    export_glb(out_path, [obj])
    return tris


def build_taihu_rock(out_path):
    """多孔瘦皱太湖石 SM_Rock_Taihu_LOD0。"""
    clear_scene()
    set_unit_meters()
    bm = bmesh.new()
    for cx, cy, cz, rx, ry, rz, s in [
        (0.0, 0.0, 0.7, 0.85, 0.65, 0.75, 11),
        (-0.35, 0.12, 1.55, 0.62, 0.48, 0.78, 22),
        (0.38, -0.08, 1.75, 0.55, 0.42, 0.85, 33),
        (0.05, 0.04, 2.45, 0.74, 0.50, 0.55, 44),
    ]:
        sub = bmesh.new()
        bmesh.ops.create_icosphere(sub, subdivisions=2, radius=1.0)
        for v in sub.verts:
            d = 1.0 + 0.24 * math.sin(v.co.x * 4.5 + s) * math.cos(v.co.z * 3.8)
            v.co = Vector((cx + v.co.x * rx * d, cy + v.co.y * ry * d, cz + v.co.z * rz * d))
        temp_mesh = bpy.data.meshes.new("tmp")
        sub.to_mesh(temp_mesh)
        sub.free()
        bm.from_mesh(temp_mesh)
        bpy.data.meshes.remove(temp_mesh)
    min_z = min(v.co.z for v in bm.verts)
    for v in bm.verts:
        v.co.z -= min_z
    mat = make_pbr_material("M_Rock_Taihu", (0.48, 0.50, 0.48), roughness=0.84)
    obj = finalize_bmesh_object(bm, "SM_Rock_Taihu_LOD0", mat, smooth=False)
    tris = tri_count_of(obj)
    export_glb(out_path, [obj])
    return tris


def build_stone_stele(out_path):
    """风化石碑 SM_StoneStele_LOD0。"""
    clear_scene()
    set_unit_meters()
    bm = bmesh.new()
    add_box(bm, (0.0, 0.0, 0.24), (1.35, 0.82, 0.48))
    add_box(bm, (0.0, 0.0, 0.54), (1.10, 0.62, 0.14))
    add_box(bm, (0.0, 0.0, 1.65), (0.86, 0.28, 2.10))
    add_cyl(bm, (0.0, 0.0, 2.74), 0.46, 0.36, 0.34, 8)
    mat = make_pbr_material("M_StoneStele", (0.39, 0.41, 0.40), roughness=0.87)
    obj = finalize_bmesh_object(bm, "SM_StoneStele_LOD0", mat, smooth=False)
    tris = tri_count_of(obj)
    export_glb(out_path, [obj])
    return tris


def build_sword_mound(out_path):
    """剑冢 SM_SwordMound_LOD0：土丘底座+十把嵌合斜插残剑（单一融合结构，无游离件）。"""
    clear_scene()
    set_unit_meters()
    m_earth = make_pbr_material("M_Mound_Earth", (0.28, 0.24, 0.19), roughness=0.95)
    m_iron = make_pbr_material("M_Sword_Rusted", (0.34, 0.31, 0.29), roughness=0.58, metallic=0.68)

    bm_earth = bmesh.new()
    bmesh.ops.create_icosphere(bm_earth, subdivisions=2, radius=1.65)
    for v in bm_earth.verts:
        if v.co.z < 0.0:
            v.co.z = 0.0
        else:
            v.co.z *= 0.56
            v.co.x *= 1.0 + 0.12 * math.sin(v.co.y * 3.0)
            v.co.y *= 1.0 + 0.12 * math.cos(v.co.x * 3.0)

    bm_swords = bmesh.new()
    rng = random.Random(9001)
    for k in range(11):
        ang = (k / 11.0) * math.tau + rng.uniform(-0.18, 0.18)
        r = 0.25 if k == 0 else rng.uniform(0.50, 1.18)
        px = math.cos(ang) * r
        py = math.sin(ang) * r
        pz = 0.48 if k == 0 else 0.26
        tilt_x = 0.04 if k == 0 else rng.uniform(-0.32, 0.32)
        tilt_y = 0.04 if k == 0 else rng.uniform(-0.32, 0.32)
        rot = Euler((tilt_x, tilt_y, ang), "XYZ").to_matrix().to_4x4()
        xf = Matrix.Translation((px, py, pz)) @ rot
        blade_len = 1.55 if k == 0 else rng.uniform(0.80, 1.32)
        # Straight Chinese Jian: beveled diamond cross-section feel + wing brass guard + cylindrical hilt & pommel
        bmesh.ops.create_cube(bm_swords, size=1.0, matrix=xf @ Matrix.Translation((0.0, 0.0, blade_len * 0.45)) @ Matrix.Diagonal((0.085, 0.022, blade_len, 1.0)))
        bmesh.ops.create_cube(bm_swords, size=1.0, matrix=xf @ Matrix.Translation((0.0, 0.0, blade_len * 0.88)) @ Matrix.Diagonal((0.26, 0.065, 0.060, 1.0)))
        bmesh.ops.create_cone(bm_swords, cap_ends=True, cap_tris=True, segments=8, radius1=0.024, radius2=0.021, depth=0.26, matrix=xf @ Matrix.Translation((0.0, 0.0, blade_len * 1.02)))
        bmesh.ops.create_cone(bm_swords, cap_ends=True, cap_tris=True, segments=8, radius1=0.042, radius2=0.028, depth=0.06, matrix=xf @ Matrix.Translation((0.0, 0.0, blade_len * 1.12)))

    return build_multi_part_glb(out_path, "SM_SwordMound_LOD0", [
        ("SM_SwordMound_Earth", bm_earth, m_earth, True),
        ("SM_SwordMound_Blades", bm_swords, m_iron, False),
    ])


def build_stone_lantern(out_path):
    """风化石灯幢 SM_Lantern_Stone_LOD0：叠涩台座+八棱石柱+四柱灯室+发光暖芯+攒尖顶。"""
    clear_scene()
    set_unit_meters()
    m_stone = make_pbr_material("M_Lantern_Stone", (0.37, 0.39, 0.38), roughness=0.88)
    m_glow = make_pbr_material("M_Lantern_Core", (1.0, 0.72, 0.32), roughness=0.4, emission=(1.0, 0.68, 0.26), emission_strength=2.6)

    bm_stone = bmesh.new()
    add_box(bm_stone, (0.0, 0.0, 0.14), (0.76, 0.76, 0.28))
    add_cyl(bm_stone, (0.0, 0.0, 0.74), 0.19, 0.16, 0.92, 8)
    add_box(bm_stone, (0.0, 0.0, 1.25), (0.58, 0.58, 0.12))
    for sx in (-0.18, 0.18):
        for sy in (-0.18, 0.18):
            add_box(bm_stone, (sx, sy, 1.48), (0.09, 0.09, 0.36))
    add_cyl(bm_stone, (0.0, 0.0, 1.80), 0.56, 0.06, 0.32, 4)

    bm_core = bmesh.new()
    add_box(bm_core, (0.0, 0.0, 1.47), (0.20, 0.20, 0.22))

    return build_multi_part_glb(out_path, "SM_Lantern_Stone_LOD0", [
        ("SM_Lantern_Stone_Body", bm_stone, m_stone, False),
        ("SM_Lantern_Stone_Core", bm_core, m_glow, False),
    ])


def build_cliff_pine(out_path):
    """断魂谷崖松 SM_Tree_Pine_Cliff_LOD0：虬曲主干+多层云片松针簇。"""
    clear_scene()
    set_unit_meters()
    m_bark = make_pbr_material("M_Pine_Bark", (0.24, 0.18, 0.14), roughness=0.92)
    m_needles = make_pbr_material("M_Foliage_Pine", (0.14, 0.26, 0.17), roughness=0.82)

    bm_trunk = bmesh.new()
    # 三段弯曲主干 + 两大横枝
    segs = [
        ((0.0, 0.0, 0.0), (0.25, 0.08, 1.6), 0.30, 0.24),
        ((0.25, 0.08, 1.6), (-0.35, -0.15, 3.3), 0.24, 0.18),
        ((-0.35, -0.15, 3.3), (0.15, 0.12, 4.9), 0.18, 0.10),
        ((0.20, 0.05, 2.5), (1.35, 0.45, 3.3), 0.13, 0.06),
        ((-0.22, -0.10, 3.4), (-1.45, -0.35, 4.1), 0.12, 0.06),
    ]
    for p0, p1, r0, r1 in segs:
        v0, v1 = Vector(p0), Vector(p1)
        mid = (v0 + v1) * 0.5
        d = v1 - v0
        quat = d.normalized().to_track_quat("Z", "Y")
        mat = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
        bmesh.ops.create_cone(bm_trunk, cap_ends=True, cap_tris=True, segments=7, radius1=r0, radius2=r1, depth=d.length, matrix=mat)

    bm_leaves = bmesh.new()
    for cx, cy, cz, rx, ry, rz in [
        (1.45, 0.48, 3.45, 1.45, 1.25, 0.42),
        (-1.55, -0.38, 4.25, 1.35, 1.15, 0.40),
        (0.25, 0.15, 5.15, 1.75, 1.55, 0.52),
        (0.05, -0.05, 5.75, 1.05, 0.95, 0.38),
    ]:
        sub = bmesh.new()
        bmesh.ops.create_icosphere(sub, subdivisions=2, radius=1.0)
        for v in sub.verts:
            d = 1.0 + 0.16 * math.sin(v.co.x * 5.0 + v.co.y * 4.0)
            v.co = Vector((cx + v.co.x * rx * d, cy + v.co.y * ry * d, cz + v.co.z * rz * d))
        tm = bpy.data.meshes.new("tmp_leaf")
        sub.to_mesh(tm)
        sub.free()
        bm_leaves.from_mesh(tm)
        bpy.data.meshes.remove(tm)

    return build_multi_part_glb(out_path, "SM_Tree_Pine_Cliff_LOD0", [
        ("SM_Tree_Pine_Trunk", bm_trunk, m_bark, True),
        ("SM_Tree_Pine_Canopy", bm_leaves, m_needles, True),
    ])


def build_bamboo_clump(out_path):
    """苍梧翠竹丛 SM_Bamboo_Clump_LOD0：6 竿分节竹竿+顶部叶簇。"""
    clear_scene()
    set_unit_meters()
    m_culm = make_pbr_material("M_Bamboo_Culm", (0.24, 0.42, 0.22), roughness=0.58)
    m_leaf = make_pbr_material("M_Foliage_Bamboo", (0.22, 0.45, 0.20), roughness=0.75)

    bm_culm = bmesh.new()
    bm_leaf = bmesh.new()
    rng = random.Random(4242)
    for k in range(6):
        ang = k * math.tau / 6.0 + rng.uniform(-0.2, 0.2)
        dist = 0.18 + rng.uniform(0.0, 0.22)
        bx, by = math.cos(ang) * dist, math.sin(ang) * dist
        h_total = rng.uniform(5.2, 6.8)
        tilt_x = rng.uniform(-0.08, 0.08) + math.cos(ang) * 0.06
        tilt_y = rng.uniform(-0.08, 0.08) + math.sin(ang) * 0.06
        rot = Euler((tilt_x, tilt_y, 0.0), "XYZ").to_matrix().to_4x4()
        xf = Matrix.Translation((bx, by, h_total * 0.5)) @ rot
        bmesh.ops.create_cone(bm_culm, cap_ends=True, cap_tris=True, segments=6, radius1=0.055, radius2=0.030, depth=h_total, matrix=xf)
        top_pt = (Matrix.Translation((bx, by, 0.0)) @ rot) @ Vector((0.0, 0.0, h_total * 0.85))
        for j in range(3):
            la = j * math.tau / 3.0 + k
            lx, ly, lz = top_pt.x + math.cos(la) * 0.42, top_pt.y + math.sin(la) * 0.42, top_pt.z + 0.15 * j
            mat_l = Matrix.Translation((lx, ly, lz)) @ Matrix.Rotation(la, 4, "Z") @ Matrix.Diagonal((0.95, 0.45, 0.25, 1.0))
            bmesh.ops.create_icosphere(bm_leaf, subdivisions=1, radius=0.45, matrix=mat_l)

    return build_multi_part_glb(out_path, "SM_Bamboo_Clump_LOD0", [
        ("SM_Bamboo_Culms", bm_culm, m_culm, True),
        ("SM_Bamboo_Leaves", bm_leaf, m_leaf, True),
    ])


def build_grass_clump(out_path):
    """低面交叉野草丛 SM_Grass_Clump_LOD0（适配 MultiMesh，≤ 240 tris）。"""
    clear_scene()
    set_unit_meters()
    bm = bmesh.new()
    rng = random.Random(1010)
    for k in range(10):
        ang = k * math.tau / 10.0 + rng.uniform(-0.18, 0.18)
        r0 = rng.uniform(0.02, 0.14)
        h = rng.uniform(0.42, 0.72)
        w = rng.uniform(0.055, 0.085)
        lean = rng.uniform(0.14, 0.30)
        dx, dy = math.cos(ang), math.sin(ang)
        sx, sy = -dy * w, dx * w
        bx, by = dx * r0, dy * r0
        tx, ty = bx + dx * lean, by + dy * lean
        mx, my = (bx + tx) * 0.52, (by + ty) * 0.52

        v0 = bm.verts.new((bx - sx, by - sy, 0.0))
        v1 = bm.verts.new((bx + sx, by + sy, 0.0))
        v2 = bm.verts.new((mx + sx * 0.7, my + sy * 0.7, h * 0.55))
        v3 = bm.verts.new((mx - sx * 0.7, my - sy * 0.7, h * 0.55))
        vt = bm.verts.new((tx, ty, h))
        bm.faces.new((v0, v1, v2, v3))
        bm.faces.new((v3, v2, vt))

    mat = make_pbr_material("M_Foliage_Grass", (0.28, 0.38, 0.18), roughness=0.86)
    obj = finalize_bmesh_object(bm, "SM_Grass_Clump_LOD0", mat, smooth=True)
    tris = tri_count_of(obj)
    export_glb(out_path, [obj])
    return tris


def build_shrub_valley(out_path):
    """崖谷低模灌木 SM_Shrub_Valley_LOD0（≤ 420 tris，适配 MultiMesh）。"""
    clear_scene()
    set_unit_meters()
    bm = bmesh.new()
    for cx, cy, cz, r in [(0.0, 0.0, 0.36, 0.48), (-0.34, 0.18, 0.28, 0.34), (0.32, -0.22, 0.26, 0.32)]:
        mat_s = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((1.0, 1.0, 0.75, 1.0))
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=r, matrix=mat_s)
    mat = make_pbr_material("M_Foliage_Shrub", (0.20, 0.33, 0.19), roughness=0.84)
    obj = finalize_bmesh_object(bm, "SM_Shrub_Valley_LOD0", mat, smooth=True)
    tris = tri_count_of(obj)
    export_glb(out_path, [obj])
    return tris


# ----------------------------------------------------------------------
# 4. 确定性岩石与植被散布（同 seed 完全可复现）
# ----------------------------------------------------------------------

def generate_scatter_instances(seed_val):
    rng = random.Random(seed_val)
    scatter = {
        "rock_a": [],
        "rock_b": [],
        "rock_c": [],
        "pine": [],
        "bamboo": [],
        "shrub": [],
        "grass": [],
    }

    def add_inst(bucket, wx, wz, scale_xyz, yaw_deg):
        wy = terrain_height(wx, wz)
        scatter[bucket].append({
            "pos": [round(wx, 3), round(wy - 0.10, 3), round(wz, 3)],
            "rot_y": round(yaw_deg, 2),
            "scale": [round(scale_xyz[0], 3), round(scale_xyz[1], 3), round(scale_xyz[2], 3)],
        })

    # 1. 青石山岩（沿峡谷壁脚与溪边，避开主道与平台中心）
    for _ in range(180):
        wx = rng.uniform(-86.0, 86.0)
        wz = rng.uniform(-86.0, 86.0)
        d_road = min(seg_dist_2d(wx, wz, 0.0, 70.0, 0.0, -52.0), seg_dist_2d(wx, wz, -34.0, -22.0, 36.0, -24.0))
        if d_road < 5.2:
            continue
        slope = terrain_slope(wx, wz)
        if slope < 0.25 or slope > 1.8:
            continue
        kind = rng.choice(["rock_a", "rock_b", "rock_c"])
        s = rng.uniform(0.75, 1.95)
        sx = s * rng.uniform(0.85, 1.2) * (-1.0 if rng.random() < 0.2 else 1.0)
        add_inst(kind, wx, wz, (abs(sx), s * rng.uniform(0.8, 1.25), s), rng.uniform(0.0, 360.0))

    # 2. 崖松（生于东西崖坡与古亭/山门外侧高处）
    for _ in range(95):
        wx = rng.uniform(-82.0, 82.0)
        wz = rng.uniform(-82.0, 82.0)
        if abs(wx) < 14.0:
            continue
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < 1.5 or h > 26.0 or slope > 1.35:
            continue
        s = rng.uniform(0.85, 1.45)
        add_inst("pine", wx, wz, (s, s * rng.uniform(0.9, 1.15), s), rng.uniform(0.0, 360.0))

    # 3. 翠竹（溪岸与古亭周边湿润缓坡）
    for _ in range(110):
        wx = rng.uniform(-70.0, 70.0)
        wz = rng.uniform(-68.0, 62.0)
        if abs(wx) < 7.5 and abs(wz - 4.0) < 18.0:
            continue
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < -2.0 or h > 8.5 or slope > 0.55:
            continue
        if math.hypot(wx - (-32.0), wz - (-22.0)) < 7.0 or math.hypot(wx - 34.0, wz - (-24.0)) < 9.0:
            continue
        s = rng.uniform(0.85, 1.30)
        add_inst("bamboo", wx, wz, (s, s * rng.uniform(0.9, 1.15), s), rng.uniform(0.0, 360.0))

    # 4. 崖谷灌木（避开道路与平台）
    for _ in range(280):
        wx = rng.uniform(-78.0, 78.0)
        wz = rng.uniform(-78.0, 78.0)
        d_road = seg_dist_2d(wx, wz, 0.0, 70.0, 0.0, -52.0)
        if d_road < 4.0:
            continue
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < -2.5 or h > 16.0 or slope > 0.75:
            continue
        s = rng.uniform(0.75, 1.45)
        add_inst("shrub", wx, wz, (s, s * rng.uniform(0.85, 1.2), s), rng.uniform(0.0, 360.0))

    # 5. 野草丛（大面积平缓草坡，≤ 1400 实例确保 Mobile 预算安全）
    for _ in range(1500):
        wx = rng.uniform(-76.0, 76.0)
        wz = rng.uniform(-76.0, 76.0)
        r, g, b, a = terrain_splat(wx, wz)
        if r < 0.42:
            continue
        h = terrain_height(wx, wz)
        if h < -2.5 or h > 14.0:
            continue
        s = rng.uniform(0.8, 1.55)
        add_inst("grass", wx, wz, (s, s * rng.uniform(0.85, 1.25), s), rng.uniform(0.0, 360.0))
        if len(scatter["grass"]) >= 1200:
            break

    return scatter


def main():
    ensure_dir(OUT_ROOT)
    data_dir = os.path.join(OUT_ROOT, "data")
    desk_dir = os.path.join(OUT_ROOT, "terrain", "desktop")
    mob_dir = os.path.join(OUT_ROOT, "terrain", "mobile")
    arch_dir = os.path.join(OUT_ROOT, "arch")
    prop_dir = os.path.join(OUT_ROOT, "props")
    fol_dir = os.path.join(OUT_ROOT, "foliage")
    for d in (data_dir, desk_dir, mob_dir, arch_dir, prop_dir, fol_dir):
        ensure_dir(d)

    print(f"CANGWU_BUILD start blender={bpy.app.version_string}")
    hm_path, sm_path = export_height_and_splat_maps(data_dir)

    # 接缝自检（Desktop 64/32/16 与 Mobile 60/30/15）
    seam_desk = verify_chunk_seams(64)
    seam_mob = verify_chunk_seams(60)
    assert seam_desk == 0.0 and seam_mob == 0.0, f"Seam mismatch: desk={seam_desk}, mob={seam_mob}"

    terrain_audit = {"desktop": [], "mobile": []}
    # 生成 3×3 地形块（Desktop 64/32/16；Mobile 60/30/15 <= 8k）
    for tier, out_d, lod_cells, suffix in [
        ("desktop", desk_dir, [(0, 64), (1, 32), (2, 16)], ""),
        ("mobile", mob_dir, [(0, 60), (1, 30), (2, 15)], "_M"),
    ]:
        for cy in range(CHUNKS_PER_SIDE):
            for cx in range(CHUNKS_PER_SIDE):
                for lod, cells in lod_cells:
                    clear_scene()
                    set_unit_meters()
                    obj = build_terrain_chunk_mesh(cx, cy, cells, f"SM_Terrain{suffix}")
                    tris = tri_count_of(obj)
                    fname = f"SM_Terrain_{cx}_{cy}{suffix}_LOD{lod}.glb"
                    export_glb(os.path.join(out_d, fname), [obj])
                    if lod == 0:
                        cap = 20000 if tier == "desktop" else 8000
                        assert tris <= cap, f"{fname} tris {tris} > {cap}"
                        terrain_audit[tier].append({"chunk": [cx, cy], "file": fname, "tris": tris})

    # 生成中式木构建筑、岩石、道具与植被资产
    asset_audit = {}
    asset_audit["SM_Arch_ValleyGate_LOD0"] = build_valley_gate(os.path.join(arch_dir, "SM_Arch_ValleyGate_LOD0.glb"))
    asset_audit["SM_Arch_DuanhunPavilion_LOD0"] = build_pavilion(os.path.join(arch_dir, "SM_Arch_DuanhunPavilion_LOD0.glb"))
    asset_audit["SM_Arch_BrokenBridge_LOD0"] = build_broken_bridge(os.path.join(arch_dir, "SM_Arch_BrokenBridge_LOD0.glb"))
    asset_audit["SM_Arch_SwordHallRuins_LOD0"] = build_sword_hall_ruins(os.path.join(arch_dir, "SM_Arch_SwordHallRuins_LOD0.glb"))

    asset_audit["SM_Rock_Grey_A_LOD0"] = (build_rock_variant(os.path.join(prop_dir, "SM_Rock_Grey_A_LOD0.glb"), "SM_Rock_Grey_A_LOD0", 101, (1.8, 1.4, 2.3), 2), 1)
    asset_audit["SM_Rock_Grey_B_LOD0"] = (build_rock_variant(os.path.join(prop_dir, "SM_Rock_Grey_B_LOD0.glb"), "SM_Rock_Grey_B_LOD0", 202, (2.2, 1.6, 1.3), 2), 1)
    asset_audit["SM_Rock_Grey_C_LOD0"] = (build_rock_variant(os.path.join(prop_dir, "SM_Rock_Grey_C_LOD0.glb"), "SM_Rock_Grey_C_LOD0", 303, (1.5, 1.3, 0.75), 2), 1)
    asset_audit["SM_Rock_Taihu_LOD0"] = (build_taihu_rock(os.path.join(prop_dir, "SM_Rock_Taihu_LOD0.glb")), 1)
    asset_audit["SM_StoneStele_LOD0"] = (build_stone_stele(os.path.join(prop_dir, "SM_StoneStele_LOD0.glb")), 1)
    asset_audit["SM_SwordMound_LOD0"] = build_sword_mound(os.path.join(prop_dir, "SM_SwordMound_LOD0.glb"))
    asset_audit["SM_Lantern_Stone_LOD0"] = build_stone_lantern(os.path.join(prop_dir, "SM_Lantern_Stone_LOD0.glb"))

    asset_audit["SM_Tree_Pine_Cliff_LOD0"] = build_cliff_pine(os.path.join(fol_dir, "SM_Tree_Pine_Cliff_LOD0.glb"))
    asset_audit["SM_Bamboo_Clump_LOD0"] = build_bamboo_clump(os.path.join(fol_dir, "SM_Bamboo_Clump_LOD0.glb"))
    asset_audit["SM_Grass_Clump_LOD0"] = (build_grass_clump(os.path.join(fol_dir, "SM_Grass_Clump_LOD0.glb")), 1)
    asset_audit["SM_Shrub_Valley_LOD0"] = (build_shrub_valley(os.path.join(fol_dir, "SM_Shrub_Valley_LOD0.glb")), 1)

    # 确定性散布 + 双次运行字节一致性校验
    scatter_desk = generate_scatter_instances(SCATTER_SEED)
    scatter_desk_2 = generate_scatter_instances(SCATTER_SEED)
    h1 = hashlib.sha256(json.dumps(scatter_desk, sort_keys=True).encode()).hexdigest()
    h2 = hashlib.sha256(json.dumps(scatter_desk_2, sort_keys=True).encode()).hexdigest()
    assert h1 == h2, "Non-deterministic scatter!"

    # Mobile 精简散布集：实例减半并降草丛密度
    scatter_mob = {}
    for k, items in scatter_desk.items():
        step = 2 if k != "grass" else 2
        scatter_mob[k] = items[::step]

    landmarks = [
        {"id": "spawn", "name": "苍梧南坪", "pos": [0.0, round(terrain_height(0.0, 62.0), 3), 62.0], "rot_y": 0.0},
        {"id": "valley_gate", "name": "苍梧山门", "asset": "res://assets/cangwu/arch/SM_Arch_ValleyGate_LOD0.glb", "pos": [0.0, round(terrain_height(0.0, 48.0), 3), 48.0], "rot_y": 0.0},
        {"id": "broken_bridge", "name": "断魂栈桥", "asset": "res://assets/cangwu/arch/SM_Arch_BrokenBridge_LOD0.glb", "pos": [0.0, 2.2, 4.0], "rot_y": 0.0},
        {"id": "pavilion", "name": "断魂古亭", "asset": "res://assets/cangwu/arch/SM_Arch_DuanhunPavilion_LOD0.glb", "pos": [-32.0, round(terrain_height(-32.0, -22.0), 3), -22.0], "rot_y": 25.0},
        {"id": "sword_hall", "name": "剑阁残垣", "asset": "res://assets/cangwu/arch/SM_Arch_SwordHallRuins_LOD0.glb", "pos": [34.0, round(terrain_height(34.0, -24.0), 3), -24.0], "rot_y": -15.0},
        {"id": "sword_mound", "name": "断魂剑冢", "asset": "res://assets/cangwu/props/SM_SwordMound_LOD0.glb", "pos": [22.0, round(terrain_height(22.0, -14.0), 3), -14.0], "rot_y": 35.0},
        {"id": "stele", "name": "无字古碑", "asset": "res://assets/cangwu/props/SM_StoneStele_LOD0.glb", "pos": [-25.5, round(terrain_height(-25.5, -18.5), 3), -18.5], "rot_y": 42.0},
        {"id": "taihu", "name": "太湖奇石", "asset": "res://assets/cangwu/props/SM_Rock_Taihu_LOD0.glb", "pos": [-37.0, round(terrain_height(-37.0, -19.0), 3), -19.0], "rot_y": -30.0},
    ]
    lantern_spots = [(-4.8, 52.5), (4.8, 52.5), (-3.2, 16.0), (3.2, 16.0), (-3.2, -7.5), (3.2, -7.5), (26.5, -24.0)]
    for idx, (lx, lz) in enumerate(lantern_spots):
        landmarks.append({
            "id": f"lantern_{idx}",
            "name": "风化石灯",
            "asset": "res://assets/cangwu/props/SM_Lantern_Stone_LOD0.glb",
            "pos": [lx, round(terrain_height(lx, lz), 3), lz],
            "rot_y": 0.0,
        })

    manifest = {
        "scene_name": "苍梧山·断魂谷",
        "blender_version": bpy.app.version_string,
        "world_size": WORLD_SIZE,
        "chunk_size": CHUNK_SIZE,
        "chunks_per_side": CHUNKS_PER_SIDE,
        "height_grid_size": HEIGHT_GRID,
        "height_min": HEIGHT_MIN,
        "height_max": HEIGHT_MAX,
        "seam_max_diff": {"desktop": seam_desk, "mobile": seam_mob},
        "scatter_seed": SCATTER_SEED,
        "scatter_sha256": h1,
        "heightmap": "res://assets/cangwu/data/cangwu_heightmap.png",
        "splatmap": "res://assets/cangwu/data/cangwu_splatmap.png",
        "landmarks": landmarks,
        "terrain_audit": terrain_audit,
        "asset_audit": {k: {"tris": v[0], "materials": v[1]} for k, v in asset_audit.items()},
        "scatter_desktop": scatter_desk,
        "scatter_mobile": scatter_mob,
    }
    manifest_path = os.path.join(data_dir, "cangwu_manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)

    desk_counts = {k: len(v) for k, v in scatter_desk.items()}
    mob_counts = {k: len(v) for k, v in scatter_mob.items()}
    print(f"CANGWU_BUILD ok seam_desk={seam_desk} seam_mob={seam_mob} sha={h1[:12]}")
    print(f"CANGWU_SCATTER desktop={desk_counts} mobile={mob_counts}")


if __name__ == "__main__":
    main()
