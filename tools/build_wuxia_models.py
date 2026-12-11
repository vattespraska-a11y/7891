#!/usr/bin/env python3
"""
Procedural Sculpted Wuxia 3D Character GLB Generator (Pure Python Stdlib)
Generates watertight, UV-textured, rigged & animated GLB character models for
<山河剑行> replacing TripoSR scans in both assets/glb/ and assets/glb/opt/.
"""

import json
import math
import os
import struct
import zlib

# ==============================================================================
# Math & Quaternion Utilities
# ==============================================================================

def v_add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])

def v_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])

def v_mul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)

def v_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )

def v_norm(a):
    l = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])
    if l < 1e-9:
        return (0.0, 1.0, 0.0)
    return (a[0] / l, a[1] / l, a[2] / l)

def quat_from_euler(rx, ry, rz):
    """XYZ Euler radians -> GLTF quaternion (x, y, z, w)."""
    cx, sx = math.cos(rx * 0.5), math.sin(rx * 0.5)
    cy, sy = math.cos(ry * 0.5), math.sin(ry * 0.5)
    cz, sz = math.cos(rz * 0.5), math.sin(rz * 0.5)
    w = cx * cy * cz - sx * sy * sz
    x = sx * cy * cz + cx * sy * sz
    y = cx * sy * cz - sx * cy * sz
    z = cx * cy * sz + sx * sy * cz
    return (x, y, z, w)

def lerp(a, b, t):
    return a + (b - a) * t

def clamp(x, lo, hi):
    return lo if x < lo else (hi if x > hi else x)

def smoothstep(e0, e1, x):
    t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)

# ==============================================================================
# Minimal Pure-Python PNG Writer (for Embedded Character Texture Atlases)
# ==============================================================================

def make_png_bytes(width, height, pixels):
    """pixels: flat bytearray/bytes of RGBA length width*height*4."""
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)  # filter type 0
        raw.extend(pixels[y * stride : (y + 1) * stride])

    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=6)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")

class Canvas:
    def __init__(self, w, h, bg=(220, 218, 212, 255)):
        self.w = w
        self.h = h
        self.buf = bytearray(w * h * 4)
        self.fill_rect(0, 0, w, h, bg)

    def _blend(self, x, y, col):
        if x < 0 or y < 0 or x >= self.w or y >= self.h:
            return
        i = (y * self.w + x) * 4
        r, g, b, a = col
        if a >= 254:
            self.buf[i] = r
            self.buf[i + 1] = g
            self.buf[i + 2] = b
            self.buf[i + 3] = 255
        elif a > 0:
            fa = a / 255.0
            ia = 1.0 - fa
            self.buf[i] = int(self.buf[i] * ia + r * fa)
            self.buf[i + 1] = int(self.buf[i + 1] * ia + g * fa)
            self.buf[i + 2] = int(self.buf[i + 2] * ia + b * fa)
            self.buf[i + 3] = 255

    def fill_rect(self, x0, y0, x1, y1, col):
        x0 = max(0, int(x0))
        y0 = max(0, int(y0))
        x1 = min(self.w, int(x1))
        y1 = min(self.h, int(y1))
        r, g, b, a = col
        for y in range(y0, y1):
            for x in range(x0, x1):
                if a >= 254:
                    i = (y * self.w + x) * 4
                    self.buf[i] = r
                    self.buf[i + 1] = g
                    self.buf[i + 2] = b
                    self.buf[i + 3] = 255
                else:
                    self._blend(x, y, col)

    def fill_grad_v(self, x0, y0, x1, y1, col_top, col_bot, noise_amt=0):
        x0, y0 = max(0, int(x0)), max(0, int(y0))
        x1, y1 = min(self.w, int(x1)), min(self.h, int(y1))
        h = max(1, y1 - y0 - 1)
        for y in range(y0, y1):
            t = (y - y0) / h
            r = int(lerp(col_top[0], col_bot[0], t))
            g = int(lerp(col_top[1], col_bot[1], t))
            b = int(lerp(col_top[2], col_bot[2], t))
            for x in range(x0, x1):
                fold = 0
                if noise_amt > 0:
                    fold = int(math.sin(x * 0.35 + y * 0.12) * noise_amt)
                self._blend(x, y, (clamp(r + fold, 0, 255), clamp(g + fold, 0, 255), clamp(b + fold, 0, 255), 255))

    def fill_ellipse(self, cx, cy, rx, ry, col):
        x0 = max(0, int(cx - rx - 1))
        x1 = min(self.w, int(cx + rx + 2))
        y0 = max(0, int(cy - ry - 1))
        y1 = min(self.h, int(cy + ry + 2))
        for y in range(y0, y1):
            dy = (y - cy) / max(ry, 0.5)
            for x in range(x0, x1):
                dx = (x - cx) / max(rx, 0.5)
                d = dx * dx + dy * dy
                if d <= 1.0:
                    aa = 1.0 if d < 0.72 else smoothstep(1.0, 0.72, d)
                    self._blend(x, y, (col[0], col[1], col[2], int(col[3] * aa)))

    def line(self, x0, y0, x1, y1, width, col):
        steps = max(2, int(math.hypot(x1 - x0, y1 - y0) * 2))
        r = width * 0.5
        for s in range(steps + 1):
            t = s / steps
            px = lerp(x0, x1, t)
            py = lerp(y0, y1, t)
            self.fill_ellipse(px, py, r, r, col)

    def to_png(self):
        return make_png_bytes(self.w, self.h, self.buf)


# UV Regions in 256x256 Atlas (u in [0,1], v in [0,1], v=0 is top in canvas):
# Top-Left  [0.00..0.50, 0.00..0.50] : Face (center u=0.25, v=0.25)
# Top-Right [0.50..1.00, 0.00..0.50] : Hair (striated dark hair sheen)
# Bot-Left  [0.00..0.50, 0.50..0.75] : Upper Tunic / Lapel / Trim
# Bot-Left2 [0.00..0.50, 0.75..1.00] : Lower Skirt / Robe Hem
# Bot-Right [0.50..1.00, 0.50..0.75] : Sash / Belt / Clasp / Bracers
# Bot-Right2[0.50..1.00, 0.75..1.00] : Trousers & Dark Boots

