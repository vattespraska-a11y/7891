# -*- coding: utf-8 -*-
"""
东海沧江·听涛古渡（192m × 192m 3×3 滨海大河场景地形分块 + 散点清单）Blender 5.3.0 生成脚本。
包含地形要素（水平面 Y = 0.0）：
  - 沧江主河道：西北群山间斜穿入海（床深 -3.8m）
  - 东海听涛湾：南侧与东南开阔海湾（沙岸缓坡入海、海床深 -5.5m、海外礁岛）
  - 望海崖角：东侧观海高台（+6.4m）与古亭
  - 听涛古渡广场：东北侧青石渡口广场（+2.6m）直通入水木栈桥与乌篷小舟
  - 西崖飞瀑潭：西侧崖壁（+18m）接飞瀑落入江湾

运行：
  "G:\\反重力\\New Folder\\blender.exe" --background --python-exit-code 1 --python tools/blender/build_donghai_jiangdu.py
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

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_ROOT = os.path.join(REPO_ROOT, "assets", "donghai")
WORLD_SIZE = 192.0
HALF_WORLD = WORLD_SIZE * 0.5
CHUNK_SIZE = 64.0
CHUNKS_PER_SIDE = 3
HEIGHT_GRID = 193
HEIGHT_MIN = -8.0
HEIGHT_MAX = 40.0
WATER_LEVEL = 0.0
SCATTER_SEED = 20261206


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_unit_meters():
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def ensure_dir(path):
    os.makedirs(path, exist_ok=True)


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / max(1e-6, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def seg_dist_2d(px, pz, ax, az, bx, bz):
    abx, abz = bx - ax, bz - az
    denom = max(1e-5, abx * abx + abz * abz)
    t = max(0.0, min(1.0, ((px - ax) * abx + (pz - az) * abz) / denom))
    return math.hypot(px - (ax + abx * t), pz - (az + abz * t))


def river_dist(wx, wz):
    """Polyline distance to the Cangjiang Great River curving from NW into East Sea."""
    pts = [
        (-74.0, -96.0),
        (-50.0, -56.0),
        (-28.0, -24.0),
        (-8.0, 2.0),
        (12.0, 28.0),
    ]
    best = 1e6
    for i in range(len(pts) - 1):
        d = seg_dist_2d(wx, wz, pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1])
        best = min(best, d)
    return best


def terrain_height(wx, wz):
    """连续可微滨海大江地形（水面统一在 Y=0.0）。"""
    # 起伏海岸丘陵基底
    h = (
        2.4
        + 1.35 * math.sin(wx * 0.040 + 0.6) * math.cos(wz * 0.038 - 0.3)
        + 0.45 * math.sin(wx * 0.11 + wz * 0.08)
        + 0.18 * math.cos((wx - wz) * 0.19)
    )

    # 1. 北缘与西北崇山峻岭
    h += smoothstep(-32.0, -88.0, wz) * (10.5 + 4.5 * math.sin(wx * 0.07))
    # 2. 西侧飞瀑绝壁（wx < -34）
    west_cliff = smoothstep(-28.0, -76.0, wx) * (1.0 - smoothstep(22.0, 62.0, wz))
    h += (west_cliff ** 1.2) * (19.0 + 3.0 * math.cos(wz * 0.10))

    # 3. 沧江大河切割（主河槽宽 ~26-34m，床深 -3.8m）
    rd = river_dist(wx, wz)
    river_width = 13.0 + smoothstep(-60.0, 25.0, wz) * 6.5
    river_cut = 1.0 - smoothstep(river_width * 0.55, river_width * 1.45, rd)
    h = lerp(h, -3.8, river_cut * 0.96)

    # 4. 南向东海听涛湾（自 z=+12 起向东南坡入海湾，海床深 -5.5m）
    shore_z = 16.0 - 10.0 * math.sin(wx * 0.036 + 0.5) - smoothstep(10.0, 70.0, wx) * 8.0
    bay_mask = smoothstep(shore_z - 10.0, shore_z + 24.0, wz)
    # 保护东侧望海崖角不被大海削平
    cape_protect = 1.0 - smoothstep(16.0, 32.0, math.hypot(wx - 58.0, wz - (-16.0)))
    bay_mask *= (1.0 - cape_protect * 0.90)
    sea_depth = lerp(-1.2, -5.6, smoothstep(shore_z + 8.0, shore_z + 52.0, wz))
    h = lerp(h, sea_depth, bay_mask)

    # 海外礁石浅滩（东南近海出露小岛，适合种松树与石灯）
    shoal_w = 1.0 - smoothstep(5.5, 13.5, math.hypot(wx - 48.0, wz - 42.0))
    h = lerp(h, 2.2, shoal_w)

    # 5. 东侧望海崖（观海高台 +6.4m）
    cape_w = 1.0 - smoothstep(8.5, 18.0, math.hypot(wx - 58.0, wz - (-16.0)))
    h = lerp(h, 6.4, cape_w)

    # 6. 东北侧听涛古渡广场（+2.6m，角色出生与村镇主建筑区）
    plaza_w = 1.0 - smoothstep(12.0, 21.0, math.hypot(wx - 24.0, wz - (-34.0)))
    h = lerp(h, 2.6, plaza_w)

    # 7. 广场至江边木栈桥坡道 (24,-34) -> (3,-14)
    d_ferry = seg_dist_2d(wx, wz, 24.0, -34.0, 3.0, -14.0)
    ferry_w = 1.0 - smoothstep(3.0, 6.2, d_ferry)
    t_ferry = smoothstep(-32.0, -13.0, wz)
    h = lerp(h, lerp(2.6, 1.35, t_ferry), ferry_w * 0.92)

    # 8. 广场至东海沙滩与望海崖道路 (24,-34) -> (58,-16) & (24,-34) -> (32,12)
    d_cape_road = seg_dist_2d(wx, wz, 24.0, -34.0, 58.0, -16.0)
    cape_road_w = 1.0 - smoothstep(2.4, 5.2, d_cape_road)
    h = lerp(h, lerp(2.6, 6.4, smoothstep(24.0, 58.0, wx)), cape_road_w * 0.85)

    d_beach_road = seg_dist_2d(wx, wz, 24.0, -34.0, 34.0, 8.0)
    beach_road_w = 1.0 - smoothstep(2.6, 5.6, d_beach_road)
    h = lerp(h, lerp(2.6, 1.15, smoothstep(-30.0, 8.0, wz)), beach_road_w * 0.86)

    # 9. 西崖飞瀑潭水池 (-38, -22) 与崖台 (-48, -22)
    fall_pool_w = 1.0 - smoothstep(5.0, 12.0, math.hypot(wx - (-36.0), wz - (-20.0)))
    h = lerp(h, -2.6, fall_pool_w * 0.88)

    return max(HEIGHT_MIN, min(HEIGHT_MAX, h))


def terrain_slope(wx, wz, eps=0.75):
    hx = (terrain_height(wx + eps, wz) - terrain_height(wx - eps, wz)) / (2.0 * eps)
    hz = (terrain_height(wx, wz + eps) - terrain_height(wx, wz - eps)) / (2.0 * eps)
    return math.hypot(hx, hz)


def terrain_splat(wx, wz):
    """RGBA: R=青草丘坡, G=崖石玄岩, B=沙滩/古渡石阶路, A=江畔青苔砾石."""
    h = terrain_height(wx, wz)
    slope = terrain_slope(wx, wz)

    plaza_w = 1.0 - smoothstep(9.0, 16.0, math.hypot(wx - 24.0, wz - (-34.0)))
    cape_w = 1.0 - smoothstep(6.0, 11.0, math.hypot(wx - 58.0, wz - (-16.0)))
    d_roads = min(
        seg_dist_2d(wx, wz, 24.0, -34.0, 3.0, -14.0),
        seg_dist_2d(wx, wz, 24.0, -34.0, 58.0, -16.0),
        seg_dist_2d(wx, wz, 24.0, -34.0, 34.0, 8.0),
    )
    road_w = max(plaza_w, cape_w, 1.0 - smoothstep(2.0, 4.6, d_roads))

    # 沙滩/浅滩带（水线 -1.5m .. +1.6m）
    sand_w = (1.0 - smoothstep(0.6, 2.2, abs(h - 0.1))) * (1.0 - smoothstep(0.35, 0.70, slope))
    rock_w = max(smoothstep(0.46, 0.92, slope), smoothstep(11.0, 22.0, h))
    grass_w = max(0.05, 1.0 - rock_w) * (1.0 - 0.65 * sand_w) * (1.0 - 0.75 * road_w)

    a = max(road_w * 0.90, (1.0 - smoothstep(0.0, 2.5, abs(h))) * 0.35)
    b = max(sand_w * 0.90, road_w * 0.45)
    g = rock_w * (1.0 - a * 0.7)
    r = grass_w * (1.0 - a * 0.85) * (1.0 - b * 0.6)
    s = max(1e-5, r + g + b + a)
    return (r / s, g / s, b / s, a / s)


def write_png(path, width, height, bit_depth, color_type, raw_rows):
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
    h_rows, s_rows = [], []
    inv_span = 1.0 / (HEIGHT_MAX - HEIGHT_MIN)
    for iz in range(HEIGHT_GRID):
        wz = -HALF_WORLD + float(iz) * (WORLD_SIZE / float(HEIGHT_GRID - 1))
        h_row = bytearray()
        s_row = bytearray()
        for ix in range(HEIGHT_GRID):
            wx = -HALF_WORLD + float(ix) * (WORLD_SIZE / float(HEIGHT_GRID - 1))
            hv = terrain_height(wx, wz)
            norm_h = max(0.0, min(1.0, (hv - HEIGHT_MIN) * inv_span))
            h_row.extend(struct.pack("!H", int(round(norm_h * 65535.0))))
            r, g, b, a = terrain_splat(wx, wz)
            s_row.extend((
                int(round(r * 255.0)),
                int(round(g * 255.0)),
                int(round(b * 255.0)),
                int(round(a * 255.0)),
            ))
        h_rows.append(bytes(h_row))
        s_rows.append(bytes(s_row))

    hm_path = os.path.join(data_dir, "donghai_heightmap.png")
    sm_path = os.path.join(data_dir, "donghai_splatmap.png")
    write_png(hm_path, HEIGHT_GRID, HEIGHT_GRID, 16, 0, h_rows)
    write_png(sm_path, HEIGHT_GRID, HEIGHT_GRID, 8, 6, s_rows)
    return hm_path, sm_path


def verify_chunk_seams(cells):
    max_diff = 0.0
    for cy in range(CHUNKS_PER_SIDE):
        for cx in range(CHUNKS_PER_SIDE):
            x0 = -HALF_WORLD + float(cx) * CHUNK_SIZE
            z0 = -HALF_WORLD + float(cy) * CHUNK_SIZE
            if cx + 1 < CHUNKS_PER_SIDE:
                right_x0 = -HALF_WORLD + float(cx + 1) * CHUNK_SIZE
                for j in range(cells + 1):
                    wz = z0 + float(j) * (CHUNK_SIZE / float(cells))
                    max_diff = max(max_diff, abs(terrain_height(x0 + CHUNK_SIZE, wz) - terrain_height(right_x0, wz)))
            if cy + 1 < CHUNKS_PER_SIDE:
                top_z0 = -HALF_WORLD + float(cy + 1) * CHUNK_SIZE
                for i in range(cells + 1):
                    wx = x0 + float(i) * (CHUNK_SIZE / float(cells))
                    max_diff = max(max_diff, abs(terrain_height(wx, z0 + CHUNK_SIZE) - terrain_height(wx, top_z0)))
    return max_diff


def export_glb(filepath, objects):
    ensure_dir(os.path.dirname(filepath))
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    if objects:
        bpy.context.view_layer.objects.active = objects[0]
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


def build_terrain_chunk_mesh(cx, cy, cells, prefix):
    x0 = -HALF_WORLD + float(cx) * CHUNK_SIZE
    z0 = -HALF_WORLD + float(cy) * CHUNK_SIZE
    name = f"{prefix}_{cx}_{cy}"

    bm = bmesh.new()
    verts = []
    for j in range(cells + 1):
        row = []
        vz_world = z0 + float(j) * (CHUNK_SIZE / float(cells))
        for i in range(cells + 1):
            vx_world = x0 + float(i) * (CHUNK_SIZE / float(cells))
            vh = terrain_height(vx_world, vz_world)
            row.append(bm.verts.new((vx_world, -vz_world, vh)))
        verts.append(row)

    bm.verts.ensure_lookup_table()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    col_layer = bm.loops.layers.color.new("Col")

    for j in range(cells):
        for i in range(cells):
            v00, v10, v11, v01 = verts[j][i], verts[j][i + 1], verts[j + 1][i + 1], verts[j + 1][i]
            face = bm.faces.new((v00, v01, v11, v10))
            face.smooth = True
            for loop in face.loops:
                co = loop.vert.co
                wx, wz = co.x, -co.y
                loop[uv_layer].uv = ((wx + HALF_WORLD) / WORLD_SIZE, (wz + HALF_WORLD) / WORLD_SIZE)
                loop[col_layer] = terrain_splat(wx, wz)

    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    if hasattr(mesh, "color_attributes") and len(mesh.color_attributes) > 0:
        mesh.color_attributes.active_color = mesh.color_attributes[0]

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mat = bpy.data.materials.new("M_Donghai_Splat")
    mat.use_nodes = True
    obj.data.materials.append(mat)
    mesh.calc_loop_triangles()
    return obj, len(mesh.loop_triangles)


def generate_scatter(seed_val):
    rng = random.Random(seed_val)
    scatter = {"pine": [], "willow": [], "bamboo": [], "rock": [], "bush": [], "lotus": []}

    def add_pt(bucket, wx, wz, s, yaw):
        wy = terrain_height(wx, wz)
        scatter[bucket].append({
            "pos": [round(wx, 3), round(wy - 0.08, 3), round(wz, 3)],
            "rot_y": round(yaw, 2),
            "scale": [round(s, 3), round(s * rng.uniform(0.92, 1.12), 3), round(s, 3)],
        })

    for _ in range(120):
        wx, wz = rng.uniform(-84, 84), rng.uniform(-86, 40)
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < 2.2 or h > 22.0 or slope > 1.1:
            continue
        if math.hypot(wx - 24.0, wz - (-34.0)) < 14.0 or math.hypot(wx - 58.0, wz - (-16.0)) < 9.0:
            continue
        add_pt("pine", wx, wz, rng.uniform(0.85, 1.35), rng.uniform(0, 360))

    for _ in range(65):
        wx, wz = rng.uniform(-68, 72), rng.uniform(-78, 22)
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < 0.35 or h > 3.2 or slope > 0.45:
            continue
        if math.hypot(wx - 24.0, wz - (-34.0)) < 11.0:
            continue
        add_pt("willow", wx, wz, rng.uniform(0.90, 1.25), rng.uniform(0, 360))

    for _ in range(75):
        wx, wz = rng.uniform(-40, 82), rng.uniform(-84, 16)
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < 1.6 or h > 8.0 or slope > 0.50:
            continue
        if math.hypot(wx - 24.0, wz - (-34.0)) < 12.0 or math.hypot(wx - 58.0, wz - (-16.0)) < 8.5:
            continue
        add_pt("bamboo", wx, wz, rng.uniform(0.85, 1.20), rng.uniform(0, 360))

    for _ in range(140):
        wx, wz = rng.uniform(-84, 84), rng.uniform(-84, 72)
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < -1.2 or h > 18.0 or slope < 0.18 or slope > 1.4:
            continue
        if math.hypot(wx - 24.0, wz - (-34.0)) < 13.0:
            continue
        add_pt("rock", wx, wz, rng.uniform(0.80, 1.95), rng.uniform(0, 360))

    for _ in range(180):
        wx, wz = rng.uniform(-80, 82), rng.uniform(-82, 24)
        h = terrain_height(wx, wz)
        slope = terrain_slope(wx, wz)
        if h < 0.6 or h > 10.0 or slope > 0.65:
            continue
        if math.hypot(wx - 24.0, wz - (-34.0)) < 10.5:
            continue
        add_pt("bush", wx, wz, rng.uniform(0.85, 1.45), rng.uniform(0, 360))

    # Lotus & reed clusters right along shallow riverbanks (water depth -0.35..-0.05 or edge)
    for _ in range(95):
        wx, wz = rng.uniform(-62, 60), rng.uniform(-76, 20)
        h = terrain_height(wx, wz)
        if -0.55 <= h <= 0.15 and river_dist(wx, wz) > 6.5:
            scatter["lotus"].append({
                "pos": [round(wx, 3), round(WATER_LEVEL - 0.04, 3), round(wz, 3)],
                "rot_y": round(rng.uniform(0, 360), 2),
                "scale": [round(rng.uniform(0.85, 1.35), 3)] * 3,
            })
            if len(scatter["lotus"]) >= 28:
                break

    return scatter


def main():
    ensure_dir(OUT_ROOT)
    data_dir = os.path.join(OUT_ROOT, "data")
    desk_dir = os.path.join(OUT_ROOT, "terrain", "desktop")
    mob_dir = os.path.join(OUT_ROOT, "terrain", "mobile")
    for d in (data_dir, desk_dir, mob_dir):
        ensure_dir(d)

    print(f"DONGHAI_BUILD start blender={bpy.app.version_string}")
    export_height_and_splat_maps(data_dir)
    seam_desk = verify_chunk_seams(64)
    seam_mob = verify_chunk_seams(60)
    assert seam_desk == 0.0 and seam_mob == 0.0, f"Donghai seam mismatch: desk={seam_desk} mob={seam_mob}"

    terrain_audit = {"desktop": [], "mobile": []}
    for tier, out_d, lod_cells, suffix in [
        ("desktop", desk_dir, [(0, 64), (1, 32), (2, 16)], ""),
        ("mobile", mob_dir, [(0, 60), (1, 30), (2, 15)], "_M"),
    ]:
        for cy in range(CHUNKS_PER_SIDE):
            for cx in range(CHUNKS_PER_SIDE):
                for lod, cells in lod_cells:
                    clear_scene()
                    set_unit_meters()
                    obj, tris = build_terrain_chunk_mesh(cx, cy, cells, f"SM_Donghai{suffix}")
                    fname = f"SM_Donghai_{cx}_{cy}{suffix}_LOD{lod}.glb"
                    export_glb(os.path.join(out_d, fname), [obj])
                    if lod == 0:
                        cap = 20000 if tier == "desktop" else 8000
                        assert tris <= cap, f"{fname} tris {tris} > {cap}"
                        terrain_audit[tier].append({"chunk": [cx, cy], "file": fname, "tris": tris})

    scatter_desk = generate_scatter(SCATTER_SEED)
    scatter_desk_2 = generate_scatter(SCATTER_SEED)
    h1 = hashlib.sha256(json.dumps(scatter_desk, sort_keys=True).encode()).hexdigest()
    assert h1 == hashlib.sha256(json.dumps(scatter_desk_2, sort_keys=True).encode()).hexdigest()
    scatter_mob = {k: v[::2] if k != "lotus" else v[::2] for k, v in scatter_desk.items()}

    landmarks = [
        {"id": "spawn", "name": "古渡码头广场", "pos": [21.0, round(terrain_height(21.0, -32.0), 3), -32.0], "rot_y": 25.0},
        {"id": "ferry_hall", "name": "渡口客栈正堂", "asset": "res://assets/models/buildings/wuxia_hall.glb", "pos": [28.0, round(terrain_height(28.0, -40.0), 3), -40.0], "rot_y": -18.0, "height": 8.4},
        {"id": "cottage_east", "name": "渔家民居", "asset": "res://assets/models/buildings/wuxia_cottage.glb", "pos": [14.0, round(terrain_height(14.0, -42.0), 3), -42.0], "rot_y": 12.0, "height": 5.6},
        {"id": "ferry_gate", "name": "听涛渡牌坊", "asset": "res://assets/models/buildings/wuxia_village_gate.glb", "pos": [16.5, round(terrain_height(16.5, -26.0), 3), -26.0], "rot_y": 42.0, "height": 7.0},
        {"id": "tea_stall", "name": "码头茶肆", "asset": "res://assets/models/buildings/wuxia_stall.glb", "pos": [11.5, round(terrain_height(11.5, -31.0), 3), -31.0], "rot_y": 55.0, "height": 3.6},
        {"id": "cape_pavilion", "name": "望海古亭", "asset": "res://assets/models/buildings/wuxia_bamboo_pavilion.glb", "pos": [58.0, round(terrain_height(58.0, -16.0), 3), -16.0], "rot_y": -35.0, "height": 5.8},
        {"id": "beach_waystation", "name": "观澜驿亭", "asset": "res://assets/models/buildings/wuxia_waystation.glb", "pos": [35.0, round(terrain_height(35.0, 2.0), 3), 2.0], "rot_y": -20.0, "height": 6.2},
        {"id": "stele", "name": "靖海古碑", "asset": "res://assets/models/props/prop_ancient_stele.glb", "pos": [52.0, round(terrain_height(52.0, -13.0), 3), -13.0], "rot_y": -40.0, "height": 2.9},
        {"id": "river_pier", "name": "沧江木栈桥", "asset": "res://assets/models/nature/wuxia_wooden_pier.glb", "pos": [1.5, -1.25, -13.5], "rot_y": 42.0, "raw_scale": 1.15},
        {"id": "sea_pier", "name": "东海沙湾栈桥", "asset": "res://assets/models/nature/wuxia_wooden_pier.glb", "pos": [35.0, -1.25, 13.0], "rot_y": 15.0, "raw_scale": 1.10},
        {"id": "boat_river_1", "name": "乌篷游舟·江心", "asset": "res://assets/models/nature/wuxia_sampan_boat.glb", "pos": [-6.5, 0.0, -2.5], "rot_y": 32.0, "bob": True},
        {"id": "boat_river_2", "name": "乌篷渡舟·码头旁", "asset": "res://assets/models/nature/wuxia_sampan_boat.glb", "pos": [-2.2, 0.0, -17.5], "rot_y": -55.0, "bob": True},
        {"id": "boat_sea_1", "name": "乌篷渔舟·海湾", "asset": "res://assets/models/nature/wuxia_sampan_boat.glb", "pos": [24.0, 0.0, 32.0], "rot_y": 18.0, "bob": True},
        {"id": "sea_stack_1", "name": "定海礁岩·左", "asset": "res://assets/models/nature/wuxia_sea_stack.glb", "pos": [48.0, -1.0, 42.0], "rot_y": 24.0, "raw_scale": 1.15},
        {"id": "sea_stack_2", "name": "定海礁岩·远", "asset": "res://assets/models/nature/wuxia_sea_stack.glb", "pos": [-18.0, -2.5, 58.0], "rot_y": 115.0, "raw_scale": 1.35},
        {"id": "sea_stack_3", "name": "苍江江心礁", "asset": "res://assets/models/nature/wuxia_sea_stack.glb", "pos": [-34.0, -2.2, -46.0], "rot_y": -42.0, "raw_scale": 0.85},
        {"id": "waterfall_cliff", "name": "西崖飞瀑壁", "asset": "res://assets/models/nature/wuxia_waterfall_cliff.glb", "pos": [-46.0, -2.2, -20.0], "rot_y": 82.0, "raw_scale": 1.25},
        {"id": "shoal_lantern", "name": "孤屿石灯", "asset": "res://assets/models/buildings/wuxia_stone_lantern.glb", "pos": [46.0, round(terrain_height(46.0, 40.0), 3), 40.0], "rot_y": 0.0, "height": 2.4},
    ]

    manifest = {
        "scene_name": "东海沧江·听涛古渡",
        "blender_version": bpy.app.version_string,
        "world_size": WORLD_SIZE,
        "chunk_size": CHUNK_SIZE,
        "chunks_per_side": CHUNKS_PER_SIDE,
        "height_grid_size": HEIGHT_GRID,
        "height_min": HEIGHT_MIN,
        "height_max": HEIGHT_MAX,
        "water_level": WATER_LEVEL,
        "seam_max_diff": {"desktop": seam_desk, "mobile": seam_mob},
        "scatter_seed": SCATTER_SEED,
        "scatter_sha256": h1,
        "heightmap": "res://assets/donghai/data/donghai_heightmap.png",
        "splatmap": "res://assets/donghai/data/donghai_splatmap.png",
        "landmarks": landmarks,
        "terrain_audit": terrain_audit,
        "scatter_desktop": scatter_desk,
        "scatter_mobile": scatter_mob,
    }
    with open(os.path.join(data_dir, "donghai_manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)

    print(f"DONGHAI_BUILD ok seam_desk={seam_desk} seam_mob={seam_mob} sha={h1[:12]}")


if __name__ == "__main__":
    main()