def build_character_texture(spec):
    c = Canvas(256, 256, bg=spec["robe"] + (255,))
    skin = spec["skin"]
    skin_shadow = tuple(max(0, int(v * 0.86)) for v in skin)
    hair = spec["hair"]
    hair_hi = spec.get("hair_hi", tuple(min(255, int(v * 1.35 + 16)) for v in hair))
    robe = spec["robe"]
    robe_dark = tuple(max(0, int(v * 0.72)) for v in robe)
    trim = spec["trim"]
    sash = spec["sash"]
    accent = spec["accent"]
    pants = spec["pants"]
    boots = spec["boots"]

    # 1. Face quadrant (0..128, 0..128)
    c.fill_grad_v(0, 0, 128, 128, skin, skin_shadow, noise_amt=0)
    # Soft blush on cheeks
    blush = (min(255, skin[0] + 12), max(0, skin[1] - 18), max(0, skin[2] - 18), 95)
    c.fill_ellipse(42, 76, 12, 7, blush)
    c.fill_ellipse(86, 76, 12, 7, blush)
    # Side hair framing on face edges
    c.fill_rect(0, 0, 16, 128, hair + (255,))
    c.fill_rect(112, 0, 128, 128, hair + (255,))
    c.fill_rect(0, 0, 128, 22, hair + (255,))
    # Bangs tips
    for bx in [22, 38, 56, 74, 92, 108]:
        c.fill_ellipse(bx, 24, 9, 14, hair + (255,))

    # Eyes (y ~ 60, x ~ 46 and 82)
    eye_col = spec.get("eye", (42, 34, 30))
    brow_tilt = spec.get("brow_tilt", 0.0)
    for sign, ex in [(-1, 46), (1, 82)]:
        # Eyebrow
        c.line(ex - 11, 44 - sign * brow_tilt, ex + 11, 44 + sign * brow_tilt, 3.4, hair + (255,))
        # Eyelash upper
        c.fill_ellipse(ex, 59, 11, 7, (28, 24, 24, 255))
        # Sclera
        c.fill_ellipse(ex, 61, 9.5, 6.2, (246, 244, 240, 255))
        # Iris
        c.fill_ellipse(ex, 61.5, 6.0, 5.8, eye_col + (255,))
        # Pupil
        c.fill_ellipse(ex, 62.0, 3.0, 3.2, (16, 14, 18, 255))
        # Specular highlight
        c.fill_ellipse(ex - 2.2, 59.0, 1.9, 1.9, (255, 255, 255, 255))
        # Crisp upper lid line
        c.line(ex - 10, 57, ex + 10, 57, 2.4, (24, 20, 22, 255))

    # Subtle nose & mouth
    c.fill_ellipse(64, 73, 2.5, 4.0, skin_shadow + (140,))
    mouth_col = spec.get("mouth", (175, 98, 92))
    c.line(58, 86, 70, 86, 2.4, mouth_col + (255,))
    # Optional beard for Gesancheng
    if spec.get("beard", False):
        for bx in range(44, 86, 5):
            c.line(bx, 90, 64 + (bx - 64) * 0.45, 116, 3.8, (185, 182, 174, 255))
        c.line(50, 84, 64, 83, 3.0, (175, 172, 165, 255))
        c.line(78, 84, 64, 83, 3.0, (175, 172, 165, 255))

    # 2. Hair quadrant (128..256, 0..128)
    c.fill_grad_v(128, 0, 256, 128, hair_hi, hair, noise_amt=6)
    for hx in range(132, 254, 7):
        c.line(hx, 2, hx + 2, 126, 2.0, hair_hi + (90,))
    # Hairpin / ornament accent strip at bottom of hair quadrant
    c.fill_rect(128, 114, 256, 128, accent + (255,))

    # 3. Upper Tunic & Cross-Collar Lapel (0..128, 128..192)
    c.fill_grad_v(0, 128, 128, 192, robe, robe_dark, noise_amt=5)
    # Cross-collar white/trim V-bands centered near u=0.25 (x=64)
    c.line(36, 130, 74, 188, 7.5, trim + (255,))
    c.line(92, 130, 54, 188, 7.5, trim + (255,))
    c.line(40, 130, 74, 182, 2.2, accent + (255,))
    # Subtle cloud/wuxia embroidery dots on chest sides
    for px, py in [(22, 152), (106, 152), (24, 168), (104, 168)]:
        c.fill_ellipse(px, py, 5, 3, accent + (140,))

    # 4. Lower Robe / Skirt Hem (0..128, 192..256)
    c.fill_grad_v(0, 192, 128, 256, robe, robe_dark, noise_amt=6)
    c.fill_rect(0, 240, 128, 256, trim + (255,))
    c.fill_rect(0, 236, 128, 240, accent + (255,))
    # Vertical robe pleats
    for px in range(12, 124, 16):
        c.line(px, 194, px, 236, 2.0, robe_dark + (130,))

    # 5. Sash / Belt / Bracers / Clasp (128..256, 128..192)
    c.fill_grad_v(128, 128, 256, 192, sash, tuple(max(0, int(v * 0.72)) for v in sash), noise_amt=4)
    c.fill_rect(128, 128, 256, 136, accent + (255,))
    c.fill_rect(128, 184, 256, 192, accent + (255,))
    # Jade belt plaque at center of sash (u=0.75, v=0.62 -> x=192, y=160)
    c.fill_ellipse(192, 160, 14, 10, accent + (255,))
    c.fill_ellipse(192, 160, 9, 6, (95, 168, 138, 255))

    # 6. Trousers & Boots (128..256, 192..256)
    c.fill_grad_v(128, 192, 256, 224, pants, tuple(max(0, int(v * 0.78)) for v in pants), noise_amt=4)
    c.fill_grad_v(128, 224, 256, 256, boots, (18, 16, 18), noise_amt=2)
    c.fill_rect(128, 222, 256, 226, trim + (255,))
    return c.to_png()


# ==============================================================================
# Sculpted Mesh Builder with Smooth Normals & Bone Skinning
# ==============================================================================

# 17 Standard Bones matching Godot scripts (IdleBreath / CharacterAnim / test_idle_breath)
BONE_DEFS = [
    ("hips",       -1, (0.0,   0.90, 0.0)),   # 0
    ("spine",       0, (0.0,   0.14, 0.0)),   # 1 -> 1.04
    ("chest",       1, (0.0,   0.18, 0.0)),   # 2 -> 1.22
    ("neck",        2, (0.0,   0.19, 0.0)),   # 3 -> 1.41
    ("head",        3, (0.0,   0.09, 0.0)),   # 4 -> 1.50
    ("upper_arm.L", 2, (0.17,  0.15, 0.0)),   # 5 -> (0.17, 1.37, 0)
    ("forearm.L",   5, (0.05, -0.25, 0.0)),   # 6 -> (0.22, 1.12, 0)
    ("hand.L",      6, (0.02, -0.23, 0.0)),   # 7 -> (0.24, 0.89, 0)
    ("upper_arm.R", 2, (-0.17, 0.15, 0.0)),   # 8 -> (-0.17, 1.37, 0)
    ("forearm.R",   8, (-0.05,-0.25, 0.0)),   # 9 -> (-0.22, 1.12, 0)
    ("hand.R",      9, (-0.02,-0.23, 0.0)),   # 10 -> (-0.24, 0.89, 0)
    ("thigh.L",     0, (0.095,-0.04, 0.0)),   # 11 -> (0.095, 0.86, 0)
    ("shin.L",     11, (0.0,  -0.40, 0.0)),   # 12 -> (0.095, 0.46, 0)
    ("foot.L",     12, (0.0,  -0.38, 0.0)),   # 13 -> (0.095, 0.08, 0)
    ("thigh.R",     0, (-0.095,-0.04,0.0)),   # 14 -> (-0.095, 0.86, 0)
    ("shin.R",     14, (0.0,  -0.40, 0.0)),   # 15 -> (-0.095, 0.46, 0)
    ("foot.R",     15, (0.0,  -0.38, 0.0)),   # 16 -> (-0.095, 0.08, 0)
]

def bone_world_origins():
    origins = []
    for i, (_name, parent, loc) in enumerate(BONE_DEFS):
        if parent < 0:
            origins.append(loc)
        else:
            origins.append(v_add(origins[parent], loc))
    return origins

BONE_ORIGINS = bone_world_origins()
BONE_INDEX = {name: i for i, (name, _, _) in enumerate(BONE_DEFS)}

class MeshBuilder:
    def __init__(self, skinned=True):
        self.skinned = skinned
        self.pos = []
        self.uv = []
        self.joints = []
        self.weights = []
        self.indices = []
        self.norms = []

    def add_vert(self, p, uv, j4=(0, 0, 0, 0), w4=(1.0, 0.0, 0.0, 0.0)):
        idx = len(self.pos)
        self.pos.append((float(p[0]), float(p[1]), float(p[2])))
        self.uv.append((float(uv[0]), float(uv[1])))
        sw = sum(w4)
        if sw < 1e-6:
            w4 = (1.0, 0.0, 0.0, 0.0)
        else:
            w4 = tuple(x / sw for x in w4)
        self.joints.append(j4)
        self.weights.append(w4)
        return idx

    def add_tri(self, a, b, c):
        self.indices.extend((a, b, c))

    def add_quad(self, a, b, c, d):
        # Outward CCW
        self.indices.extend((a, b, c, a, c, d))

    def add_loft(self, rings, segs=16, cap_bottom=False, cap_top=False, u_range=(0.04, 0.46), v_range=(0.52, 0.98)):
        """
        rings: list of dicts {y, rx, rz, cx=0, cz=0, j4=(...), w4=(...)}
        """
        grid = []
        n_rings = len(rings)
        for ri, rg in enumerate(rings):
            y = rg["y"]
            rx = rg["rx"]
            rz = rg["rz"]
            cx = rg.get("cx", 0.0)
            cz = rg.get("cz", 0.0)
            j4 = rg.get("j4", (0, 0, 0, 0))
            w4 = rg.get("w4", (1.0, 0.0, 0.0, 0.0))
            v = lerp(v_range[1], v_range[0], ri / max(1, n_rings - 1))
            row = []
            for si in range(segs + 1):
                ang = (si / segs) * math.tau
                # Put u seam at back (-Z): ang=0 -> +Z front (center of u_range)
                px = cx + math.sin(ang) * rx
                pz = cz + math.cos(ang) * rz
                u = lerp(u_range[0], u_range[1], si / segs)
                row.append(self.add_vert((px, y, pz), (u, v), j4, w4))
            grid.append(row)
        for ri in range(n_rings - 1):
            for si in range(segs):
                a = grid[ri][si]
                b = grid[ri][si + 1]
                c = grid[ri + 1][si + 1]
                d = grid[ri + 1][si]
                self.add_quad(a, b, c, d)
        if cap_bottom and n_rings > 0:
            rg = rings[0]
            center = self.add_vert((rg.get("cx", 0.0), rg["y"], rg.get("cz", 0.0)),
                                   ((u_range[0] + u_range[1]) * 0.5, v_range[1]),
                                   rg.get("j4", (0, 0, 0, 0)), rg.get("w4", (1.0, 0.0, 0.0, 0.0)))
            for si in range(segs):
                self.add_tri(center, grid[0][si + 1], grid[0][si])
        if cap_top and n_rings > 0:
            rg = rings[-1]
            center = self.add_vert((rg.get("cx", 0.0), rg["y"], rg.get("cz", 0.0)),
                                   ((u_range[0] + u_range[1]) * 0.5, v_range[0]),
                                   rg.get("j4", (0, 0, 0, 0)), rg.get("w4", (1.0, 0.0, 0.0, 0.0)))
            for si in range(segs):
                self.add_tri(center, grid[-1][si], grid[-1][si + 1])

    def add_limb_loft(self, points, radii, segs=12, u_range=(0.54, 0.96), v_range=(0.52, 0.96), cap_end=True):
        """points: list of ((x,y,z), (j4, w4)), radii: list of (rx, rz)"""
        grid = []
        n = len(points)
        for pi, ((pt, jw), (rx, rz)) in enumerate(zip(points, radii)):
            j4, w4 = jw
            if pi == 0:
                tang = v_norm(v_sub(points[1][0], pt))
            elif pi == n - 1:
                tang = v_norm(v_sub(pt, points[pi - 1][0]))
            else:
                tang = v_norm(v_sub(points[pi + 1][0], points[pi - 1][0]))
            ref = (0.0, 0.0, 1.0) if abs(tang[2]) < 0.85 else (1.0, 0.0, 0.0)
            side = v_norm(v_cross(ref, tang))
            fwd = v_norm(v_cross(tang, side))
            v = lerp(v_range[0], v_range[1], pi / max(1, n - 1))
            row = []
            for si in range(segs + 1):
                ang = (si / segs) * math.tau
                off = v_add(v_mul(side, math.cos(ang) * rx), v_mul(fwd, math.sin(ang) * rz))
                p = v_add(pt, off)
                u = lerp(u_range[0], u_range[1], si / segs)
                row.append(self.add_vert(p, (u, v), j4, w4))
            grid.append(row)
        for pi in range(n - 1):
            for si in range(segs):
                a = grid[pi][si]
                b = grid[pi][si + 1]
                c = grid[pi + 1][si + 1]
                d = grid[pi + 1][si]
                self.add_quad(a, b, c, d)
        if cap_end and n > 0:
            p0, (j0, w0) = points[0]
            c0 = self.add_vert(p0, ((u_range[0] + u_range[1]) * 0.5, v_range[0]), j0, w0)
            p1, (j1, w1) = points[-1]
            c1 = self.add_vert(p1, ((u_range[0] + u_range[1]) * 0.5, v_range[1]), j1, w1)
            for si in range(segs):
                self.add_tri(c0, grid[0][si + 1], grid[0][si])
                self.add_tri(c1, grid[-1][si], grid[-1][si + 1])

    def add_box(self, center, size, j4=(0, 0, 0, 0), w4=(1.0, 0.0, 0.0, 0.0), uv_box=(0.55, 0.25, 0.95, 0.45)):
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        cx, cy, cz = center
        u0, v0, u1, v1 = uv_box
        faces = [
            ((1,0,0), (0,0,1), (0,1,0)),
            ((-1,0,0), (0,0,-1), (0,1,0)),
            ((0,1,0), (1,0,0), (0,0,-1)),
            ((0,-1,0), (1,0,0), (0,0,1)),
            ((0,0,1), (-1,0,0), (0,1,0)),
            ((0,0,-1), (1,0,0), (0,1,0)),
        ]
        for n, uaxis, vaxis in faces:
            o = (cx + n[0]*hx, cy + n[1]*hy, cz + n[2]*hz)
            du = (uaxis[0]*hx, uaxis[1]*hy, uaxis[2]*hz)
            dv = (vaxis[0]*hx, vaxis[1]*hy, vaxis[2]*hz)
            p0 = v_add(o, v_add(du, dv))
            p1 = v_add(o, v_sub(dv, du))
            p2 = v_sub(o, v_add(du, dv))
            p3 = v_add(o, v_sub(du, dv))
            a = self.add_vert(p0, (u0, v0), j4, w4)
            b = self.add_vert(p1, (u1, v0), j4, w4)
            c = self.add_vert(p2, (u1, v1), j4, w4)
            d = self.add_vert(p3, (u0, v1), j4, w4)
            self.add_quad(a, b, c, d)

    def compute_normals(self):
        nverts = len(self.pos)
        acc = [[0.0, 0.0, 0.0] for _ in range(nverts)]
        for i in range(0, len(self.indices), 3):
            ia, ib, ic = self.indices[i], self.indices[i + 1], self.indices[i + 2]
            pa, pb, pc = self.pos[ia], self.pos[ib], self.pos[ic]
            e1 = v_sub(pb, pa)
            e2 = v_sub(pc, pa)
            fn = v_cross(e1, e2)
            for idx in (ia, ib, ic):
                acc[idx][0] += fn[0]
                acc[idx][1] += fn[1]
                acc[idx][2] += fn[2]
        # Weld co-located vertices for smooth seam normals
        weld = {}
        for idx, p in enumerate(self.pos):
            key = (round(p[0], 4), round(p[1], 4), round(p[2], 4))
            if key not in weld:
                weld[key] = [0.0, 0.0, 0.0]
            weld[key][0] += acc[idx][0]
            weld[key][1] += acc[idx][1]
            weld[key][2] += acc[idx][2]
        self.norms = []
        for idx, p in enumerate(self.pos):
            key = (round(p[0], 4), round(p[1], 4), round(p[2], 4))
            self.norms.append(v_norm(weld[key]))


def build_character_mesh(spec):
    """Builds a watertight, sculpted, 1.70m rigged wuxia body mesh ('Shenyan')."""
    mb = MeshBuilder(skinned=True)
    w_sc = spec.get("width", 1.0)
    skirt_flare = spec.get("skirt_flare", 1.0)
    shoulder_sc = spec.get("shoulder", 1.0)
    is_female = spec.get("female", False)

    hips = BONE_INDEX["hips"]
    spine = BONE_INDEX["spine"]
    chest = BONE_INDEX["chest"]
    neck = BONE_INDEX["neck"]
    head = BONE_INDEX["head"]

    # --- 1. Lower Hanfu Robe / Skirt (0.14 .. 0.96m) ---
    # Split slightly front/back silhouette via gentle elliptical shape so walking legs move cleanly
    skirt_rings = [
        {"y": 0.14, "rx": 0.25 * w_sc * skirt_flare, "rz": 0.19 * w_sc * skirt_flare,
         "j4": (hips, BONE_INDEX["thigh.L"], BONE_INDEX["thigh.R"], 0), "w4": (0.60, 0.20, 0.20, 0.0)},
        {"y": 0.34, "rx": 0.22 * w_sc * skirt_flare, "rz": 0.17 * w_sc * skirt_flare,
         "j4": (hips, BONE_INDEX["thigh.L"], BONE_INDEX["thigh.R"], 0), "w4": (0.68, 0.16, 0.16, 0.0)},
        {"y": 0.56, "rx": 0.19 * w_sc * lerp(1.0, skirt_flare, 0.5), "rz": 0.15 * w_sc * lerp(1.0, skirt_flare, 0.5),
         "j4": (hips, BONE_INDEX["thigh.L"], BONE_INDEX["thigh.R"], 0), "w4": (0.80, 0.10, 0.10, 0.0)},
        {"y": 0.78, "rx": 0.165 * w_sc, "rz": 0.135 * w_sc,
         "j4": (hips, spine, 0, 0), "w4": (0.90, 0.10, 0.0, 0.0)},
        {"y": 0.94, "rx": 0.145 * w_sc * (0.92 if is_female else 1.0), "rz": 0.115 * w_sc,
         "j4": (hips, spine, 0, 0), "w4": (0.65, 0.35, 0.0, 0.0)},
    ]
    mb.add_loft(skirt_rings, segs=18, cap_bottom=True, cap_top=True, u_range=(0.04, 0.46), v_range=(0.76, 0.99))

    # --- 2. Waist Sash / Belt (0.89 .. 1.03m) ---
    sash_rings = [
        {"y": 0.89, "rx": 0.158 * w_sc, "rz": 0.128 * w_sc, "j4": (hips, spine, 0, 0), "w4": (0.75, 0.25, 0.0, 0.0)},
        {"y": 0.96, "rx": 0.152 * w_sc, "rz": 0.124 * w_sc, "j4": (hips, spine, 0, 0), "w4": (0.50, 0.50, 0.0, 0.0)},
        {"y": 1.03, "rx": 0.156 * w_sc, "rz": 0.125 * w_sc, "j4": (spine, hips, 0, 0), "w4": (0.80, 0.20, 0.0, 0.0)},
    ]
    mb.add_loft(sash_rings, segs=18, cap_bottom=True, cap_top=True, u_range=(0.54, 0.96), v_range=(0.53, 0.72))
    # Front hanging jade ribbon on waist
    mb.add_box((0.0, 0.72, 0.145 * w_sc), (0.065, 0.34, 0.02),
               j4=(hips, spine, 0, 0), w4=(0.85, 0.15, 0.0, 0.0), uv_box=(0.70, 0.54, 0.80, 0.72))

    # --- 3. Sculpted Upper Torso & Neck (0.98 .. 1.50m) ---
    torso_rings = [
        {"y": 0.98, "rx": 0.142 * w_sc * (0.92 if is_female else 1.0), "rz": 0.114 * w_sc,
         "j4": (spine, hips, 0, 0), "w4": (0.75, 0.25, 0.0, 0.0)},
        {"y": 1.12, "rx": 0.165 * w_sc, "rz": 0.125 * w_sc,
         "j4": (spine, chest, 0, 0), "w4": (0.45, 0.55, 0.0, 0.0)},
        {"y": 1.26, "rx": 0.195 * w_sc * shoulder_sc, "rz": 0.132 * w_sc,
         "j4": (chest, spine, 0, 0), "w4": (0.85, 0.15, 0.0, 0.0)},
        {"y": 1.38, "rx": 0.185 * w_sc * shoulder_sc, "rz": 0.115 * w_sc,
         "j4": (chest, neck, 0, 0), "w4": (0.92, 0.08, 0.0, 0.0)},
        {"y": 1.43, "rx": 0.085, "rz": 0.075,
         "j4": (neck, chest, 0, 0), "w4": (0.75, 0.25, 0.0, 0.0)},
    ]
    mb.add_loft(torso_rings, segs=18, cap_bottom=True, cap_top=True, u_range=(0.04, 0.46), v_range=(0.51, 0.74))

    # Neck column (skin)
    neck_rings = [
        {"y": 1.41, "rx": 0.048, "rz": 0.048, "j4": (neck, chest, 0, 0), "w4": (0.80, 0.20, 0.0, 0.0)},
        {"y": 1.49, "rx": 0.045, "rz": 0.046, "j4": (neck, head, 0, 0), "w4": (0.55, 0.45, 0.0, 0.0)},
        {"y": 1.54, "rx": 0.048, "rz": 0.048, "j4": (head, neck, 0, 0), "w4": (0.85, 0.15, 0.0, 0.0)},
    ]
    mb.add_loft(neck_rings, segs=12, cap_bottom=False, cap_top=False, u_range=(0.20, 0.30), v_range=(0.44, 0.48))

    # --- 4. Sculpted Head (1.47 .. 1.695m) with Clean Front Face UV ---
    # Project front hemisphere directly onto Face quadrant [u=0.05..0.45, v=0.05..0.46]
    head_rings = [
        (1.475, 0.042, 0.046, 0.015),  # chin
        (1.505, 0.072, 0.076, 0.012),  # jaw
        (1.545, 0.094, 0.098, 0.006),  # cheeks
        (1.585, 0.098, 0.104, 0.002),  # eyes
        (1.630, 0.095, 0.102, 0.000),  # brow
        (1.668, 0.078, 0.085, -0.004), # forehead
        (1.692, 0.042, 0.048, -0.006), # crown
    ]
    h_grid = []
    h_segs = 20
    for ri, (yy, rx, rz, cz) in enumerate(head_rings):
        row = []
        t_v = ri / (len(head_rings) - 1)
        for si in range(h_segs + 1):
            # ang=0 is +Z (nose/face front), +/-pi is back of head
            ang = (si / h_segs - 0.5) * math.tau
            px = math.sin(ang) * rx
            pz = cz + math.cos(ang) * rz
            # Front half maps to face quadrant; back half maps to hair quadrant
            if abs(ang) <= math.pi * 0.48:
                u = 0.25 + (ang / (math.pi * 0.48)) * 0.22
                v = lerp(0.46, 0.06, t_v)
            else:
                u = 0.75 + ((abs(ang) - math.pi * 0.48) / (math.pi * 0.52)) * 0.20
                v = lerp(0.46, 0.04, t_v)
            row.append(mb.add_vert((px, yy, pz), (u, v), (head, neck, 0, 0), (0.95, 0.05, 0.0, 0.0)))
        h_grid.append(row)
    for ri in range(len(head_rings) - 1):
        for si in range(h_segs):
            mb.add_quad(h_grid[ri][si], h_grid[ri][si + 1], h_grid[ri + 1][si + 1], h_grid[ri + 1][si])
    # Cap crown & chin
    chin_c = mb.add_vert((0.0, 1.472, 0.012), (0.25, 0.48), (head, 0, 0, 0), (1.0, 0.0, 0.0, 0.0))
    crown_c = mb.add_vert((0.0, 1.700, -0.006), (0.75, 0.12), (head, 0, 0, 0), (1.0, 0.0, 0.0, 0.0))
    for si in range(h_segs):
        mb.add_tri(chin_c, h_grid[0][si + 1], h_grid[0][si])
        mb.add_tri(crown_c, h_grid[-1][si], h_grid[-1][si + 1])

    # --- 5. Sculpted Hair Crown, Topknot / Ponytail & Hairpin ---
    hair_style = spec.get("hair_style", "topknot")
    # Hair helmet crown wrapping back & top of head (kept clear of front face +Z)
    mb.add_loft([
        {"y": 1.635, "rx": 0.102, "rz": 0.106, "cz": -0.014, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
        {"y": 1.678, "rx": 0.088, "rz": 0.092, "cz": -0.012, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
        {"y": 1.696, "rx": 0.045, "rz": 0.048, "cz": -0.010, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
    ], segs=16, cap_bottom=False, cap_top=True, u_range=(0.54, 0.96), v_range=(0.04, 0.42))
    # Side hair locks framing cheeks (behind +/-X sides of head)
    for sx in (-1.0, 1.0):
        mb.add_box((sx * 0.095, 1.54, 0.015), (0.024, 0.16, 0.042),
                   j4=(head, neck, 0, 0), w4=(0.90, 0.10, 0.0, 0.0), uv_box=(0.55, 0.05, 0.95, 0.40))
    if hair_style in ("topknot", "bun"):
        mb.add_loft([
            {"y": 1.635, "rx": 0.038, "rz": 0.042, "cz": -0.065, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
            {"y": 1.685, "rx": 0.046, "rz": 0.048, "cz": -0.070, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
            {"y": 1.700, "rx": 0.025, "rz": 0.025, "cz": -0.070, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
        ], segs=12, cap_bottom=True, cap_top=True, u_range=(0.54, 0.96), v_range=(0.04, 0.42))
        # Hairpin accent bar across topknot
        mb.add_box((0.0, 1.672, -0.070), (0.14, 0.012, 0.012), j4=(head, 0, 0, 0), w4=(1.0, 0.0, 0.0, 0.0),
                   uv_box=(0.55, 0.45, 0.95, 0.49))
    elif hair_style == "cap":
        # Merchant scholar cap (Gesancheng)
        mb.add_loft([
            {"y": 1.615, "rx": 0.105, "rz": 0.112, "cz": -0.005, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
            {"y": 1.680, "rx": 0.095, "rz": 0.102, "cz": -0.005, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
            {"y": 1.700, "rx": 0.032, "rz": 0.034, "cz": -0.005, "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
        ], segs=16, cap_bottom=True, cap_top=True, u_range=(0.54, 0.96), v_range=(0.54, 0.72))

    # Flowing back hair drape (for all martial characters; longer for Lin ZhaoWan)
    back_len = 1.24 if is_female else 1.38
    mb.add_loft([
        {"y": back_len, "rx": 0.062 if is_female else 0.042, "rz": 0.025, "cz": -0.095,
         "j4": (head, chest, 0, 0), "w4": (0.45, 0.55, 0.0, 0.0)},
        {"y": 1.44, "rx": 0.088, "rz": 0.035, "cz": -0.095,
         "j4": (head, neck, 0, 0), "w4": (0.85, 0.15, 0.0, 0.0)},
        {"y": 1.62, "rx": 0.095, "rz": 0.055, "cz": -0.068,
         "j4": (head, 0, 0, 0), "w4": (1.0, 0.0, 0.0, 0.0)},
    ], segs=12, cap_bottom=True, cap_top=True, u_range=(0.54, 0.96), v_range=(0.04, 0.42))

    # --- 6. Arms & Draped Hanfu Sleeves ---
    for sign, side in [(1.0, "L"), (-1.0, "R")]:
        b_ua = BONE_INDEX["upper_arm." + side]
        b_fa = BONE_INDEX["forearm." + side]
        b_ha = BONE_INDEX["hand." + side]
        sh_x = sign * 0.175 * w_sc * shoulder_sc
        el_x = sign * 0.22 * w_sc
        ha_x = sign * 0.24 * w_sc
        sleeve_w = 0.082 if not spec.get("tight_sleeves", False) else 0.058
        arm_pts = [
            ((sh_x * 0.85, 1.37, 0.0), ((b_ua, chest, 0, 0), (0.65, 0.35, 0.0, 0.0))),
            ((sh_x,        1.35, 0.0), ((b_ua, 0, 0, 0),     (1.0, 0.0, 0.0, 0.0))),
            ((el_x,        1.12, -0.01), ((b_ua, b_fa, 0, 0), (0.45, 0.55, 0.0, 0.0))),
            ((ha_x,        0.92, 0.02), ((b_fa, b_ha, 0, 0),  (0.75, 0.25, 0.0, 0.0))),
            ((ha_x,        0.88, 0.03), ((b_ha, b_fa, 0, 0),  (0.85, 0.15, 0.0, 0.0))),
        ]
        arm_rads = [
            (0.065, 0.062),
            (0.068, 0.065),
            (sleeve_w, sleeve_w * 0.95),
            (sleeve_w * 1.15 if not spec.get("tight_sleeves", False) else 0.046, 0.052),
            (0.038, 0.035),
        ]
        mb.add_limb_loft(arm_pts, arm_rads, segs=12, u_range=(0.06, 0.44), v_range=(0.52, 0.72))
        # Hand (skin)
        mb.add_box((ha_x, 0.84, 0.035), (0.045, 0.075, 0.045),
                   j4=(b_ha, b_fa, 0, 0), w4=(0.92, 0.08, 0.0, 0.0), uv_box=(0.20, 0.44, 0.30, 0.48))

    # --- 7. Legs & Wuxia Boots (0.00 .. 0.86m) ---
    for sign, side in [(1.0, "L"), (-1.0, "R")]:
        b_th = BONE_INDEX["thigh." + side]
        b_sh = BONE_INDEX["shin." + side]
        b_fo = BONE_INDEX["foot." + side]
        lx = sign * 0.095 * w_sc
        leg_pts = [
            ((lx, 0.86, 0.0), ((b_th, hips, 0, 0), (0.80, 0.20, 0.0, 0.0))),
            ((lx, 0.64, 0.0), ((b_th, 0, 0, 0),    (1.0, 0.0, 0.0, 0.0))),
            ((lx, 0.46, 0.01), ((b_th, b_sh, 0, 0), (0.45, 0.55, 0.0, 0.0))),
            ((lx, 0.24, 0.0), ((b_sh, 0, 0, 0),    (1.0, 0.0, 0.0, 0.0))),
            ((lx, 0.09, 0.0), ((b_fo, b_sh, 0, 0), (0.75, 0.25, 0.0, 0.0))),
        ]
        leg_rads = [
            (0.075 * w_sc, 0.075 * w_sc),
            (0.065 * w_sc, 0.065 * w_sc),
            (0.056 * w_sc, 0.056 * w_sc),
            (0.050 * w_sc, 0.052 * w_sc),
            (0.048 * w_sc, 0.052 * w_sc),
        ]
        mb.add_limb_loft(leg_pts, leg_rads, segs=12, u_range=(0.56, 0.94), v_range=(0.76, 0.88))
        # Boot foot resting cleanly at exact y=0.000
        mb.add_box((lx, 0.045, 0.035), (0.088 * w_sc, 0.090, 0.175),
                   j4=(b_fo, b_sh, 0, 0), w4=(0.95, 0.05, 0.0, 0.0), uv_box=(0.56, 0.89, 0.94, 0.98))

    mb.compute_normals()
    return mb


def build_sword_mesh(accent_u=(0.56, 0.54, 0.94, 0.72)):
    """Scabbarded wuxia jian along -Z tip, hilt at +0.185 Z (matches CharacterAnim)."""
    mb = MeshBuilder(skinned=False)
    # Scabbard (-0.64 .. +0.14)
    mb.add_box((0.0, 0.0, -0.25), (0.034, 0.016, 0.78), uv_box=accent_u)
    # Crossguard (+0.15)
    mb.add_box((0.0, 0.0, 0.145), (0.105, 0.026, 0.024), uv_box=(0.56, 0.54, 0.94, 0.58))
    # Grip (+0.155 .. +0.235)
    mb.add_box((0.0, 0.0, 0.195), (0.026, 0.022, 0.095), uv_box=(0.56, 0.89, 0.94, 0.98))
    # Pommel
    mb.add_box((0.0, 0.0, 0.252), (0.036, 0.028, 0.024), uv_box=(0.56, 0.54, 0.94, 0.58))
    mb.compute_normals()
    return mb


def build_dao_mesh():
    """Heavy curved martial saber held by hand.R."""
    mb = MeshBuilder(skinned=False)
    mb.add_box((0.0, -0.10, 0.0), (0.028, 0.24, 0.028), uv_box=(0.56, 0.89, 0.94, 0.98))  # grip
    mb.add_box((0.0, -0.23, 0.0), (0.085, 0.022, 0.085), uv_box=(0.56, 0.54, 0.94, 0.58))  # guard
    mb.add_box((0.0, -0.58, 0.01), (0.018, 0.70, 0.072), uv_box=(0.10, 0.60, 0.40, 0.70))  # blade
    mb.compute_normals()
    return mb


def build_club_mesh():
    """Iron-studded heavy club held by hand.R."""
    mb = MeshBuilder(skinned=False)
    mb.add_box((0.0, -0.14, 0.0), (0.032, 0.30, 0.032), uv_box=(0.56, 0.89, 0.94, 0.98))
    mb.add_box((0.0, -0.52, 0.0), (0.072, 0.48, 0.072), uv_box=(0.56, 0.54, 0.94, 0.72))
    mb.add_box((0.0, -0.78, 0.0), (0.082, 0.08, 0.082), uv_box=(0.56, 0.54, 0.94, 0.58))
    mb.compute_normals()
    return mb


def build_steelyard_mesh():
    """Wooden steelyard rod + weight held by Gesancheng."""
    mb = MeshBuilder(skinned=False)
    mb.add_box((0.0, -0.32, 0.0), (0.024, 0.72, 0.024), uv_box=(0.56, 0.54, 0.94, 0.72))
    mb.add_box((0.0, -0.62, 0.06), (0.056, 0.068, 0.056), uv_box=(0.56, 0.89, 0.94, 0.98))
    mb.compute_normals()
    return mb


# ==============================================================================
# Keyframed Animations (idle, walk, attack, hit, down)
# ==============================================================================

def make_animations():
    """Returns dict[anim_name] = (duration, dict[bone_name] -> list[(t, rot_euler, pos_delta)])"""
    anims = {}

    # 1. IDLE (2.0s subtle breathing)
    t_idle = [0.0, 1.0, 2.0]
    anims["idle"] = (2.0, {
        "chest": [(0.0, (0.0, 0.0, 0.0), None), (1.0, (0.03, 0.0, 0.0), None), (2.0, (0.0, 0.0, 0.0), None)],
        "head": [(0.0, (0.0, 0.0, 0.0), None), (1.0, (-0.02, 0.02, 0.0), None), (2.0, (0.0, 0.0, 0.0), None)],
        "upper_arm.L": [(0.0, (0.0, 0.0, -0.06), None), (1.0, (0.02, 0.0, -0.09), None), (2.0, (0.0, 0.0, -0.06), None)],
        "upper_arm.R": [(0.0, (0.0, 0.0, 0.06), None), (1.0, (0.02, 0.0, 0.09), None), (2.0, (0.0, 0.0, 0.06), None)],
    })

    # 2. WALK (0.80s stride cycle; foot.L has clear plant vs lift phase for CharacterAnim speed measure)
    t_walk = [0.0, 0.20, 0.40, 0.60, 0.80]
    # Note: bone local rotation around X swings limb forward (+X swings thigh.L forward? Wait:
    # foot hangs down -Y. Rotating around +X by angle alpha moves -Y toward +Z? Let's check right-hand rule:
    # (0, -1, 0) rotated around +X by +theta -> (0, -cos theta, -sin theta)! Wait: X cross Y = Z, X cross (-Y) = -Z!
    # So to move leg FORWARD (+Z), Rx must be NEGATIVE! (-X rotates -Y toward +Z).
    anims["walk"] = (0.80, {
        "hips": [
            (0.00, (0.0, -0.04, 0.0), (0.0, 0.89, 0.0)),
            (0.20, (0.0,  0.00, 0.0), (0.0, 0.915, 0.0)),
            (0.40, (0.0,  0.04, 0.0), (0.0, 0.89, 0.0)),
            (0.60, (0.0,  0.00, 0.0), (0.0, 0.915, 0.0)),
            (0.80, (0.0, -0.04, 0.0), (0.0, 0.89, 0.0)),
        ],
        "chest": [
            (0.00, (0.04,  0.05, 0.0), None),
            (0.40, (0.04, -0.05, 0.0), None),
            (0.80, (0.04,  0.05, 0.0), None),
        ],
        "thigh.L": [
            (0.00, (-0.34, 0.0, 0.0), None),  # forward contact
            (0.20, ( 0.02, 0.0, 0.0), None),  # midstance
            (0.40, ( 0.34, 0.0, 0.0), None),  # push-off back
            (0.60, (-0.12, 0.0, 0.0), None),  # swing forward
            (0.80, (-0.34, 0.0, 0.0), None),
        ],
        "shin.L": [
            (0.00, (0.08, 0.0, 0.0), None),
            (0.20, (0.04, 0.0, 0.0), None),
            (0.40, (0.28, 0.0, 0.0), None),
            (0.60, (0.58, 0.0, 0.0), None),  # knee bends during swing!
            (0.80, (0.08, 0.0, 0.0), None),
        ],
        "thigh.R": [
            (0.00, ( 0.34, 0.0, 0.0), None),
            (0.20, (-0.12, 0.0, 0.0), None),
            (0.40, (-0.34, 0.0, 0.0), None),
            (0.60, ( 0.02, 0.0, 0.0), None),
            (0.80, ( 0.34, 0.0, 0.0), None),
        ],
        "shin.R": [
            (0.00, (0.28, 0.0, 0.0), None),
            (0.20, (0.58, 0.0, 0.0), None),
            (0.40, (0.08, 0.0, 0.0), None),
            (0.60, (0.04, 0.0, 0.0), None),
            (0.80, (0.28, 0.0, 0.0), None),
        ],
        "upper_arm.L": [
            (0.00, ( 0.28, 0.0, -0.08), None),
            (0.40, (-0.28, 0.0, -0.08), None),
            (0.80, ( 0.28, 0.0, -0.08), None),
        ],
        "forearm.L": [
            (0.00, (-0.25, 0.0, 0.0), None),
            (0.40, (-0.42, 0.0, 0.0), None),
            (0.80, (-0.25, 0.0, 0.0), None),
        ],
        "upper_arm.R": [
            (0.00, (-0.28, 0.0, 0.08), None),
            (0.40, ( 0.28, 0.0, 0.08), None),
            (0.80, (-0.28, 0.0, 0.08), None),
        ],
        "forearm.R": [
            (0.00, (-0.42, 0.0, 0.0), None),
            (0.40, (-0.25, 0.0, 0.0), None),
            (0.80, (-0.42, 0.0, 0.0), None),
        ],
    })

    # 3. ATTACK (0.65s windup -> diagonal slash -> settle)
    anims["attack"] = (0.65, {
        "chest": [
            (0.00, (0.0, 0.0, 0.0), None),
            (0.18, (-0.12, -0.45, 0.0), None),
            (0.36, (0.24, 0.55, 0.0), None),
            (0.65, (0.0, 0.0, 0.0), None),
        ],
        "upper_arm.L": [
            (0.00, (0.0, 0.0, -0.06), None),
            (0.18, (-1.15, 0.35, -0.45), None),
            (0.36, (-0.55, -0.55, 0.35), None),
            (0.65, (0.0, 0.0, -0.06), None),
        ],
        "forearm.L": [
            (0.00, (-0.15, 0.0, 0.0), None),
            (0.18, (-0.75, 0.0, 0.0), None),
            (0.36, (-0.18, 0.0, 0.0), None),
            (0.65, (-0.15, 0.0, 0.0), None),
        ],
        "upper_arm.R": [
            (0.00, (0.0, 0.0, 0.06), None),
            (0.18, (-0.90, -0.30, 0.55), None),
            (0.36, (-0.45, 0.45, -0.20), None),
            (0.65, (0.0, 0.0, 0.06), None),
        ],
    })

    # 4. HIT (0.40s recoil)
    anims["hit"] = (0.40, {
        "chest": [
            (0.00, (0.0, 0.0, 0.0), None),
            (0.14, (-0.28, 0.12, 0.0), None),
            (0.40, (0.0, 0.0, 0.0), None),
        ],
        "head": [
            (0.00, (0.0, 0.0, 0.0), None),
            (0.14, (-0.22, -0.15, 0.0), None),
            (0.40, (0.0, 0.0, 0.0), None),
        ],
    })

    # 5. DOWN (0.70s defeat fall)
    anims["down"] = (0.70, {
        "hips": [
            (0.00, (0.0, 0.0, 0.0), (0.0, 0.90, 0.0)),
            (0.35, (-0.45, 0.0, 0.0), (0.0, 0.52, -0.12)),
            (0.70, (-1.45, 0.0, 0.0), (0.0, 0.14, -0.35)),
        ],
        "chest": [
            (0.00, (0.0, 0.0, 0.0), None),
            (0.70, (-0.20, 0.0, 0.0), None),
        ],
    })

    return anims


# ==============================================================================
# GLB Binary Packager
# ==============================================================================

def pack_glb(spec):
    body_mb = build_character_mesh(spec)
    png_bytes = build_character_texture(spec)
    anims = make_animations()

    weapon_kind = spec["weapon"]
    weapon_name = spec["weapon_name"]
    weapon_mb = None
    weapon_parent = "chest"
    weapon_trs = {"translation": [0.04, 0.16, -0.16], "rotation": quat_from_euler(0.15, 0.0, 0.55)}
    if weapon_kind == "sword":
        weapon_mb = build_sword_mesh()
        weapon_parent = "chest"
        weapon_trs = {"translation": [0.04, 0.12, -0.155], "rotation": quat_from_euler(0.18, 0.0, 0.52)}
    elif weapon_kind == "dao":
        weapon_mb = build_dao_mesh()
        weapon_parent = "hand.R"
        weapon_trs = {"translation": [0.0, -0.02, 0.04], "rotation": quat_from_euler(1.35, 0.0, 0.0)}
    elif weapon_kind == "club":
        weapon_mb = build_club_mesh()
        weapon_parent = "hand.R"
        weapon_trs = {"translation": [0.0, -0.02, 0.04], "rotation": quat_from_euler(1.35, 0.0, 0.0)}
    elif weapon_kind == "steelyard":
        weapon_mb = build_steelyard_mesh()
        weapon_parent = "hand.R"
        weapon_trs = {"translation": [0.0, -0.02, 0.04], "rotation": quat_from_euler(1.30, 0.0, 0.0)}

    buf = bytearray()
    buffer_views = []
    accessors = []

    def push_view(data_bytes, target=None):
        while len(buf) % 4 != 0:
            buf.append(0)
        offset = len(buf)
        buf.extend(data_bytes)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data_bytes)}
        if target is not None:
            bv["target"] = target
        idx = len(buffer_views)
        buffer_views.append(bv)
        return idx

    def push_vec3(vecs, bv_target=34962, with_minmax=False):
        b = bytearray()
        mn = [1e9, 1e9, 1e9]
        mx = [-1e9, -1e9, -1e9]
        for x, y, z in vecs:
            b.extend(struct.pack("<fff", x, y, z))
            mn[0] = min(mn[0], x); mn[1] = min(mn[1], y); mn[2] = min(mn[2], z)
            mx[0] = max(mx[0], x); mx[1] = max(mx[1], y); mx[2] = max(mx[2], z)
        bv = push_view(b, bv_target)
        acc = {"bufferView": bv, "componentType": 5126, "count": len(vecs), "type": "VEC3"}
        if with_minmax:
            acc["min"] = mn
            acc["max"] = mx
        idx = len(accessors)
        accessors.append(acc)
        return idx

    def push_vec2(vecs):
        b = bytearray()
        for u, v in vecs:
            b.extend(struct.pack("<ff", u, v))
        bv = push_view(b, 34962)
        idx = len(accessors)
        accessors.append({"bufferView": bv, "componentType": 5126, "count": len(vecs), "type": "VEC2"})
        return idx

    def push_vec4(vecs):
        b = bytearray()
        for x, y, z, w in vecs:
            b.extend(struct.pack("<ffff", x, y, z, w))
        bv = push_view(b, 34962)
        idx = len(accessors)
        accessors.append({"bufferView": bv, "componentType": 5126, "count": len(vecs), "type": "VEC4"})
        return idx

    def push_joints(jvecs):
        b = bytearray()
        for j0, j1, j2, j3 in jvecs:
            b.extend(struct.pack("<HHHH", j0, j1, j2, j3))
        bv = push_view(b, 34962)
        idx = len(accessors)
        accessors.append({"bufferView": bv, "componentType": 5123, "count": len(jvecs), "type": "VEC4"})
        return idx

    def push_indices(indices):
        b = bytearray()
        for ix in indices:
            b.extend(struct.pack("<I", ix))
        bv = push_view(b, 34963)
        idx = len(accessors)
        accessors.append({"bufferView": bv, "componentType": 5125, "count": len(indices), "type": "SCALAR"})
        return idx

    def push_scalars(floats, with_minmax=False):
        b = bytearray()
        for f in floats:
            b.extend(struct.pack("<f", f))
        bv = push_view(b, None)
        acc = {"bufferView": bv, "componentType": 5126, "count": len(floats), "type": "SCALAR"}
        if with_minmax:
            acc["min"] = [min(floats)]
            acc["max"] = [max(floats)]
        idx = len(accessors)
        accessors.append(acc)
        return idx

    def push_ibm():
        b = bytearray()
        for ox, oy, oz in BONE_ORIGINS:
            # Column-major 4x4 translation(-ox, -oy, -oz)
            b.extend(struct.pack(
                "<16f",
                1, 0, 0, 0,
                0, 1, 0, 0,
                0, 0, 1, 0,
                -ox, -oy, -oz, 1,
            ))
        bv = push_view(b, None)
        idx = len(accessors)
        accessors.append({"bufferView": bv, "componentType": 5126, "count": len(BONE_ORIGINS), "type": "MAT4"})
        return idx

    # Texture bufferView
    png_bv = push_view(png_bytes, None)

    # Body mesh accessors
    meshes = [{
        "name": "Shenyan",
        "primitives": [{
            "attributes": {
                "POSITION": push_vec3(body_mb.pos, 34962, True),
                "NORMAL": push_vec3(body_mb.norms, 34962, False),
                "TEXCOORD_0": push_vec2(body_mb.uv),
                "JOINTS_0": push_joints(body_mb.joints),
                "WEIGHTS_0": push_vec4(body_mb.weights),
            },
            "indices": push_indices(body_mb.indices),
            "material": 0,
        }]
    }]

    if weapon_mb is not None:
        meshes.append({
            "name": weapon_name,
            "primitives": [{
                "attributes": {
                    "POSITION": push_vec3(weapon_mb.pos, 34962, True),
                    "NORMAL": push_vec3(weapon_mb.norms, 34962, False),
                    "TEXCOORD_0": push_vec2(weapon_mb.uv),
                },
                "indices": push_indices(weapon_mb.indices),
                "material": 0,
            }]
        })

    ibm_acc = push_ibm()

    # Nodes:
    # 0 = Root ("CharacterRoot")
    # 1..17 = Bone joints (1 + bone_idx)
    # 18 = Body mesh ("Shenyan")
    # 19 = Optional Weapon node (weapon_name)
    nodes = [{"name": "CharacterRoot", "children": [1, 18]}]
    bone_children = [[] for _ in range(len(BONE_DEFS))]
    for bi, (_bname, parent, _loc) in enumerate(BONE_DEFS):
        if parent >= 0:
            bone_children[parent].append(1 + bi)
    if weapon_mb is not None:
        bone_children[BONE_INDEX[weapon_parent]].append(19)

    for bi, (bname, _parent, loc) in enumerate(BONE_DEFS):
        node = {"name": bname, "translation": [loc[0], loc[1], loc[2]]}
        if bone_children[bi]:
            node["children"] = bone_children[bi]
        nodes.append(node)

    nodes.append({"name": "Shenyan", "mesh": 0, "skin": 0})
    if weapon_mb is not None:
        wnode = {"name": weapon_name, "mesh": 1, "translation": weapon_trs["translation"], "rotation": list(weapon_trs["rotation"])}
        nodes.append(wnode)

    # Animations
    gltf_anims = []
    for aname, (_dur, tracks) in anims.items():
        samplers = []
        channels = []
        for bname, keys in tracks.items():
            bnode = 1 + BONE_INDEX[bname]
            times = [k[0] for k in keys]
            t_acc = push_scalars(times, True)
            # Rotation track
            rots = [quat_from_euler(*k[1]) for k in keys]
            bv_r = bytearray()
            for q in rots:
                bv_r.extend(struct.pack("<ffff", *q))
            r_view = push_view(bv_r, None)
            r_acc = len(accessors)
            accessors.append({"bufferView": r_view, "componentType": 5126, "count": len(rots), "type": "VEC4"})
            s_idx = len(samplers)
            samplers.append({"input": t_acc, "interpolation": "LINEAR", "output": r_acc})
            channels.append({"sampler": s_idx, "target": {"node": bnode, "path": "rotation"}})
            # Translation track (if provided)
            if any(k[2] is not None for k in keys):
                base_loc = BONE_DEFS[BONE_INDEX[bname]][2]
                trans = [k[2] if k[2] is not None else base_loc for k in keys]
                tr_acc = push_vec3(trans, None, False)
                s_idx2 = len(samplers)
                samplers.append({"input": t_acc, "interpolation": "LINEAR", "output": tr_acc})
                channels.append({"sampler": s_idx2, "target": {"node": bnode, "path": "translation"}})
        gltf_anims.append({"name": aname, "samplers": samplers, "channels": channels})

    gltf = {
        "asset": {"version": "2.0", "generator": "ShanHe-WuxiaBuilder-1.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": nodes,
        "skins": [{
            "inverseBindMatrices": ibm_acc,
            "skeleton": 1,
            "joints": [1 + i for i in range(len(BONE_DEFS))],
        }],
        "meshes": meshes,
        "textures": [{"sampler": 0, "source": 0}],
        "images": [{"bufferView": png_bv, "mimeType": "image/png"}],
        "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071}],
        "materials": [{
            "name": "WuxiaCharMat",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "metallicFactor": 0.0,
                "roughnessFactor": 0.9,
            },
        }],
        "animations": gltf_anims,
        "bufferViews": buffer_views,
        "accessors": accessors,
        "buffers": [{"byteLength": len(buf)}],
    }

    while len(buf) % 4 != 0:
        buf.append(0)
    gltf["buffers"][0]["byteLength"] = len(buf)

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    while len(json_bytes) % 4 != 0:
        json_bytes += b" "

    total_len = 12 + 8 + len(json_bytes) + 8 + len(buf)
    header = struct.pack("<III", 0x46546C67, 2, total_len)
    json_chunk = struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
    bin_chunk = struct.pack("<II", len(buf), 0x004E4942) + bytes(buf)
    return header + json_chunk + bin_chunk


CHARACTER_SPECS = {
    "shenyan": {
        "skin": (244, 212, 186),
        "hair": (26, 28, 36),
        "hair_hi": (58, 66, 84),
        "robe": (226, 232, 236),
        "trim": (66, 108, 128),
        "sash": (42, 68, 96),
        "accent": (184, 152, 92),
        "pants": (48, 56, 68),
        "boots": (32, 30, 34),
        "eye": (44, 52, 68),
        "width": 1.0,
        "shoulder": 1.0,
        "skirt_flare": 1.0,
        "female": False,
        "hair_style": "topknot",
        "weapon": "sword",
        "weapon_name": "ShenyanBackSword",
    },
    "linzhaowan": {
        "skin": (248, 220, 200),
        "hair": (28, 22, 30),
        "hair_hi": (66, 54, 72),
        "robe": (232, 188, 192),
        "trim": (242, 234, 228),
        "sash": (162, 56, 68),
        "accent": (212, 174, 104),
        "pants": (76, 52, 58),
        "boots": (44, 30, 34),
        "eye": (64, 42, 56),
        "mouth": (196, 94, 96),
        "width": 0.90,
        "shoulder": 0.88,
        "skirt_flare": 1.24,
        "female": True,
        "hair_style": "bun",
        "weapon": "sword",
        "weapon_name": "LinZhaoWanSword",
    },
    "gesancheng": {
        "skin": (226, 188, 156),
        "hair": (98, 96, 92),
        "hair_hi": (144, 142, 136),
        "robe": (152, 118, 82),
        "trim": (66, 92, 82),
        "sash": (56, 78, 72),
        "accent": (176, 144, 86),
        "pants": (62, 56, 48),
        "boots": (36, 32, 28),
        "eye": (48, 42, 36),
        "beard": True,
        "width": 1.06,
        "shoulder": 1.0,
        "skirt_flare": 1.06,
        "female": False,
        "hair_style": "cap",
        "weapon": "steelyard",
        "weapon_name": "GeSanChengRod",
    },
    "liheng": {
        "skin": (224, 182, 148),
        "hair": (22, 22, 26),
        "hair_hi": (52, 54, 62),
        "robe": (52, 54, 62),
        "trim": (146, 114, 72),
        "sash": (132, 42, 42),
        "accent": (192, 154, 86),
        "pants": (34, 34, 38),
        "boots": (24, 22, 24),
        "eye": (58, 36, 32),
        "brow_tilt": 2.5,
        "width": 1.08,
        "shoulder": 1.14,
        "skirt_flare": 0.94,
        "tight_sleeves": True,
        "female": False,
        "hair_style": "topknot",
        "weapon": "dao",
        "weapon_name": "LiHengDao",
    },
    "yaoxing_dashou": {
        "skin": (218, 174, 140),
        "hair": (28, 26, 24),
        "hair_hi": (60, 56, 50),
        "robe": (88, 78, 66),
        "trim": (52, 62, 74),
        "sash": (48, 58, 72),
        "accent": (152, 128, 86),
        "pants": (42, 44, 48),
        "boots": (28, 26, 24),
        "eye": (46, 36, 32),
        "brow_tilt": 3.0,
        "width": 1.10,
        "shoulder": 1.12,
        "skirt_flare": 0.88,
        "tight_sleeves": True,
        "female": False,
        "hair_style": "topknot",
        "weapon": "club",
        "weapon_name": "YaoXingClub",
    },
}


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    glb_dir = os.path.join(root, "assets", "glb")
    opt_dir = os.path.join(glb_dir, "opt")
    os.makedirs(opt_dir, exist_ok=True)

    targets = [
        ("shenyan", os.path.join(glb_dir, "shenyan.glb")),
        ("shenyan", os.path.join(opt_dir, "shenyan.glb")),
        ("shenyan", os.path.join(opt_dir, "shenyan_hero.glb")),
        ("linzhaowan", os.path.join(glb_dir, "linzhaowan.glb")),
        ("linzhaowan", os.path.join(opt_dir, "linzhaowan.glb")),
        ("gesancheng", os.path.join(glb_dir, "gesancheng.glb")),
        ("gesancheng", os.path.join(opt_dir, "gesancheng.glb")),
        ("liheng", os.path.join(glb_dir, "liheng.glb")),
        ("liheng", os.path.join(opt_dir, "liheng.glb")),
        ("yaoxing_dashou", os.path.join(glb_dir, "yaoxing_dashou.glb")),
        ("yaoxing_dashou", os.path.join(opt_dir, "yaoxing_dashou.glb")),
    ]

    cache = {}
    for key, out_path in targets:
        if key not in cache:
            cache[key] = pack_glb(CHARACTER_SPECS[key])
        with open(out_path, "wb") as f:
            f.write(cache[key])
        print(f"Wrote {out_path} ({len(cache[key])} bytes)")


if __name__ == "__main__":
    main()
