#!/usr/bin/env python3
"""
Blender 4.2 headless builder: generates 6 mature adult (~1:7.2 head proportion),
authentic Chinese Jianghu/Wuxia 66-bone motion-captured character GLBs into
assets/glb/ and assets/glb/opt/.

Run: blender.exe -b -P tools/blender_build_characters.py
"""

import math
import os
import bmesh
import bpy
import mathutils
import numpy as np
from mathutils.bvhtree import BVHTree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = r"G:\反重力\ai软件\3d_raw"
OUT_GLB = os.path.join(ROOT, "assets", "glb")
OUT_OPT = os.path.join(OUT_GLB, "opt")
SCRATCH = r"C:\Users\Administrator\.gemini\antigravity\brain\344c6afc-5e62-4ade-9ab7-cacaf61164b7\scratch"
os.makedirs(OUT_OPT, exist_ok=True)
os.makedirs(SCRATCH, exist_ok=True)

BONE_RENAME = {
    "pelvis": "hips",
    "spine_01": "spine",
    "spine_03": "chest",
    "neck_01": "neck",
    "head": "head",
    "clavicle_l": "shoulder.L",
    "upperarm_l": "upper_arm.L",
    "lowerarm_l": "forearm.L",
    "hand_l": "hand.L",
    "clavicle_r": "shoulder.R",
    "upperarm_r": "upper_arm.R",
    "lowerarm_r": "forearm.R",
    "hand_r": "hand.R",
    "thigh_l": "thigh.L",
    "calf_l": "shin.L",
    "foot_l": "foot.L",
    "thigh_r": "thigh.R",
    "calf_r": "shin.R",
    "foot_r": "foot.R",
}

CHAR_CONFIGS = [
    {
        "out": ["shenyan.glb", "opt/shenyan.glb", "opt/shenyan_hero.glb"],
        "label": "Shenyan (Wandering Swordsman)",
        "gender": "male",
        "base_glb": "chars/base.glb",
        "target_h": 1.72,
        "width_scale": (1.00, 1.00, 1.00),
        "jaw_wide": 1.09,
        "skin_col": (0.74, 0.56, 0.44, 1.0),
        "stubble": 0.12,
        "hair_style": "topknot_pin",
        "beard_style": "none",
        "skirt_style": "split_robe",
        "sleeve_style": "bracer",
        "hip_prop": "jade",
        "shoulders": False,
        "mantle": True,
        "baldric": True,
        "cloth_tex": "caban",
        "trim_tex": "fabric_pattern_05",
        "sash_tex": "crepe_satin",
        "pants_tex": "denim_fabric_06",
        "palette": {
            "hair": (0.022, 0.022, 0.028, 1.0),
            "cloth_main": (0.09, 0.14, 0.21, 1.0),
            "cloth_inner": (0.84, 0.89, 0.94, 1.0),
            "cloth_trim": (0.14, 0.21, 0.30, 1.0),
            "sash": (0.42, 0.11, 0.11, 1.0),
            "leather": (0.16, 0.10, 0.07, 1.0),
            "bracer": (0.11, 0.085, 0.07, 1.0),
            "pants": (0.10, 0.11, 0.13, 1.0),
            "boot": (0.08, 0.06, 0.05, 1.0),
            "metal": (0.74, 0.58, 0.28, 1.0),
            "accent": (0.48, 0.68, 0.56, 1.0),
        },
        "weapon_glb": "weapons/Katana.glb",
        "weapon_name": "ShenyanBackSword",
        "weapon_parent": "chest",
        "weapon_len": 0.94,
        "anims": {
            "idle": "anims_plain/idle-a.glb",
            "walk": "anims_plain/walk.glb",
            "run": "anims_plain/jog.glb",
            "attack": "anims_plain/one-hand-slash-combo.glb",
            "attack2": "anims_plain/sword-attack.glb",
            "attack3": "anims_plain/two-handed-horizontal-swing.glb",
            "hit": "anims_plain/hit-head.glb",
            "down": "anims_plain/death-a.glb",
        },
    },
    {
        "out": ["linzhaowan.glb", "opt/linzhaowan.glb"],
        "label": "Lin Zhaowan (Swordswoman)",
        "gender": "female",
        "base_glb": "chars/sintel.glb",
        "target_h": 1.66,
        "width_scale": (1.00, 1.00, 1.00),
        "jaw_wide": 1.00,
        "skin_col": (0.74, 0.56, 0.47, 1.0),
        "stubble": 0.0,
        "hair_style": "female_bun",
        "beard_style": "none",
        "skirt_style": "pleated_long",
        "sleeve_style": "flowing_cuff",
        "hip_prop": "jade",
        "shoulders": False,
        "mantle": True,
        "baldric": True,
        "cloth_tex": "crepe_satin",
        "trim_tex": "fabric_pattern_05",
        "sash_tex": "crepe_satin",
        "pants_tex": "crepe_satin",
        "palette": {
            "hair": (0.035, 0.032, 0.040, 1.0),
            "cloth_main": (0.58, 0.34, 0.38, 1.0),
            "cloth_inner": (0.83, 0.79, 0.74, 1.0),
            "cloth_trim": (0.38, 0.19, 0.24, 1.0),
            "sash": (0.36, 0.16, 0.22, 1.0),
            "leather": (0.19, 0.11, 0.09, 1.0),
            "bracer": (0.72, 0.67, 0.61, 1.0),
            "pants": (0.52, 0.30, 0.34, 1.0),
            "boot": (0.14, 0.10, 0.11, 1.0),
            "metal": (0.72, 0.70, 0.66, 1.0),
            "accent": (0.54, 0.72, 0.60, 1.0),
        },
        "weapon_glb": "weapons/sword_E.glb",
        "weapon_name": "LinZhaoWanSword",
        "weapon_parent": "chest",
        "weapon_len": 0.86,
        "anims": {
            "idle": "anims_plain/idle-a.glb",
            "walk": "anims_plain/walk-female.glb",
            "run": "anims_plain/run-female.glb",
            "attack": "anims_plain/one-hand-slash-combo.glb",
            "hit": "anims_plain/hit-head.glb",
            "down": "anims_plain/death-b.glb",
        },
    },
    {
        "out": ["gesancheng.glb", "opt/gesancheng.glb"],
        "label": "Ge Sancheng (Merchant)",
        "gender": "male",
        "base_glb": "chars/base.glb",
        "target_h": 1.70,
        "width_scale": (1.03, 1.02, 1.00),
        "jaw_wide": 1.11,
        "skin_col": (0.68, 0.49, 0.37, 1.0),
        "stubble": 0.08,
        "hair_style": "merchant_cap",
        "beard_style": "goatee",
        "skirt_style": "split_robe",
        "sleeve_style": "bracer",
        "hip_prop": "pouch",
        "shoulders": False,
        "mantle": False,
        "baldric": False,
        "cloth_tex": "fabric_pattern_05",
        "trim_tex": "caban",
        "sash_tex": "crepe_satin",
        "pants_tex": "denim_fabric_06",
        "palette": {
            "hair": (0.12, 0.11, 0.11, 1.0),
            "cap": (0.16, 0.11, 0.09, 1.0),
            "cloth_main": (0.31, 0.24, 0.16, 1.0),
            "cloth_inner": (0.68, 0.63, 0.55, 1.0),
            "cloth_trim": (0.16, 0.12, 0.09, 1.0),
            "sash": (0.13, 0.17, 0.25, 1.0),
            "leather": (0.15, 0.10, 0.07, 1.0),
            "bracer": (0.13, 0.11, 0.09, 1.0),
            "pants": (0.14, 0.13, 0.11, 1.0),
            "boot": (0.07, 0.055, 0.045, 1.0),
            "metal": (0.58, 0.44, 0.21, 1.0),
            "accent": (0.44, 0.36, 0.25, 1.0),
        },
        "weapon_glb": "weapons/staff_B.glb",
        "weapon_name": "GeSanChengRod",
        "weapon_parent": "hand.R",
        "weapon_len": 1.05,
        "anims": {
            "idle": "anims_plain/one-hand-weapon-idle.glb",
            "walk": "anims_plain/walk-relaxed.glb",
            "run": "anims_plain/jog.glb",
            "attack": "anims_plain/staff-combo.glb",
            "hit": "anims_plain/hit-chest.glb",
            "down": "anims_plain/death-c.glb",
        },
    },
    {
        "out": ["liheng.glb", "opt/liheng.glb"],
        "label": "Li Heng (Martial Enforcer)",
        "gender": "male",
        "base_glb": "chars/base.glb",
        "target_h": 1.74,
        "width_scale": (1.06, 1.04, 1.00),
        "jaw_wide": 1.14,
        "skin_col": (0.65, 0.46, 0.34, 1.0),
        "stubble": 0.18,
        "hair_style": "browband_topknot",
        "beard_style": "full_short",
        "skirt_style": "split_tasset",
        "sleeve_style": "bracer",
        "hip_prop": "buckle",
        "shoulders": True,
        "mantle": False,
        "baldric": False,
        "cloth_tex": "caban",
        "trim_tex": "fabric_pattern_05",
        "sash_tex": "fabric_leather_02",
        "pants_tex": "denim_fabric_06",
        "palette": {
            "hair": (0.04, 0.04, 0.045, 1.0),
            "cap": (0.30, 0.09, 0.09, 1.0),
            "cloth_main": (0.14, 0.15, 0.17, 1.0),
            "cloth_inner": (0.64, 0.60, 0.54, 1.0),
            "cloth_trim": (0.31, 0.09, 0.10, 1.0),
            "sash": (0.14, 0.09, 0.065, 1.0),
            "leather": (0.14, 0.085, 0.065, 1.0),
            "bracer": (0.13, 0.09, 0.07, 1.0),
            "pants": (0.09, 0.095, 0.11, 1.0),
            "boot": (0.06, 0.05, 0.045, 1.0),
            "metal": (0.56, 0.44, 0.24, 1.0),
            "accent": (0.20, 0.15, 0.12, 1.0),
        },
        "weapon_glb": "weapons/odache.glb",
        "weapon_name": "LiHengDao",
        "weapon_parent": "hand.R",
        "weapon_len": 1.16,
        "anims": {
            "idle": "anims_plain/one-hand-weapon-idle.glb",
            "walk": "anims_plain/walk.glb",
            "run": "anims_plain/sprint.glb",
            "attack": "anims_plain/two-handed-horizontal-swing.glb",
            "hit": "anims_plain/hit-chest.glb",
            "down": "anims_plain/death-d.glb",
        },
    },
    {
        "out": ["yaoxing_dashou.glb", "opt/yaoxing_dashou.glb"],
        "label": "YaoXing Brawler",
        "gender": "male",
        "base_glb": "chars/base.glb",
        "target_h": 1.72,
        "width_scale": (1.05, 1.03, 1.00),
        "jaw_wide": 1.12,
        "skin_col": (0.63, 0.44, 0.32, 1.0),
        "stubble": 0.20,
        "hair_style": "headscarf",
        "beard_style": "mustache",
        "skirt_style": "short_tunic",
        "sleeve_style": "rolled",
        "hip_prop": "pouch",
        "shoulders": False,
        "mantle": False,
        "baldric": False,
        "cloth_tex": "denim_fabric_06",
        "trim_tex": "caban",
        "sash_tex": "brown_leather",
        "pants_tex": "caban",
        "palette": {
            "hair": (0.045, 0.042, 0.042, 1.0),
            "cap": (0.14, 0.17, 0.22, 1.0),
            "cloth_main": (0.16, 0.21, 0.28, 1.0),
            "cloth_inner": (0.63, 0.58, 0.49, 1.0),
            "cloth_trim": (0.11, 0.13, 0.16, 1.0),
            "sash": (0.24, 0.14, 0.09, 1.0),
            "leather": (0.18, 0.11, 0.075, 1.0),
            "bracer": (0.16, 0.12, 0.09, 1.0),
            "pants": (0.16, 0.15, 0.14, 1.0),
            "boot": (0.075, 0.06, 0.05, 1.0),
            "metal": (0.48, 0.38, 0.22, 1.0),
            "accent": (0.38, 0.30, 0.22, 1.0),
        },
        "weapon_glb": "weapons/Club.glb",
        "weapon_name": "YaoXingClub",
        "weapon_parent": "hand.R",
        "weapon_len": 0.86,
        "anims": {
            "idle": "anims_plain/one-hand-weapon-idle.glb",
            "walk": "anims_plain/walk-relaxed.glb",
            "run": "anims_plain/jog.glb",
            "attack": "anims_plain/sword-attack.glb",
            "hit": "anims_plain/hit-chest.glb",
            "down": "anims_plain/death-c.glb",
        },
    },
    {
        "out": ["shenyan_script.glb"],
        "label": "Jianghu Passerby",
        "gender": "male",
        "base_glb": "chars/base.glb",
        "target_h": 1.69,
        "width_scale": (1.00, 1.00, 1.00),
        "jaw_wide": 1.07,
        "skin_col": (0.69, 0.51, 0.39, 1.0),
        "stubble": 0.10,
        "hair_style": "scholar_band",
        "beard_style": "none",
        "skirt_style": "split_robe",
        "sleeve_style": "cuffed",
        "hip_prop": "none",
        "shoulders": False,
        "mantle": False,
        "baldric": False,
        "cloth_tex": "caban",
        "trim_tex": "fabric_pattern_05",
        "sash_tex": "crepe_satin",
        "pants_tex": "denim_fabric_06",
        "palette": {
            "hair": (0.045, 0.045, 0.05, 1.0),
            "cap": (0.17, 0.21, 0.24, 1.0),
            "cloth_main": (0.40, 0.37, 0.32, 1.0),
            "cloth_inner": (0.74, 0.70, 0.63, 1.0),
            "cloth_trim": (0.21, 0.19, 0.16, 1.0),
            "sash": (0.18, 0.15, 0.12, 1.0),
            "leather": (0.15, 0.10, 0.075, 1.0),
            "bracer": (0.24, 0.22, 0.19, 1.0),
            "pants": (0.16, 0.16, 0.17, 1.0),
            "boot": (0.08, 0.07, 0.065, 1.0),
            "metal": (0.50, 0.40, 0.24, 1.0),
            "accent": (0.42, 0.38, 0.30, 1.0),
        },
        "weapon_glb": None,
        "weapon_name": "",
        "weapon_parent": "hand.R",
        "weapon_len": 0.0,
        "anims": {
            "idle": "anims_plain/idle-a.glb",
            "walk": "anims_plain/walk-relaxed.glb",
            "run": "anims_plain/jog.glb",
            "attack": "anims_plain/one-hand-slash-combo.glb",
            "hit": "anims_plain/hit-head.glb",
            "down": "anims_plain/death-a.glb",
        },
    },
]


def delete_icosphere():
    for o in list(bpy.data.objects):
        if "icosphere" in o.name.lower() or o.type in {"LIGHT", "CAMERA"}:
            bpy.data.objects.remove(o, do_unlink=True)


# ------------------------------------------------------------------
# Rich procedural woven cloth, leather, skin & eye materials (for Cycles bake)
# ------------------------------------------------------------------

PBR_CLOTH_ROOT = os.path.join(RAW, "pbr_textures", "cloth")
PBR_METAL_ROOT = os.path.join(RAW, "pbr_textures", "green_metal_rust")
_IMG_CACHE = {}


def _load_pbr_image(path, colorspace="sRGB"):
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = colorspace
    return img


def make_woven_mat(name, base_col, weave_strength=0.14, ao_strength=0.38, scale=170.0, rough=0.88,
                   pbr_set="", tex_scale=2.4, bump_strength=0.32, metallic=0.0, sheen=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metallic
    if "Sheen Weight" in bsdf.inputs:
        bsdf.inputs["Sheen Weight"].default_value = sheen
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    # Resolve real Poly Haven PBR maps when specified and present on disk
    pbr_dir = None
    if pbr_set == "bronze_rust" and os.path.isdir(PBR_METAL_ROOT):
        pbr_dir = PBR_METAL_ROOT
    elif pbr_set:
        cand = os.path.join(PBR_CLOTH_ROOT, pbr_set)
        if os.path.isdir(cand):
            pbr_dir = cand

    if pbr_dir and os.path.isfile(os.path.join(pbr_dir, "diff.jpg")):
        tc = nt.nodes.new("ShaderNodeTexCoord")
        mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = (tex_scale, tex_scale, tex_scale)
        nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])

        tx_d = nt.nodes.new("ShaderNodeTexImage")
        tx_d.image = _load_pbr_image(os.path.join(pbr_dir, "diff.jpg"), "sRGB")
        tx_d.projection = "BOX"
        tx_d.projection_blend = 0.25
        nt.links.new(mp.outputs["Vector"], tx_d.inputs["Vector"])

        # Normalize photo albedo luminance around mid-value and multiply/mix with curated wuxia palette
        bw_tex = nt.nodes.new("ShaderNodeRGBToBW")
        nt.links.new(tx_d.outputs["Color"], bw_tex.inputs["Color"])

        det_range = nt.nodes.new("ShaderNodeMapRange")
        det_range.inputs["From Min"].default_value = 0.05
        det_range.inputs["From Max"].default_value = 0.85
        det_range.inputs["To Min"].default_value = max(0.45, 1.0 - weave_strength * 2.2)
        det_range.inputs["To Max"].default_value = min(1.32, 1.0 + weave_strength * 1.1)
        nt.links.new(bw_tex.outputs["Val"], det_range.inputs["Value"])

        col_dark = (base_col[0] * 0.72, base_col[1] * 0.72, base_col[2] * 0.72, 1.0)
        col_hi = (min(1.0, base_col[0] * 1.08), min(1.0, base_col[1] * 1.08), min(1.0, base_col[2] * 1.08), 1.0)
        pal_ramp = nt.nodes.new("ShaderNodeMix")
        pal_ramp.data_type = "RGBA"
        pal_ramp.inputs["A"].default_value = col_dark
        pal_ramp.inputs["B"].default_value = col_hi
        nt.links.new(bw_tex.outputs["Val"], pal_ramp.inputs["Factor"])

        tex_blend = nt.nodes.new("ShaderNodeMix")
        tex_blend.data_type = "RGBA"
        tex_blend.blend_type = "MULTIPLY"
        tex_blend.inputs["Factor"].default_value = 0.50 if pbr_set not in ("brown_leather", "fabric_leather_02") else 0.58
        nt.links.new(pal_ramp.outputs["Result"], tex_blend.inputs["A"])
        nt.links.new(tx_d.outputs["Color"], tex_blend.inputs["B"])

        # Subtle crevice darkening via Cycles AO
        ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 8
        ao.inputs["Distance"].default_value = 0.05
        nt.links.new(tex_blend.outputs["Result"], ao.inputs["Color"])

        ao_dark = nt.nodes.new("ShaderNodeMix")
        ao_dark.data_type = "RGBA"
        ao_dark.blend_type = "MULTIPLY"
        ao_dark.inputs["Factor"].default_value = min(0.28, ao_strength)
        nt.links.new(tex_blend.outputs["Result"], ao_dark.inputs["A"])
        nt.links.new(ao.outputs["AO"], ao_dark.inputs["B"])
        nt.links.new(ao_dark.outputs["Result"], bsdf.inputs["Base Color"])

        nor_path = os.path.join(pbr_dir, "nor_gl.jpg")
        if os.path.isfile(nor_path):
            tx_n = nt.nodes.new("ShaderNodeTexImage")
            tx_n.image = _load_pbr_image(nor_path, "Non-Color")
            tx_n.projection = "BOX"
            tx_n.projection_blend = 0.25
            nt.links.new(mp.outputs["Vector"], tx_n.inputs["Vector"])
            nbw = nt.nodes.new("ShaderNodeRGBToBW")
            nt.links.new(tx_n.outputs["Color"], nbw.inputs["Color"])
            bump = nt.nodes.new("ShaderNodeBump")
            bump.inputs["Strength"].default_value = bump_strength
            bump.inputs["Distance"].default_value = 0.0028
            nt.links.new(nbw.outputs["Val"], bump.inputs["Height"])
            nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

        rgh_path = os.path.join(pbr_dir, "rough.jpg")
        if os.path.isfile(rgh_path):
            tx_r = nt.nodes.new("ShaderNodeTexImage")
            tx_r.image = _load_pbr_image(rgh_path, "Non-Color")
            tx_r.projection = "BOX"
            tx_r.projection_blend = 0.25
            nt.links.new(mp.outputs["Vector"], tx_r.inputs["Vector"])
            rrng = nt.nodes.new("ShaderNodeMapRange")
            rrng.inputs["From Min"].default_value = 0.15
            rrng.inputs["From Max"].default_value = 0.90
            rrng.inputs["To Min"].default_value = max(0.14, rough - 0.14)
            rrng.inputs["To Max"].default_value = min(0.96, rough + 0.12)
            nt.links.new(tx_r.outputs["Color"], rrng.inputs["Value"])
            nt.links.new(rrng.outputs["Result"], bsdf.inputs["Roughness"])
        return mat

    # Procedural weave fallback (hair / brows / lashes / studio floor)
    tex_coord = nt.nodes.new("ShaderNodeNewGeometry")
    wave_u = nt.nodes.new("ShaderNodeTexWave")
    wave_u.wave_type = "BANDS"
    wave_u.bands_direction = "X"
    wave_u.inputs["Scale"].default_value = scale
    wave_u.inputs["Distortion"].default_value = 1.6
    nt.links.new(tex_coord.outputs["Position"], wave_u.inputs["Vector"])

    wave_v = nt.nodes.new("ShaderNodeTexWave")
    wave_v.wave_type = "BANDS"
    wave_v.bands_direction = "Z"
    wave_v.inputs["Scale"].default_value = scale
    wave_v.inputs["Distortion"].default_value = 1.6
    nt.links.new(tex_coord.outputs["Position"], wave_v.inputs["Vector"])

    weave_mix = nt.nodes.new("ShaderNodeMix")
    weave_mix.data_type = "FLOAT"
    weave_mix.inputs["Factor"].default_value = 0.5
    nt.links.new(wave_u.outputs["Fac"], weave_mix.inputs["A"])
    nt.links.new(wave_v.outputs["Fac"], weave_mix.inputs["B"])

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 18.0
    noise.inputs["Detail"].default_value = 4.0
    nt.links.new(tex_coord.outputs["Position"], noise.inputs["Vector"])

    macro_mix = nt.nodes.new("ShaderNodeMix")
    macro_mix.data_type = "FLOAT"
    macro_mix.inputs["Factor"].default_value = 0.45
    nt.links.new(weave_mix.outputs["Result"], macro_mix.inputs["A"])
    nt.links.new(noise.outputs["Fac"], macro_mix.inputs["B"])

    dark_col = (base_col[0] * (1.0 - weave_strength), base_col[1] * (1.0 - weave_strength), base_col[2] * (1.0 - weave_strength), 1.0)
    light_col = (min(1.0, base_col[0] * (1.0 + weave_strength * 0.45)), min(1.0, base_col[1] * (1.0 + weave_strength * 0.45)), min(1.0, base_col[2] * (1.0 + weave_strength * 0.45)), 1.0)

    col_ramp = nt.nodes.new("ShaderNodeMix")
    col_ramp.data_type = "RGBA"
    col_ramp.inputs["A"].default_value = dark_col
    col_ramp.inputs["B"].default_value = light_col
    nt.links.new(macro_mix.outputs["Result"], col_ramp.inputs["Factor"])

    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.045
    nt.links.new(col_ramp.outputs["Result"], ao.inputs["Color"])

    ao_dark = nt.nodes.new("ShaderNodeMix")
    ao_dark.data_type = "RGBA"
    ao_dark.blend_type = "MULTIPLY"
    ao_dark.inputs["Factor"].default_value = min(0.24, ao_strength)
    nt.links.new(col_ramp.outputs["Result"], ao_dark.inputs["A"])
    nt.links.new(ao.outputs["AO"], ao_dark.inputs["B"])
    nt.links.new(ao_dark.outputs["Result"], bsdf.inputs["Base Color"])

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = bump_strength * 0.55
    bump.inputs["Distance"].default_value = 0.0018
    nt.links.new(macro_mix.outputs["Result"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def make_skin_mat(name, skin_col, stubble=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.54
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    geom = nt.nodes.new("ShaderNodeNewGeometry")
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 72.0
    noise.inputs["Detail"].default_value = 6.0
    nt.links.new(geom.outputs["Position"], noise.inputs["Vector"])

    # Fine skin pore micro-bump for non-plastic PBR highlight breakup
    pore_n = nt.nodes.new("ShaderNodeTexNoise")
    pore_n.inputs["Scale"].default_value = 340.0
    pore_n.inputs["Detail"].default_value = 6.0
    nt.links.new(geom.outputs["Position"], pore_n.inputs["Vector"])
    sbump = nt.nodes.new("ShaderNodeBump")
    sbump.inputs["Strength"].default_value = 0.08
    sbump.inputs["Distance"].default_value = 0.0012
    nt.links.new(pore_n.outputs["Fac"], sbump.inputs["Height"])
    nt.links.new(sbump.outputs["Normal"], bsdf.inputs["Normal"])

    # Subtle T-zone sheen vs matte cheek roughness variation
    srng = nt.nodes.new("ShaderNodeMapRange")
    srng.inputs["From Min"].default_value = 0.25
    srng.inputs["From Max"].default_value = 0.75
    srng.inputs["To Min"].default_value = 0.46
    srng.inputs["To Max"].default_value = 0.64
    nt.links.new(noise.outputs["Fac"], srng.inputs["Value"])
    nt.links.new(srng.outputs["Result"], bsdf.inputs["Roughness"])

    warm_a = (skin_col[0] * 0.92, skin_col[1] * 0.89, skin_col[2] * 0.87, 1.0)
    warm_b = (min(1.0, skin_col[0] * 1.04), min(1.0, skin_col[1] * 1.02), min(1.0, skin_col[2] * 1.00), 1.0)
    skin_var = nt.nodes.new("ShaderNodeMix")
    skin_var.data_type = "RGBA"
    skin_var.inputs["A"].default_value = warm_a
    skin_var.inputs["B"].default_value = warm_b
    nt.links.new(noise.outputs["Fac"], skin_var.inputs["Factor"])

    # Subtle warm blood undertone + realistic crevice AO (avoid harsh dark under-nose/mouth smudges)
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 12
    ao.inputs["Distance"].default_value = 0.026

    ao_col = nt.nodes.new("ShaderNodeMix")
    ao_col.data_type = "RGBA"
    ao_col.inputs["A"].default_value = (skin_col[0] * 0.79, skin_col[1] * 0.67, skin_col[2] * 0.60, 1.0)
    nt.links.new(skin_var.outputs["Result"], ao_col.inputs["B"])
    nt.links.new(ao.outputs["AO"], ao_col.inputs["Factor"])

    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geom.outputs["Position"], sep.inputs["Vector"])

    # Natural subtle lip crimson flush around z ~ 1.595..1.615, |x| < 0.025, y < -0.072
    lx = nt.nodes.new("ShaderNodeMath")
    lx.operation = "ABSOLUTE"
    nt.links.new(sep.outputs["X"], lx.inputs[0])
    lx_m = nt.nodes.new("ShaderNodeMapRange")
    lx_m.inputs["From Min"].default_value = 0.028
    lx_m.inputs["From Max"].default_value = 0.004
    nt.links.new(lx.outputs["Value"], lx_m.inputs["Value"])
    lz_lo = nt.nodes.new("ShaderNodeMapRange")
    lz_lo.inputs["From Min"].default_value = 1.578
    lz_lo.inputs["From Max"].default_value = 1.594
    nt.links.new(sep.outputs["Z"], lz_lo.inputs["Value"])
    lz_hi = nt.nodes.new("ShaderNodeMapRange")
    lz_hi.inputs["From Min"].default_value = 1.618
    lz_hi.inputs["From Max"].default_value = 1.600
    nt.links.new(sep.outputs["Z"], lz_hi.inputs["Value"])
    ly_m = nt.nodes.new("ShaderNodeMapRange")
    ly_m.inputs["From Min"].default_value = -0.068
    ly_m.inputs["From Max"].default_value = -0.088
    nt.links.new(sep.outputs["Y"], ly_m.inputs["Value"])

    lm1 = nt.nodes.new("ShaderNodeMath"); lm1.operation = "MULTIPLY"
    nt.links.new(lx_m.outputs["Result"], lm1.inputs[0]); nt.links.new(lz_lo.outputs["Result"], lm1.inputs[1])
    lm2 = nt.nodes.new("ShaderNodeMath"); lm2.operation = "MULTIPLY"
    nt.links.new(lm1.outputs["Value"], lm2.inputs[0]); nt.links.new(lz_hi.outputs["Result"], lm2.inputs[1])
    lm3 = nt.nodes.new("ShaderNodeMath"); lm3.operation = "MULTIPLY"
    nt.links.new(lm2.outputs["Value"], lm3.inputs[0]); nt.links.new(ly_m.outputs["Result"], lm3.inputs[1])
    lm4 = nt.nodes.new("ShaderNodeMath"); lm4.operation = "MULTIPLY"
    lm4.inputs[1].default_value = 0.42
    nt.links.new(lm3.outputs["Value"], lm4.inputs[0])

    lip_mix = nt.nodes.new("ShaderNodeMix")
    lip_mix.data_type = "RGBA"
    lip_mix.inputs["B"].default_value = (skin_col[0] * 0.78, skin_col[1] * 0.44, skin_col[2] * 0.42, 1.0)
    nt.links.new(ao_col.outputs["Result"], lip_mix.inputs["A"])
    nt.links.new(lm4.outputs["Value"], lip_mix.inputs["Factor"])

    last_out = lip_mix.outputs["Result"]

    if stubble > 0.01:
        z_hi = nt.nodes.new("ShaderNodeMapRange")
        z_hi.inputs["From Min"].default_value = 1.615
        z_hi.inputs["From Max"].default_value = 1.595
        nt.links.new(sep.outputs["Z"], z_hi.inputs["Value"])

        z_lo = nt.nodes.new("ShaderNodeMapRange")
        z_lo.inputs["From Min"].default_value = 1.535
        z_lo.inputs["From Max"].default_value = 1.560
        nt.links.new(sep.outputs["Z"], z_lo.inputs["Value"])

        y_front = nt.nodes.new("ShaderNodeMapRange")
        y_front.inputs["From Min"].default_value = -0.030
        y_front.inputs["From Max"].default_value = -0.068
        nt.links.new(sep.outputs["Y"], y_front.inputs["Value"])

        m1 = nt.nodes.new("ShaderNodeMath")
        m1.operation = "MULTIPLY"
        nt.links.new(z_hi.outputs["Result"], m1.inputs[0])
        nt.links.new(z_lo.outputs["Result"], m1.inputs[1])

        m2 = nt.nodes.new("ShaderNodeMath")
        m2.operation = "MULTIPLY"
        nt.links.new(m1.outputs["Value"], m2.inputs[0])
        nt.links.new(y_front.outputs["Result"], m2.inputs[1])

        m3 = nt.nodes.new("ShaderNodeMath")
        m3.operation = "MULTIPLY"
        m3.inputs[1].default_value = stubble
        nt.links.new(m2.outputs["Value"], m3.inputs[0])

        stub_mix = nt.nodes.new("ShaderNodeMix")
        stub_mix.data_type = "RGBA"
        stub_mix.inputs["B"].default_value = (skin_col[0] * 0.56, skin_col[1] * 0.50, skin_col[2] * 0.47, 1.0)
        nt.links.new(last_out, stub_mix.inputs["A"])
        nt.links.new(m3.outputs["Value"], stub_mix.inputs["Factor"])
        last_out = stub_mix.outputs["Result"]

    nt.links.new(last_out, bsdf.inputs["Base Color"])
    return mat


def make_eyeball_mat(name="EyeScleraIris", eye_x=0.0415, eye_z=1.668):
    """Procedural centered dark Asian iris & pupil mapped dynamically to sculpted eyeball centers."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.14
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    # Mirror |X| so both eyes share exact radial distance from measured eyeball centers
    geom = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geom.outputs["Position"], sep.inputs["Vector"])

    ax = nt.nodes.new("ShaderNodeMath")
    ax.operation = "ABSOLUTE"
    nt.links.new(sep.outputs["X"], ax.inputs[0])

    dx = nt.nodes.new("ShaderNodeMath")
    dx.operation = "SUBTRACT"
    dx.inputs[1].default_value = eye_x
    nt.links.new(ax.outputs["Value"], dx.inputs[0])

    dz = nt.nodes.new("ShaderNodeMath")
    dz.operation = "SUBTRACT"
    dz.inputs[1].default_value = eye_z
    nt.links.new(sep.outputs["Z"], dz.inputs[0])

    dx2 = nt.nodes.new("ShaderNodeMath")
    dx2.operation = "POWER"
    dx2.inputs[1].default_value = 2.0
    nt.links.new(dx.outputs["Value"], dx2.inputs[0])

    dz2 = nt.nodes.new("ShaderNodeMath")
    dz2.operation = "POWER"
    dz2.inputs[1].default_value = 2.0
    nt.links.new(dz.outputs["Value"], dz2.inputs[0])

    dsum = nt.nodes.new("ShaderNodeMath")
    dsum.operation = "ADD"
    nt.links.new(dx2.outputs["Value"], dsum.inputs[0])
    nt.links.new(dz2.outputs["Value"], dsum.inputs[1])

    dist = nt.nodes.new("ShaderNodeMath")
    dist.operation = "SQRT"
    nt.links.new(dsum.outputs["Value"], dist.inputs[0])

    iris_mask = nt.nodes.new("ShaderNodeMapRange")
    iris_mask.inputs["From Min"].default_value = 0.0092
    iris_mask.inputs["From Max"].default_value = 0.0108
    iris_mask.inputs["To Min"].default_value = 1.0
    iris_mask.inputs["To Max"].default_value = 0.0
    nt.links.new(dist.outputs["Value"], iris_mask.inputs["Value"])

    pupil_mask = nt.nodes.new("ShaderNodeMapRange")
    pupil_mask.inputs["From Min"].default_value = 0.0040
    pupil_mask.inputs["From Max"].default_value = 0.0052
    pupil_mask.inputs["To Min"].default_value = 1.0
    pupil_mask.inputs["To Max"].default_value = 0.0
    nt.links.new(dist.outputs["Value"], pupil_mask.inputs["Value"])

    sclera_iris = nt.nodes.new("ShaderNodeMix")
    sclera_iris.data_type = "RGBA"
    sclera_iris.inputs["A"].default_value = (0.70, 0.67, 0.64, 1.0)
    sclera_iris.inputs["B"].default_value = (0.10, 0.068, 0.050, 1.0)
    nt.links.new(iris_mask.outputs["Result"], sclera_iris.inputs["Factor"])

    iris_pupil = nt.nodes.new("ShaderNodeMix")
    iris_pupil.data_type = "RGBA"
    iris_pupil.inputs["B"].default_value = (0.02, 0.02, 0.02, 1.0)
    nt.links.new(sclera_iris.outputs["Result"], iris_pupil.inputs["A"])
    nt.links.new(pupil_mask.outputs["Result"], iris_pupil.inputs["Factor"])

    nt.links.new(iris_pupil.outputs["Result"], bsdf.inputs["Base Color"])
    return mat


# ------------------------------------------------------------------
# Head Grafting & Masculinization (1:7.2 mature adult ratio)
# ------------------------------------------------------------------

def extract_sintel_head_islands():
    """Import sintel.glb, extract head + eyeballs + lashes/cornea as clean mesh object with bone weights."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(RAW, "chars/sintel.glb"))
    new_objs = [o for o in bpy.data.objects if o not in before]
    s_main = None
    for o in new_objs:
        if o.type == "MESH" and "MainMesh" in o.name:
            s_main = o
            break
    for o in new_objs:
        if o != s_main:
            bpy.data.objects.remove(o, do_unlink=True)
    assert s_main is not None, "Missing MainMesh in sintel.glb"

    bm = bmesh.new()
    bm.from_mesh(s_main.data)
    visited = set()
    keep_verts = set()
    eyeball_verts = set()
    lash_verts = set()
    head_half_verts = set()

    for v in bm.verts:
        if v.index in visited:
            continue
        stack, comp = [v], []
        visited.add(v.index)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.link_edges:
                o = e.other_vert(cur)
                if o.index not in visited:
                    visited.add(o.index)
                    stack.append(o)
        zs = [c.co.z for c in comp]
        xs = [c.co.x for c in comp]
        if min(zs) >= 1.52 and max(abs(x) for x in xs) < 0.13:
            idxs = {c.index for c in comp}
            keep_verts.update(idxs)
            if 200 <= len(comp) <= 280:
                eyeball_verts.update(idxs)
            elif len(comp) < 120:
                lash_verts.update(idxs)
            else:
                head_half_verts.update(idxs)

    del_verts = [v for v in bm.verts if v.index not in keep_verts]
    bmesh.ops.delete(bm, geom=del_verts, context="VERTS")
    bm.to_mesh(s_main.data)
    bm.free()

    # Re-tag islands on cleaned mesh
    bm = bmesh.new()
    bm.from_mesh(s_main.data)
    visited = set()
    island_type = {}
    for v in bm.verts:
        if v.index in visited:
            continue
        stack, comp = [v], []
        visited.add(v.index)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.link_edges:
                o = e.other_vert(cur)
                if o.index not in visited:
                    visited.add(o.index)
                    stack.append(o)
        tag = "eye" if 200 <= len(comp) <= 280 else ("lash" if len(comp) < 120 else "skin")
        for c in comp:
            island_type[c.index] = tag
    # Symmetry-center head halves (+0.0025m in X)
    for v in bm.verts:
        v.co.x += 0.0025
    bm.to_mesh(s_main.data)
    bm.free()
    s_main.data.update()
    return s_main, island_type


def sculpt_mature_male_head(head_obj, cfg):
    """Masculinize jaw, brow, cheekbones, lips, neck union, and adjust skull ratio for mature 1:7.2 adult."""
    jw = cfg.get("jaw_wide", 1.12)
    mesh = head_obj.data
    for v in mesh.vertices:
        x, y, z = v.co.x, v.co.y, v.co.z
        # Slight overall compacting around chin/neck (z=1.54) so skull fits 1:7.3 mature hero proportion
        v.co.x = x * 0.965
        v.co.y = -0.01 + (y + 0.01) * 0.965
        v.co.z = 1.54 + (z - 1.54) * 0.945
        z = v.co.z
        x = v.co.x
        y = v.co.y
        if z > 1.70:
            v.co.z = 1.70 + (z - 1.70) * 0.86
        # Square jaw & chin broadening
        if 1.535 <= z <= 1.635:
            t_z = math.sin(min(1.0, max(0.0, (z - 1.535) / 0.10)) * math.pi)
            v.co.x = x * (1.0 + (jw - 1.0) * (0.45 + 0.55 * t_z))
            if y < -0.045 and z < 1.595 and abs(x) < 0.042:
                v.co.y -= 0.0045
                v.co.z -= 0.002
        # Jaw corner definition
        if 1.555 <= z <= 1.615 and abs(x) > 0.032 and y > -0.045:
            v.co.z -= 0.004
        # Stronger brow ridge & cheekbones
        if 1.665 <= z <= 1.700 and y < -0.068 and abs(x) < 0.058:
            v.co.y -= 0.0045
        if 1.615 <= z <= 1.655 and 0.030 < abs(x) < 0.068 and y < -0.035:
            v.co.y -= 0.003
            v.co.x *= 1.04
        # Neck union flare slightly back toward base.glb neck
        if z < 1.565 and y > -0.03:
            blend = max(0.0, min(1.0, (1.565 - z) / 0.04))
            v.co.y += blend * 0.015
            v.co.x *= 1.0 + blend * 0.12
    mesh.update()


def prepare_base_and_head(cfg):
    """Build mature adult base body + sculpted face/eyes for both male and female configs."""
    bpy.ops.import_scene.gltf(filepath=os.path.join(RAW, cfg["base_glb"]))
    delete_icosphere()
    arm = [o for o in bpy.data.objects if o.type == "ARMATURE"][0]
    arm.name = "Armature"

    skin_mat = make_skin_mat("MatureSkin", cfg["skin_col"], cfg.get("stubble", 0.0))
    eye_mat = None
    lash_mat = make_woven_mat("EyeLashes", (0.045, 0.035, 0.035, 1.0), weave_strength=0.05, ao_strength=0.25, rough=0.65)
    brow_mat = make_woven_mat("Eyebrows", cfg["palette"]["hair"], weave_strength=0.10, ao_strength=0.20, rough=0.80)

    if cfg["gender"] == "female":
        # Remove Sintel's modern hair, belt, pouch; keep sculpted MainMesh
        for o in list(bpy.data.objects):
            if o.type == "MESH" and any(k in o.name for k in ("Hair", "Belt", "Pouch")):
                bpy.data.objects.remove(o, do_unlink=True)
        body = [o for o in bpy.data.objects if o.type == "MESH"][0]
        body.name = "BaseClean"
        # Tag eye & lash islands on MainMesh, assign clean skin/eye/lash mats
        bm = bmesh.new()
        bm.from_mesh(body.data)
        visited = set()
        island_type = {}
        for v in bm.verts:
            if v.index in visited:
                continue
            stack, comp = [v], []
            visited.add(v.index)
            while stack:
                cur = stack.pop()
                comp.append(cur)
                for e in cur.link_edges:
                    o = e.other_vert(cur)
                    if o.index not in visited:
                        visited.add(o.index)
                        stack.append(o)
            zs = [c.co.z for c in comp]
            xs = [c.co.x for c in comp]
            if min(zs) >= 1.52 and max(abs(x) for x in xs) < 0.13:
                tag = "eye" if 200 <= len(comp) <= 280 else ("lash" if len(comp) < 120 else "skin")
                for c in comp:
                    island_type[c.index] = tag
            else:
                for c in comp:
                    island_type[c.index] = "body"
        # Center tiny -0.0025m Sintel head offset
        eye_cos = []
        for v in bm.verts:
            t_v = island_type.get(v.index)
            if t_v in {"eye", "lash", "skin"}:
                v.co.x += 0.0025
                if t_v == "eye":
                    eye_cos.append(v.co.copy())
        if eye_cos:
            ex = sum(abs(c.x) for c in eye_cos) / len(eye_cos)
            ez = sum(c.z for c in eye_cos) / len(eye_cos)
            eye_mat = make_eyeball_mat(eye_x=ex, eye_z=ez)
        else:
            eye_mat = make_eyeball_mat()
        bm.to_mesh(body.data)
        bm.free()

        body.data.materials.clear()
        body.data.materials.append(skin_mat)
        body.data.materials.append(eye_mat)
        body.data.materials.append(lash_mat)
        for p in body.data.polygons:
            tags = {island_type.get(vi, "body") for vi in p.vertices}
            if "eye" in tags:
                p.material_index = 1
            elif "lash" in tags:
                p.material_index = 2
            else:
                p.material_index = 0
            p.use_smooth = True

        # Snapshot WeightSource BEFORE pruning covered skin under robes/skirt
        bpy.ops.object.select_all(action="DESELECT")
        body.select_set(True)
        bpy.context.view_layer.objects.active = body
        bpy.ops.object.duplicate()
        weight_src = bpy.context.active_object
        weight_src.name = "WeightSource"

        # Prune covered Sintel body polygons; keep ONLY neck/small front throat hollow, hands, and shoes so chest never pokes out!
        body.data.materials.append(make_woven_mat("FemaleShoeBoot", cfg["palette"]["boot"], weave_strength=0.16, ao_strength=0.28, rough=0.52, pbr_set="brown_leather", tex_scale=6.0, bump_strength=0.48))
        bm_f = bmesh.new()
        bm_f.from_mesh(body.data)
        del_f = []
        shoe_f = []
        for f in bm_f.faces:
            c = f.calc_center_median()
            keep = (
                (c.z >= 1.495 and abs(c.x) < 0.072)
                or (abs(c.x) >= 0.545)
                or (c.z <= 0.21)
            )
            if not keep:
                del_f.append(f)
            elif c.z <= 0.21:
                shoe_f.append(f)
        for f in shoe_f:
            f.material_index = 3  # FemaleShoeBoot
        bmesh.ops.delete(bm_f, geom=del_f, context="FACES")
        bm_f.to_mesh(body.data)
        bm_f.free()
        body.data.update()
        return arm, body, weight_src, brow_mat

    # Male character: base.glb muscular adult body + grafted masculinized Sintel head
    body = [o for o in bpy.data.objects if o.type == "MESH"][0]
    body.name = "BaseClean"
    body.data.materials.clear()
    body.data.materials.append(skin_mat)
    for p in body.data.polygons:
        p.material_index = 0
        p.use_smooth = True

    # Snapshot clean WeightSource BEFORE cutting mannequin skull
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.duplicate()
    weight_src = bpy.context.active_object
    weight_src.name = "WeightSource"

    # Keep ONLY neck + tiny tucked front collarbone V + forearm/hands so chest never clips through robe!
    h_idx = body.vertex_groups["head"].index if "head" in body.vertex_groups else -1
    hl_idx = body.vertex_groups["head_leaf"].index if "head_leaf" in body.vertex_groups else -1
    expose_x = 0.375 if cfg["sleeve_style"] == "rolled" else 0.675
    del_p = set()
    for p in body.data.polygons:
        c = p.center
        hw = 0.0
        zs = [body.data.vertices[vi].co.z for vi in p.vertices]
        for vi in p.vertices:
            w = sum(g.weight for g in body.data.vertices[vi].groups if g.group in (h_idx, hl_idx))
            hw += w
        hw /= len(p.vertices)
        if hw > 0.45 and min(zs) > 1.545:
            del_p.add(p.index)
            continue
        keep_exposed_skin = (
            (c.z >= 1.488 and abs(c.x) < 0.068)
            or (abs(c.x) >= expose_x)
        )
        if not keep_exposed_skin:
            del_p.add(p.index)

    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in del_p], context="FACES")
    bm.to_mesh(body.data)
    bm.free()

    # Taper remaining neck stump top ring inside head column so zero stub pokes out chin/jaw
    n_idx = body.vertex_groups["neck_01"].index if "neck_01" in body.vertex_groups else -1
    for v in body.data.vertices:
        w = sum(g.weight for g in v.groups if g.group in (h_idx, hl_idx, n_idx))
        if w > 0.35 and v.co.z > 1.525 and abs(v.co.x) < 0.11:
            t = min(1.0, (v.co.z - 1.525) / 0.04)
            v.co.x *= 1.0 - 0.16 * t
            v.co.y = 0.015 + (v.co.y - 0.015) * (1.0 - 0.14 * t)
    body.data.update()

    # Extract, masculinize, weld skin centerline, and subdivide Sintel head + eyeballs + lashes
    head_obj, island_type = extract_sintel_head_islands()
    head_obj.name = "GraftedHead"
    sculpt_mature_male_head(head_obj, cfg)

    eye_cos = [
        head_obj.data.vertices[vi].co
        for vi, tag in island_type.items()
        if tag == "eye" and vi < len(head_obj.data.vertices)
    ]
    if eye_cos:
        ex = sum(abs(c.x) for c in eye_cos) / len(eye_cos)
        ez = sum(c.z for c in eye_cos) / len(eye_cos)
        eye_mat = make_eyeball_mat(eye_x=ex, eye_z=ez)
    else:
        eye_mat = make_eyeball_mat(eye_x=0.0400, eye_z=1.661)

    head_obj.data.materials.clear()
    head_obj.data.materials.append(skin_mat)
    head_obj.data.materials.append(eye_mat)
    head_obj.data.materials.append(lash_mat)
    skin_vert_idxs = set()
    for p in head_obj.data.polygons:
        tags = {island_type.get(vi, "skin") for vi in p.vertices}
        if "eye" in tags:
            p.material_index = 1
        elif "lash" in tags:
            p.material_index = 2
        else:
            p.material_index = 0
            skin_vert_idxs.update(p.vertices)
        p.use_smooth = True

    # Weld mirrored Sintel head half seam along x=0 ONLY on skin vertices so forehead/chin never split on SUBSURF
    bm_hd = bmesh.new()
    bm_hd.from_mesh(head_obj.data)
    weld_vs = [v for v in bm_hd.verts if v.index in skin_vert_idxs and abs(v.co.x) < 0.012]
    if weld_vs:
        bmesh.ops.remove_doubles(bm_hd, verts=weld_vs, dist=0.0025)
    bm_hd.to_mesh(head_obj.data)
    bm_hd.free()

    # Ensure grafted head only keeps neck/head bone weights compatible with base armature
    keep_b = {"neck_01", "head", "head_leaf", "spine_03", "clavicle_l", "clavicle_r"}
    for vg in list(head_obj.vertex_groups):
        if vg.name not in keep_b:
            head_obj.vertex_groups.remove(vg)

    # Catmull-Clark level 1 on head gives smooth realistic nose bridge, eyelids, lips, and cheekbones
    bpy.ops.object.select_all(action="DESELECT")
    head_obj.select_set(True)
    bpy.context.view_layer.objects.active = head_obj
    sub_mod = head_obj.modifiers.new("HeadSmoothSubsurf", "SUBSURF")
    sub_mod.levels = 1
    sub_mod.render_levels = 1
    sub_mod.boundary_smooth = "PRESERVE_CORNERS"
    bpy.ops.object.modifier_move_to_index(modifier="HeadSmoothSubsurf", index=0)
    bpy.ops.object.modifier_apply(modifier="HeadSmoothSubsurf")

    # Join grafted head into body mesh cleanly
    bpy.ops.object.select_all(action="DESELECT")
    head_obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    return arm, body, weight_src, brow_mat


# ------------------------------------------------------------------
# Weight Transfer & Mesh Utility Helpers
# ------------------------------------------------------------------

def transfer_weights_and_join(body, arm, weight_src, new_obj, smooth_repeat=2):
    """Transfer 66-bone vertex weights from WeightSource onto sculpted garment/hair and join into body."""
    bpy.ops.object.select_all(action="DESELECT")
    new_obj.select_set(True)
    bpy.context.view_layer.objects.active = new_obj

    mod = new_obj.modifiers.new("DataTransferWeights", "DATA_TRANSFER")
    mod.object = weight_src
    mod.use_vert_data = True
    mod.data_types_verts = {"VGROUP_WEIGHTS"}
    mod.vert_mapping = "POLYINTERP_NEAREST"
    bpy.ops.object.datalayout_transfer(modifier="DataTransferWeights")
    bpy.ops.object.modifier_apply(modifier="DataTransferWeights")

    if len(new_obj.vertex_groups) > 0:
        new_obj.vertex_groups.active_index = 0
        bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
        bpy.ops.object.vertex_group_normalize_all(lock_active=False)
        if smooth_repeat > 0:
            bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.35, repeat=smooth_repeat)
        bpy.ops.object.mode_set(mode="OBJECT")

    bpy.ops.object.select_all(action="DESELECT")
    new_obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def add_fixed_head_weights_and_join(body, new_obj, bone_name="head"):
    vg = new_obj.vertex_groups.new(name=bone_name)
    vg.add(list(range(len(new_obj.data.vertices))), 1.0, "REPLACE")
    bpy.ops.object.select_all(action="DESELECT")
    new_obj.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def new_bmesh_obj(name, bm, mat):
    mesh = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(mesh)
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def make_tube_along_pts(bm, pts, radii, segs=12, mat_idx=0, cap_ends=True):
    """Add a smooth tapered tubular strip/lock/beard along 3D curve pts."""
    rings = []
    n = len(pts)
    for i, p in enumerate(pts):
        if i == 0:
            tangent = (pts[1] - pts[0]).normalized()
        elif i == n - 1:
            tangent = (pts[-1] - pts[-2]).normalized()
        else:
            tangent = (pts[i + 1] - pts[i - 1]).normalized()
        ref = mathutils.Vector((0.0, 0.0, 1.0)) if abs(tangent.z) < 0.85 else mathutils.Vector((0.0, 1.0, 0.0))
        u = tangent.cross(ref).normalized()
        v = tangent.cross(u).normalized()
        rx, ry = radii[i] if isinstance(radii[i], tuple) else (radii[i], radii[i])
        row = []
        for si in range(segs):
            a = (si / segs) * math.tau
            pos = p + u * (math.cos(a) * rx) + v * (math.sin(a) * ry)
            row.append(bm.verts.new(pos))
        rings.append(row)
    for i in range(n - 1):
        for si in range(segs):
            s2 = (si + 1) % segs
            f = bm.faces.new((rings[i][si], rings[i][s2], rings[i + 1][s2], rings[i + 1][si]))
            f.material_index = mat_idx
            f.smooth = True
    if cap_ends and segs >= 3:
        f0 = bm.faces.new(list(reversed(rings[0])))
        f0.material_index = mat_idx
        f1 = bm.faces.new(rings[-1])
        f1.material_index = mat_idx


# ------------------------------------------------------------------
# Authentic Chinese Jianghu Outfit Builder
# ------------------------------------------------------------------

def build_hanfu_outfit(arm, body, weight_src, cfg):
    """Build multi-layered YanYun-style Hanfu robe, mantle, leather sword baldric, waist belt & pleated drape."""
    pal = cfg["palette"]
    cloth_set = cfg.get("cloth_tex", "caban")
    trim_set = cfg.get("trim_tex", "fabric_pattern_05")
    sash_set = cfg.get("sash_tex", "crepe_satin")
    pants_set = cfg.get("pants_tex", "denim_fabric_06")
    mat_main = make_woven_mat("ClothMain", pal["cloth_main"], weave_strength=0.25, ao_strength=0.38, rough=0.80, pbr_set=cloth_set, tex_scale=5.8, bump_strength=0.52, sheen=0.22)
    mat_inner = make_woven_mat("ClothInner", pal["cloth_inner"], weave_strength=0.12, ao_strength=0.26, scale=220.0, rough=0.46, pbr_set="", bump_strength=0.14, sheen=0.45)
    mat_trim = make_woven_mat("ClothTrim", pal["cloth_trim"], weave_strength=0.22, ao_strength=0.38, rough=0.64, pbr_set=trim_set, tex_scale=6.8, bump_strength=0.50, sheen=0.28)
    mat_sash = make_woven_mat("ClothSash", pal["sash"], weave_strength=0.22, ao_strength=0.40, rough=0.44, pbr_set=sash_set, tex_scale=6.0, bump_strength=0.38, sheen=0.50)
    mat_leather = make_woven_mat("BeltLeather", pal.get("leather", pal["boot"]), weave_strength=0.20, ao_strength=0.36, rough=0.46, pbr_set="brown_leather", tex_scale=6.5, bump_strength=0.55)
    mat_bracer = make_woven_mat("BracerLeather", pal["bracer"], weave_strength=0.19, ao_strength=0.36, rough=0.52, pbr_set="fabric_leather_02", tex_scale=6.5, bump_strength=0.52)
    mat_pants = make_woven_mat("ClothPants", pal["pants"], weave_strength=0.21, ao_strength=0.38, rough=0.78, pbr_set=pants_set, tex_scale=6.2, bump_strength=0.45)
    mat_boot = make_woven_mat("ClothBoots", pal["boot"], weave_strength=0.18, ao_strength=0.34, rough=0.52, pbr_set="brown_leather", tex_scale=6.2, bump_strength=0.48)
    mat_metal = make_woven_mat("BronzeMetal", pal["metal"], weave_strength=0.14, ao_strength=0.28, rough=0.24, pbr_set="bronze_rust", tex_scale=7.0, bump_strength=0.32, metallic=0.88)
    mat_accent = make_woven_mat("HipAccent", pal["accent"], weave_strength=0.10, ao_strength=0.26, rough=0.22, pbr_set="crepe_satin", tex_scale=5.0, bump_strength=0.12, sheen=0.35)

    depsgraph = bpy.context.evaluated_depsgraph_get()
    bvh_src = BVHTree.FromObject(weight_src, depsgraph)

    def snap_to_surface(pt, offset=0.015):
        loc, nrm, _idx, _dist = bvh_src.find_nearest(pt)
        if loc is None:
            return pt
        if nrm.length_squared < 1e-6:
            nrm = mathutils.Vector((0.0, -1.0, 0.0))
        return loc + nrm.normalized() * offset

    # 1) Body-fitted Upper Tunic + Sleeves shell duplicated from WeightSource (zero sawtooth neck cutouts!)
    upper_obj = bpy.data.objects.new("HanfuUpper", weight_src.data.copy())
    bpy.context.collection.objects.link(upper_obj)
    bm = bmesh.new()
    bm.from_mesh(upper_obj.data)
    sleeve_mode = cfg["sleeve_style"]
    max_arm_x = 0.415 if sleeve_mode == "rolled" else (0.555 if cfg["gender"] == "female" else 0.680)

    del_faces = []
    for f in bm.faces:
        c = f.calc_center_median()
        in_torso = (0.92 <= c.z <= 1.522 and abs(c.x) < 0.25)
        in_arm = (1.30 <= c.z <= 1.54 and 0.14 <= abs(c.x) <= max_arm_x)
        if not (in_torso or in_arm):
            del_faces.append(f)
    bmesh.ops.delete(bm, geom=del_faces, context="FACES")
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.015)
    inner_seam_edges = [
        e for e in bm.edges
        if e.is_boundary and all(0.98 < v.co.z < 1.35 and abs(v.co.x) < 0.14 for v in e.verts)
    ]
    if inner_seam_edges:
        bmesh.ops.holes_fill(bm, edges=inner_seam_edges, sides=16)

    # Pre-smooth ruffles & mannequin arm deltoid creases before extruding cloth
    smooth_passes = 6
    for _ in range(smooth_passes):
        bmesh.ops.smooth_vert(bm, verts=list(bm.verts), factor=0.36, use_axis_x=True, use_axis_y=True, use_axis_z=True)

    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    for v in bm.verts:
        co = v.co.copy()
        n = v.normal.normalized() if v.normal.length_squared > 1e-6 else mathutils.Vector((0.0, 0.0, 1.0))
        off = 0.019
        if abs(co.x) < 0.21 and 0.92 <= co.z <= 1.38:
            # Grounded tailored martial robe drape right down to waist z=0.92 (no wasp-waist pinch!)
            waist_blend = max(0.0, min(1.0, (1.36 - co.z) / 0.36))
            fold = math.sin(co.z * 26.0 + co.x * 16.0) * 0.0038
            off += 0.026 * waist_blend + fold * (0.4 + 0.6 * waist_blend)
            if cfg["gender"] == "male":
                v.co.x *= 1.0 + 0.16 * waist_blend
                v.co.y *= 1.0 + 0.08 * waist_blend
        if abs(co.x) > 0.21 and 1.30 <= co.z <= 1.50:
            arm_t = min(1.0, (abs(co.x) - 0.21) / max(0.18, max_arm_x - 0.21))
            drape = 0.038 if sleeve_mode in ("flowing_cuff",) else (0.024 if sleeve_mode in ("bracer", "cuffed") else 0.012)
            if n.z < 0.15:
                v.co.z -= drape * arm_t * (0.4 + 0.6 * max(0.0, -n.z))
            if cfg["gender"] == "male":
                # Streamline overly spherical mannequin biceps into realistic tailored cloth sleeves
                v.co.y = 0.024 + (co.y - 0.024) * 0.70
                if 0.20 < abs(co.x) < 0.46 and co.z > 1.44:
                    v.co.z -= 0.016 * arm_t
            off = 0.008 + 0.004 * arm_t
        if co.y < -0.015 and co.z > 1.415 and abs(co.x) < 0.080:
            tuck = min(1.0, (co.z - 1.415) / 0.085) * (1.0 - abs(co.x) / 0.080)
            off = max(0.004, off - 0.015 * tuck)
            v.co.z -= 0.014 * tuck
        v.co += n * off
    bmesh.ops.smooth_vert(bm, verts=list(bm.verts), factor=0.22, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.to_mesh(upper_obj.data)
    bm.free()

    # Rolled sleeve cuffs for brawler snapped directly around actual arm median Y/Z (zero gap!)
    if sleeve_mode == "rolled":
        bm_rc = bmesh.new()
        for sx in (-1.0, 1.0):
            arm_pts = [
                v.co for v in weight_src.data.vertices
                if 0.37 <= sx * v.co.x <= 0.44 and v.co.z > 1.25
            ]
            arm_cy = sum(p.y for p in arm_pts) / len(arm_pts) if arm_pts else 0.025
            arm_cz = sum(p.z for p in arm_pts) / len(arm_pts) if arm_pts else 1.435
            rings = []
            for frac, rad_m in [(0.0, 0.018), (0.35, 0.024), (0.7, 0.022), (1.0, 0.014)]:
                xx = sx * (0.375 + 0.065 * frac)
                row = []
                for si in range(18):
                    a = (si / 18) * math.tau
                    pt = snap_to_surface(mathutils.Vector((xx, arm_cy + math.cos(a) * 0.065, arm_cz + math.sin(a) * 0.065)), offset=rad_m)
                    row.append(bm_rc.verts.new(pt))
                rings.append(row)
            for ri in range(len(rings) - 1):
                for si in range(18):
                    s2 = (si + 1) % 18
                    bm_rc.faces.new((rings[ri][si], rings[ri][s2], rings[ri + 1][s2], rings[ri + 1][si])).smooth = True
        bmesh.ops.recalc_face_normals(bm_rc, faces=list(bm_rc.faces))
        rc_obj = new_bmesh_obj("RolledSleeveCuffs", bm_rc, mat_inner)
        bm_rc.free()
        sol_rc = rc_obj.modifiers.new("SolidRolled", "SOLIDIFY")
        sol_rc.thickness = 0.008
        sol_rc.offset = 1.0
        bpy.context.view_layer.objects.active = rc_obj
        bpy.ops.object.modifier_apply(modifier="SolidRolled")
        rc_obj.data.materials.clear()
        rc_obj.data.materials.append(mat_main)
        rc_obj.data.materials.append(mat_inner)
        rc_obj.data.materials.append(mat_trim)
        for p in rc_obj.data.polygons:
            p.material_index = 1
        bpy.ops.object.select_all(action="DESELECT")
        rc_obj.select_set(True)
        upper_obj.select_set(True)
        bpy.context.view_layer.objects.active = upper_obj
        bpy.ops.object.join()

    upper_obj.data.materials.clear()
    upper_obj.data.materials.append(mat_main)
    upper_obj.data.materials.append(mat_inner)
    upper_obj.data.materials.append(mat_trim)
    for p in upper_obj.data.polygons:
        c = p.center
        if sleeve_mode == "rolled" and abs(c.x) > 0.375:
            p.material_index = 1
        elif c.z < 0.99:
            p.material_index = 2
        else:
            p.material_index = 0
        p.use_smooth = True

    # Solidify male coat cuffs cleanly; omit on female Sintel shell so Sintel inner sleeve edges never poke out
    for mod in list(upper_obj.modifiers):
        if mod.type == "ARMATURE":
            upper_obj.modifiers.remove(mod)
    if cfg["gender"] == "male":
        sol_up = upper_obj.modifiers.new("SolidUpper", "SOLIDIFY")
        sol_up.thickness = 0.006
        sol_up.offset = -1.0
        sol_up.use_rim = True
        bpy.context.view_layer.objects.active = upper_obj
        bpy.ops.object.modifier_apply(modifier="SolidUpper")

    # Measure widened waist bounding ellipse of HanfuUpper BEFORE joining so belts/sashes wrap cleanly with ZERO arm-snapping spikes!
    waist_pts = [
        v.co for v in upper_obj.data.vertices
        if 0.92 <= v.co.z <= 1.06 and abs(v.co.x) < 0.21
    ]
    w_rx = max((abs(p.x) for p in waist_pts), default=0.155)
    w_yf = min((p.y for p in waist_pts), default=-0.125)
    w_yb = max((p.y for p in waist_pts), default=+0.115)
    w_cy = (w_yf + w_yb) * 0.5
    w_ry = max(0.095, (w_yb - w_yf) * 0.5)

    # Build BVH against outer HanfuUpper surface BEFORE joining so lapels/baldric project cleanly ON TOP via outside-in ray_cast!
    bpy.context.view_layer.update()
    dg_up = bpy.context.evaluated_depsgraph_get()
    bvh_robe = BVHTree.FromObject(upper_obj, dg_up)

    def _outer_robe_hit(pt):
        # Use strictly horizontal radial ray at pt.z so rays above collarbone NEVER dive through the neck hole into lower chest!
        ctr = mathutils.Vector((0.0, 0.01, pt.z))
        out_dir = pt - ctr
        if out_dir.length_squared < 1e-6:
            out_dir = mathutils.Vector((0.0, -1.0, 0.0))
        else:
            out_dir = out_dir.normalized()
        ray_orig = pt + out_dir * 0.22
        loc, nrm, _idx, _dist = bvh_robe.ray_cast(ray_orig, -out_dir, 0.34)
        if loc is None or (loc - pt).length > 0.055:
            loc, nrm, _idx, _dist = bvh_robe.find_nearest(pt)
        if loc is None or (loc - pt).length > 0.055:
            loc, nrm, _idx, _dist = bvh_src.find_nearest(pt)
        if loc is None:
            return pt, out_dir
        if (loc - pt).length > 0.060:
            loc = pt
        if nrm.length_squared < 1e-6:
            nrm = out_dir
        elif nrm.dot(out_dir) < 0.0:
            nrm = -nrm
        return loc, nrm.normalized()

    def snap_to_robe(pt, offset=0.008):
        loc, nrm = _outer_robe_hit(pt)
        return loc + nrm * offset

    transfer_weights_and_join(body, arm, weight_src, upper_obj, smooth_repeat=2)

    # 2) Explicit 3D Cross-Collar Right-Lapel (交领右衽) + Back Collar Rim smoothly spline-wrapped onto outer HanfuUpper!
    def _resample_catmull(pts_in, subdiv=4):
        if len(pts_in) < 2:
            return list(pts_in)
        ext = [pts_in[0] * 2.0 - pts_in[1]] + list(pts_in) + [pts_in[-1] * 2.0 - pts_in[-2]]
        out_pts = []
        for i in range(1, len(ext) - 2):
            p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
            steps = subdiv if i < len(ext) - 3 else subdiv + 1
            for k in range(steps):
                t = k / float(subdiv)
                t2, t3 = t * t, t * t * t
                q = 0.5 * (
                    (2.0 * p1)
                    + (-p0 + p2) * t
                    + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                    + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
                )
                out_pts.append(q)
        return out_pts

    def build_lapel_ribbon(pts_3d, half_w, offset_out, thickness, mat):
        pts_smooth = _resample_catmull(pts_3d, subdiv=4)
        bm_l = bmesh.new()
        n = len(pts_smooth)
        grid = []
        widths = (-1.0, -0.5, 0.0, 0.5, 1.0)
        for i, p in enumerate(pts_smooth):
            if i == 0:
                tang = (pts_smooth[1] - pts_smooth[0]).normalized()
            elif i == n - 1:
                tang = (pts_smooth[-1] - pts_smooth[-2]).normalized()
            else:
                tang = (pts_smooth[i + 1] - pts_smooth[i - 1]).normalized()
            loc, nrm = _outer_robe_hit(p)
            cross = tang.cross(nrm)
            side = cross.normalized() if cross.length_squared > 1e-6 else mathutils.Vector((1.0, 0.0, 0.0))
            center = loc + nrm * offset_out
            row = []
            for s in widths:
                sp = snap_to_robe(center + side * (s * half_w), offset=offset_out)
                row.append(bm_l.verts.new(sp))
            grid.append(row)
        for i in range(n - 1):
            for j in range(len(widths) - 1):
                f = bm_l.faces.new((grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]))
                f.smooth = True
        bmesh.ops.recalc_face_normals(bm_l, faces=list(bm_l.faces))
        obj_l = new_bmesh_obj("HanfuLapel", bm_l, mat)
        bm_l.free()
        sol = obj_l.modifiers.new("SolidifyLapel", "SOLIDIFY")
        sol.thickness = thickness
        sol.offset = 1.0
        sol.use_rim = True
        bpy.context.view_layer.objects.active = obj_l
        bpy.ops.object.modifier_apply(modifier="SolidifyLapel")
        transfer_weights_and_join(body, arm, weight_src, obj_l, smooth_repeat=1)

    # Full inner throat-ring silk collar lining so collarbone seam is completely enclosed
    inner_ring_pts = [
        mathutils.Vector((-0.056, -0.048, 1.498)),
        mathutils.Vector((-0.060, +0.025, 1.506)),
        mathutils.Vector((+0.000, +0.082, 1.512)),
        mathutils.Vector((+0.060, +0.025, 1.506)),
        mathutils.Vector((+0.056, -0.048, 1.498)),
    ]
    build_lapel_ribbon(inner_ring_pts, half_w=0.020, offset_out=0.008, thickness=0.005, mat=mat_inner)

    # Crossed crisp inner silk collar (交领中衣) terminating cleanly underneath outer diag_outer_pts (never protruding onto lower ribs!)
    inner_right_pts = [
        mathutils.Vector((+0.056, -0.048, 1.496)),
        mathutils.Vector((+0.032, -0.094, 1.430)),
        mathutils.Vector((-0.008, -0.124, 1.368)),
    ]
    build_lapel_ribbon(inner_right_pts, half_w=0.024, offset_out=0.009, thickness=0.005, mat=mat_inner)

    inner_pts = [
        mathutils.Vector((-0.056, -0.048, 1.496)),
        mathutils.Vector((-0.032, -0.094, 1.430)),
        mathutils.Vector((+0.012, -0.124, 1.368)),
    ]
    build_lapel_ribbon(inner_pts, half_w=0.022, offset_out=0.012, thickness=0.005, mat=mat_inner)

    under_outer_pts = [
        mathutils.Vector((-0.068, -0.056, 1.498)),
        mathutils.Vector((-0.048, -0.106, 1.415)),
        mathutils.Vector((-0.006, -0.130, 1.330)),
        mathutils.Vector((+0.036, -0.124, 1.240)),
    ]
    build_lapel_ribbon(under_outer_pts, half_w=0.024, offset_out=0.015, thickness=0.006, mat=mat_trim)

    outer_pts = [
        mathutils.Vector((+0.068, -0.056, 1.499)),
        mathutils.Vector((+0.068, +0.035, 1.512)),
        mathutils.Vector((+0.000, +0.086, 1.514)),
        mathutils.Vector((-0.068, +0.035, 1.512)),
        mathutils.Vector((-0.068, -0.056, 1.499)),
    ]
    build_lapel_ribbon(outer_pts, half_w=0.026, offset_out=0.018, thickness=0.006, mat=mat_trim)

    diag_outer_pts = [
        mathutils.Vector((+0.068, -0.056, 1.498)),
        mathutils.Vector((+0.054, -0.105, 1.410)),
        mathutils.Vector((+0.020, -0.130, 1.315)),
        mathutils.Vector((-0.022, -0.132, 1.215)),
        mathutils.Vector((-0.068, -0.122, 1.115)),
        mathutils.Vector((-0.100, -0.105, 1.035)),
    ]
    build_lapel_ribbon(diag_outer_pts, half_w=0.028, offset_out=0.019, thickness=0.007, mat=mat_trim)

    # Cross-chest leather sword baldric strap + bronze chest clasp anchoring back scabbard!
    if cfg.get("baldric", False):
        baldric_pts = [
            mathutils.Vector((-0.090, +0.105, 1.490)),
            mathutils.Vector((-0.095, -0.055, 1.475)),
            mathutils.Vector((-0.055, -0.125, 1.380)),
            mathutils.Vector((+0.005, -0.135, 1.265)),
            mathutils.Vector((+0.072, -0.122, 1.135)),
            mathutils.Vector((+0.132, -0.085, 1.025)),
            mathutils.Vector((+0.138, +0.065, 1.040)),
            mathutils.Vector((+0.030, +0.118, 1.195)),
            mathutils.Vector((-0.065, +0.112, 1.385)),
            mathutils.Vector((-0.090, +0.105, 1.490)),
        ]
        build_lapel_ribbon(baldric_pts, half_w=0.016, offset_out=0.026, thickness=0.006, mat=mat_leather)
        bm_bc_m = bmesh.new()
        bp = snap_to_robe(mathutils.Vector((-0.025, -0.130, 1.325)), offset=0.032)
        bmesh.ops.create_cube(bm_bc_m, size=1.0)
        for v in bm_bc_m.verts:
            v.co.x *= 0.038
            v.co.y *= 0.012
            v.co.z *= 0.028
            v.co = mathutils.Matrix.Translation(bp) @ mathutils.Matrix.Rotation(math.radians(-32), 4, "Y") @ v.co
        bc_m_obj = new_bmesh_obj("BaldricClasp", bm_bc_m, mat_metal)
        bm_bc_m.free()
        transfer_weights_and_join(body, arm, weight_src, bc_m_obj, smooth_repeat=0)

    # 3) Fitted Trousers & Traditional Leather Martial Boots (on Male base.glb)
    if cfg["gender"] == "male":
        legs_obj = bpy.data.objects.new("HanfuTrousersBoots", weight_src.data.copy())
        bpy.context.collection.objects.link(legs_obj)
        bm = bmesh.new()
        bm.from_mesh(legs_obj.data)
        keep_l = []
        for f in bm.faces:
            c = f.calc_center_median()
            if c.z < 0.99:
                keep_l.append(f)
        keep_set = set(keep_l)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f not in keep_set], context="FACES")
        bm.normal_update()
        for v in bm.verts:
            n = v.normal.normalized() if v.normal.length_squared > 1e-6 else mathutils.Vector((0.0, 0.0, 1.0))
            if v.co.z > 0.30:
                v.co += n * 0.013
            else:
                v.co += n * 0.008
        bm.to_mesh(legs_obj.data)
        bm.free()

        legs_obj.data.materials.clear()
        legs_obj.data.materials.append(mat_pants)
        legs_obj.data.materials.append(mat_boot)
        for p in legs_obj.data.polygons:
            p.material_index = 1 if p.center.z < 0.285 else 0
            p.use_smooth = True
        transfer_weights_and_join(body, arm, weight_src, legs_obj, smooth_repeat=2)

        bm_bc = bmesh.new()
        for cx in (-0.089, 0.089):
            bc_rings = []
            for bz, off_r in [(0.255, 0.014), (0.290, 0.018), (0.325, 0.015)]:
                row = []
                for si in range(16):
                    a = (si / 16) * math.tau
                    pt = snap_to_surface(mathutils.Vector((cx + math.sin(a) * 0.058, 0.01 + math.cos(a) * 0.058, bz)), offset=off_r)
                    pt.z = bz
                    row.append(bm_bc.verts.new(pt))
                bc_rings.append(row)
            for ri in range(len(bc_rings) - 1):
                for si in range(16):
                    s2 = (si + 1) % 16
                    bm_bc.faces.new((bc_rings[ri][si], bc_rings[ri][s2], bc_rings[ri + 1][s2], bc_rings[ri + 1][si])).smooth = True
        bmesh.ops.recalc_face_normals(bm_bc, faces=list(bm_bc.faces))
        bc_obj = new_bmesh_obj("BootCuffs", bm_bc, mat_boot)
        bm_bc.free()
        sol_bc = bc_obj.modifiers.new("SolidBootCuff", "SOLIDIFY")
        sol_bc.thickness = 0.006
        sol_bc.offset = 1.0
        bpy.context.view_layer.objects.active = bc_obj
        bpy.ops.object.modifier_apply(modifier="SolidBootCuff")
        transfer_weights_and_join(body, arm, weight_src, bc_obj, smooth_repeat=1)

    # 4) Wrist Bracers / Sleeve Cuffs (护腕) anchored to true arm centroid
    if sleeve_mode in ("bracer", "rolled", "cuffed"):
        bm_b = bmesh.new()
        if sleeve_mode == "rolled":
            x0, x1 = (0.44, 0.56)
        elif cfg["gender"] == "female":
            x0, x1 = (0.43, 0.565)
        else:
            x0, x1 = (0.55, 0.715)
        for side_sign in (-1.0, 1.0):
            rings = []
            for frac in (0.0, 0.33, 0.66, 1.0):
                xx = side_sign * (x0 + (x1 - x0) * frac)
                ring_pts = [v.co for v in weight_src.data.vertices if abs(v.co.x - xx) < 0.035 and v.co.z > 1.25]
                cy = sum(p.y for p in ring_pts) / len(ring_pts) if ring_pts else 0.035
                cz = sum(p.z for p in ring_pts) / len(ring_pts) if ring_pts else 1.435
                rx = 0.044 if sleeve_mode == "cuffed" else 0.039 + 0.005 * (1.0 - frac)
                row = []
                for si in range(16):
                    a = (si / 16) * math.tau
                    pt = mathutils.Vector((xx, cy + math.cos(a) * rx, cz + math.sin(a) * rx))
                    if sleeve_mode == "rolled" or (cfg["gender"] == "male" and frac > 0.5):
                        pt = snap_to_surface(pt, offset=0.013)
                    else:
                        pt = snap_to_robe(pt, offset=0.009)
                    pt.x = xx
                    row.append(bm_b.verts.new(pt))
                rings.append(row)
            for ri in range(len(rings) - 1):
                for si in range(16):
                    s2 = (si + 1) % 16
                    f = bm_b.faces.new((rings[ri][si], rings[ri][s2], rings[ri + 1][s2], rings[ri + 1][si]))
                    f.smooth = True
        bmesh.ops.recalc_face_normals(bm_b, faces=list(bm_b.faces))
        br_obj = new_bmesh_obj("WristBracers", bm_b, mat_bracer)
        bm_b.free()
        sol = br_obj.modifiers.new("SolidBracer", "SOLIDIFY")
        sol.thickness = 0.007
        sol.offset = 1.0
        bpy.context.view_layer.objects.active = br_obj
        bpy.ops.object.modifier_apply(modifier="SolidBracer")
        transfer_weights_and_join(body, arm, weight_src, br_obj, smooth_repeat=1)

    # 5) Lower Hanfu Robe Skirt / Pleated Long Skirt (with real pleats & martial side slits!)
    sk_style = cfg["skirt_style"]
    bm_s = bmesh.new()
    segs = 44
    if sk_style == "pleated_long":
        rings_spec = [(1.01, 0.018), (0.86, 0.025), (0.64, 0.040), (0.40, 0.060), (0.16, 0.080)]
        pleat_amp = 0.011
        hem_z = 0.21
    elif sk_style == "short_tunic":
        rings_spec = [(1.00, 0.020), (0.86, 0.028), (0.72, 0.040)]
        pleat_amp = 0.007
        hem_z = 0.76
    elif sk_style == "split_tasset":
        rings_spec = [(1.00, 0.022), (0.84, 0.032), (0.64, 0.050), (0.48, 0.068)]
        pleat_amp = 0.008
        hem_z = 0.53
    else:
        rings_spec = [(1.01, 0.020), (0.85, 0.028), (0.62, 0.046), (0.41, 0.065)]
        pleat_amp = 0.012
        hem_z = 0.46

    s_rings = []
    for rz, extrude_r in rings_spec:
        row = []
        for si in range(segs):
            a = (si / segs) * math.tau
            sample_z = max(0.84, min(1.00, rz))
            ray_dir = mathutils.Vector((math.sin(a), -math.cos(a), 0.0))
            base_pt = mathutils.Vector((0.0, 0.005, sample_z)) + ray_dir * 0.16
            surf_pt = snap_to_surface(base_pt, offset=extrude_r)
            if rz < 0.84:
                t_drop = (0.84 - rz) / 0.68
                surf_pt.x += ray_dir.x * (0.095 * t_drop)
                surf_pt.y += ray_dir.y * (0.075 * t_drop)
                surf_pt.z = rz
            pleat = math.sin(si * math.tau * 22.0 / segs) * pleat_amp * min(1.0, (1.02 - rz) / 0.25)
            surf_pt.x += ray_dir.x * pleat
            surf_pt.y += ray_dir.y * pleat
            row.append(bm_s.verts.new(surf_pt))
        s_rings.append(row)

    for ri in range(len(s_rings) - 1):
        rz_mid = (rings_spec[ri][0] + rings_spec[ri + 1][0]) * 0.5
        for si in range(segs):
            s2 = (si + 1) % segs
            ang_mid = ((si + 0.5) / segs) * math.tau
            if sk_style in ("split_robe", "split_tasset") and rz_mid < 0.82:
                is_side_slit = abs(math.cos(ang_mid)) < 0.16
                is_front_slit = (math.cos(ang_mid) > 0.965) and (rz_mid < 0.72)
                if is_side_slit or is_front_slit:
                    continue
            f = bm_s.faces.new((s_rings[ri][si], s_rings[ri][s2], s_rings[ri + 1][s2], s_rings[ri + 1][si]))
            f.material_index = 1 if rz_mid < hem_z else 0
            f.smooth = True

    bmesh.ops.recalc_face_normals(bm_s, faces=list(bm_s.faces))
    sk_obj = new_bmesh_obj("HanfuLowerRobe", bm_s, mat_main)
    bm_s.free()
    sk_obj.data.materials.append(mat_trim if sk_style != "pleated_long" else mat_inner)
    sol_s = sk_obj.modifiers.new("SolidSkirt", "SOLIDIFY")
    sol_s.thickness = 0.009
    sol_s.offset = 1.0
    sol_s.use_rim = True
    bpy.context.view_layer.objects.active = sk_obj
    bpy.ops.object.modifier_apply(modifier="SolidSkirt")
    transfer_weights_and_join(body, arm, weight_src, sk_obj, smooth_repeat=3)

    # 6) Smooth Elliptical Silk Waist Sash + Clean Outer Leather Belt + Bronze Clasp (ZERO hip spikes/Z-fighting!)
    bm_w = bmesh.new()
    w_segs = 40
    w_rings = []
    for rz, dr in [(0.925, 0.008), (0.975, 0.012), (1.025, 0.011), (1.060, 0.007)]:
        row = []
        for si in range(w_segs):
            a = (si / w_segs) * math.tau
            px = math.sin(a) * (w_rx + dr)
            py = w_cy - math.cos(a) * (w_ry + dr)
            row.append(bm_w.verts.new(mathutils.Vector((px, py, rz))))
        w_rings.append(row)
    for ri in range(len(w_rings) - 1):
        for si in range(w_segs):
            s2 = (si + 1) % w_segs
            f = bm_w.faces.new((w_rings[ri][si], w_rings[ri][s2], w_rings[ri + 1][s2], w_rings[ri + 1][si]))
            f.smooth = True

    front_y = w_cy - w_ry
    tail1 = [
        mathutils.Vector((0.04, front_y - 0.014, 0.98)),
        mathutils.Vector((0.05, front_y - 0.042, 0.85)),
        mathutils.Vector((0.06, front_y - 0.062, 0.68)),
    ]
    tail2 = [
        mathutils.Vector((0.075, front_y - 0.014, 0.98)),
        mathutils.Vector((0.095, front_y - 0.040, 0.85)),
        mathutils.Vector((0.11, front_y - 0.056, 0.72)),
    ]
    make_tube_along_pts(bm_w, tail1, [(0.018, 0.004), (0.021, 0.004), (0.023, 0.003)], segs=8, mat_idx=0)
    make_tube_along_pts(bm_w, tail2, [(0.017, 0.004), (0.020, 0.004), (0.021, 0.003)], segs=8, mat_idx=0)

    bmesh.ops.recalc_face_normals(bm_w, faces=list(bm_w.faces))
    w_obj = new_bmesh_obj("WaistSash", bm_w, mat_sash)
    bm_w.free()
    sol_w = w_obj.modifiers.new("SolidSash", "SOLIDIFY")
    sol_w.thickness = 0.005
    sol_w.offset = 1.0
    bpy.context.view_layer.objects.active = w_obj
    bpy.ops.object.modifier_apply(modifier="SolidSash")
    transfer_weights_and_join(body, arm, weight_src, w_obj, smooth_repeat=1)

    # Outer fitted leather waist belt (+11mm cleanly outside silk sash -> zero Z-fighting!)
    bm_lb = bmesh.new()
    lb_rings = []
    for rz, dr in [(0.962, 0.023), (1.002, 0.023)]:
        row = []
        for si in range(w_segs):
            a = (si / w_segs) * math.tau
            px = math.sin(a) * (w_rx + dr)
            py = w_cy - math.cos(a) * (w_ry + dr)
            row.append(bm_lb.verts.new(mathutils.Vector((px, py, rz))))
        lb_rings.append(row)
    for si in range(w_segs):
        s2 = (si + 1) % w_segs
        bm_lb.faces.new((lb_rings[0][si], lb_rings[0][s2], lb_rings[1][s2], lb_rings[1][si])).smooth = True
    bmesh.ops.recalc_face_normals(bm_lb, faces=list(bm_lb.faces))
    lb_obj = new_bmesh_obj("LeatherBelt", bm_lb, mat_leather)
    bm_lb.free()
    sol_lb = lb_obj.modifiers.new("SolidLBelt", "SOLIDIFY")
    sol_lb.thickness = 0.006
    sol_lb.offset = 1.0
    bpy.context.view_layer.objects.active = lb_obj
    bpy.ops.object.modifier_apply(modifier="SolidLBelt")
    transfer_weights_and_join(body, arm, weight_src, lb_obj, smooth_repeat=1)

    bm_bk = bmesh.new()
    bkp = mathutils.Vector((0.0, front_y - 0.028, 0.982))
    bmesh.ops.create_cube(bm_bk, size=1.0)
    for v in bm_bk.verts:
        v.co.x *= 0.056
        v.co.y *= 0.016
        v.co.z *= 0.044
        v.co += bkp
    bk_obj = new_bmesh_obj("WaistMetalClasp", bm_bk, mat_metal)
    bm_bk.free()
    transfer_weights_and_join(body, arm, weight_src, bk_obj, smooth_repeat=0)

    hp = cfg["hip_prop"]
    if hp == "jade":
        bm_j = bmesh.new()
        jp = mathutils.Vector((-w_rx * 0.58, front_y - 0.022, 0.875))
        bmesh.ops.create_cone(bm_j, cap_ends=True, cap_tris=False, segments=24, radius1=0.032, radius2=0.032, depth=0.010,
                              matrix=mathutils.Matrix.Translation(jp) @ mathutils.Matrix.Rotation(math.pi * 0.5, 4, "X"))
        make_tube_along_pts(bm_j, [jp + mathutils.Vector((0.0, 0.0, 0.028)), mathutils.Vector((jp.x, front_y - 0.024, 0.985))],
                            [(0.004, 0.004), (0.004, 0.004)], segs=6)
        j_obj = new_bmesh_obj("HipJade", bm_j, mat_accent)
        bm_j.free()
        transfer_weights_and_join(body, arm, weight_src, j_obj, smooth_repeat=0)
    elif hp == "pouch":
        bm_p = bmesh.new()
        pp = mathutils.Vector((w_rx + 0.018, w_cy - 0.045, 0.89))
        bmesh.ops.create_icosphere(bm_p, subdivisions=2, radius=0.045)
        for v in bm_p.verts:
            v.co.x *= 0.72
            v.co.z *= 1.25
            v.co += pp
        p_obj = new_bmesh_obj("HipPouch", bm_p, mat_leather)
        bm_p.free()
        transfer_weights_and_join(body, arm, weight_src, p_obj, smooth_repeat=0)
    elif hp == "buckle":
        bm_k = bmesh.new()
        kp = mathutils.Vector((0.0, front_y - 0.028, 0.985))
        bmesh.ops.create_cube(bm_k, size=1.0)
        for v in bm_k.verts:
            v.co.x *= 0.082
            v.co.y *= 0.020
            v.co.z *= 0.060
            v.co += kp
        k_obj = new_bmesh_obj("BeltBuckle", bm_k, mat_metal)
        bm_k.free()
        transfer_weights_and_join(body, arm, weight_src, k_obj, smooth_repeat=0)

    # 7a) Open-front Back & Shoulder Cape/Mantle (护肩披风，只绕肩背，不横跨胸前领口！)
    if cfg.get("mantle", False):
        bm_mn = bmesh.new()
        mn_segs = 30
        mn_rings = []
        a_start = math.radians(52.0)
        a_end = math.radians(308.0)
        for ri, (frac_r, r_xy, dz_off, dr_off) in enumerate([(0.0, 0.088, 0.016, 0.014), (0.52, 0.142, -0.018, 0.015), (1.0, 0.188, -0.050, 0.014)]):
            row = []
            for si in range(mn_segs):
                u = si / float(mn_segs - 1)
                a = a_start + (a_end - a_start) * u
                taper = math.sin(u * math.pi) ** 0.35
                ray = mathutils.Vector((math.sin(a) * 1.10, -math.cos(a) * 0.72, 0.0))
                eff_r = 0.082 + (r_xy - 0.082) * taper
                base_pt = mathutils.Vector((0.0, 0.022, 1.495 + dz_off)) + ray * eff_r
                pt = snap_to_robe(base_pt, offset=dr_off)
                row.append(bm_mn.verts.new(pt))
            mn_rings.append(row)
        for ri in range(len(mn_rings) - 1):
            for si in range(mn_segs - 1):
                f = bm_mn.faces.new((mn_rings[ri][si], mn_rings[ri][si + 1], mn_rings[ri + 1][si + 1], mn_rings[ri + 1][si]))
                f.material_index = 1 if ri == len(mn_rings) - 2 else 0
                f.smooth = True
        bmesh.ops.recalc_face_normals(bm_mn, faces=list(bm_mn.faces))
        mn_obj = new_bmesh_obj("ShoulderMantle", bm_mn, mat_trim)
        mn_obj.data.materials.append(mat_sash)
        bm_mn.free()
        sol_mn = mn_obj.modifiers.new("SolidMantle", "SOLIDIFY")
        sol_mn.thickness = 0.007
        sol_mn.offset = 1.0
        bpy.context.view_layer.objects.active = mn_obj
        bpy.ops.object.modifier_apply(modifier="SolidMantle")
        transfer_weights_and_join(body, arm, weight_src, mn_obj, smooth_repeat=2)

    # 7) Leather/Bronze Shoulder Pauldrons (Li Heng) hugging top deltoid cleanly without armpit collision
    if cfg.get("shoulders", False):
        bm_sh = bmesh.new()
        for side_s in (-1.0, 1.0):
            pts_grid = []
            for ri, x_frac in enumerate([0.135, 0.195, 0.255, 0.305]):
                row = []
                for si, a in enumerate([math.radians(a_deg) for a_deg in (-38, -10, 20, 50, 80, 105)]):
                    px = side_s * x_frac
                    py = 0.040 - math.cos(a) * 0.095
                    pz = 1.472 + math.sin(a) * 0.052 - ri * 0.012
                    pt = snap_to_robe(mathutils.Vector((px, py, pz)), offset=0.016 + ri * 0.003)
                    row.append(bm_sh.verts.new(pt))
                pts_grid.append(row)
            for ri in range(len(pts_grid) - 1):
                for si in range(len(pts_grid[0]) - 1):
                    f = bm_sh.faces.new((pts_grid[ri][si], pts_grid[ri][si + 1], pts_grid[ri + 1][si + 1], pts_grid[ri + 1][si]))
                    f.material_index = 1 if (ri == len(pts_grid) - 2 or si in (0, len(pts_grid[0]) - 2)) else 0
                    f.smooth = True
        bmesh.ops.recalc_face_normals(bm_sh, faces=list(bm_sh.faces))
        sh_obj = new_bmesh_obj("ShoulderPauldrons", bm_sh, mat_bracer)
        sh_obj.data.materials.append(mat_metal)
        bm_sh.free()
        sol_sh = sh_obj.modifiers.new("SolidPauldron", "SOLIDIFY")
        sol_sh.thickness = 0.012
        sol_sh.offset = 1.0
        bpy.context.view_layer.objects.active = sh_obj
        bpy.ops.object.modifier_apply(modifier="SolidPauldron")
        transfer_weights_and_join(body, arm, weight_src, sh_obj, smooth_repeat=1)


# ------------------------------------------------------------------
# Sculpted Mature Jianghu Hairstyles, Caps, Headbands & Beards
# ------------------------------------------------------------------

def build_jianghu_hair_and_beard(arm, body, cfg, brow_mat):
    pal = cfg["palette"]
    mat_hair = make_woven_mat("JianghuHair", pal["hair"], weave_strength=0.10, ao_strength=0.34, scale=320.0, rough=0.36, bump_strength=0.18)
    mat_cap = make_woven_mat("JianghuHeadgear", pal.get("cap", pal["sash"]), weave_strength=0.16, ao_strength=0.36, rough=0.72, pbr_set="fabric_pattern_05", tex_scale=4.2, bump_strength=0.36)
    mat_crown = make_woven_mat("HairCrownMetal", pal["metal"], weave_strength=0.12, ao_strength=0.28, rough=0.25, pbr_set="bronze_rust", tex_scale=6.0, bump_strength=0.30, metallic=0.88)
    mat_jade = make_woven_mat("CrownJade", pal["accent"], weave_strength=0.08, ao_strength=0.24, rough=0.20, pbr_set="crepe_satin", tex_scale=4.5, bump_strength=0.10, sheen=0.35)

    # 1) Sculpted mature eyebrows hugging brow ridge cleanly
    skull_zs = [v.co.z for v in body.data.vertices if v.co.z > 1.54 and abs(v.co.x) < 0.12]
    skull_crown_z = max(skull_zs) if skull_zs else 1.77
    brow_z = skull_crown_z - 0.118

    bm_skull = bmesh.new()
    bm_skull.from_mesh(body.data)
    bmesh.ops.delete(bm_skull, geom=[f for f in bm_skull.faces if f.calc_center_median().z < 1.54 or abs(f.calc_center_median().x) > 0.12], context="FACES")
    skull_tmp = new_bmesh_obj("SkullTmp", bm_skull, mat_hair)
    bm_skull.free()
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    bvh_skull = BVHTree.FromObject(skull_tmp, dg)
    bpy.data.objects.remove(skull_tmp, do_unlink=True)

    def hug_skull(pt, offset=0.007):
        loc, nrm, _i, _d = bvh_skull.find_nearest(pt)
        if loc is None or nrm.length_squared < 1e-6:
            return pt
        return loc + nrm.normalized() * offset

    bm_br = bmesh.new()
    for sx in (-1.0, 1.0):
        brow_pts = [
            hug_skull(mathutils.Vector((sx * 0.015, -0.095, brow_z)), 0.003),
            hug_skull(mathutils.Vector((sx * 0.034, -0.092, brow_z + 0.004)), 0.003),
            hug_skull(mathutils.Vector((sx * 0.053, -0.082, brow_z + 0.001)), 0.003),
        ]
        make_tube_along_pts(bm_br, brow_pts, [(0.0038, 0.0024), (0.0042, 0.0024), (0.0020, 0.0014)], segs=7)
    br_obj = new_bmesh_obj("Eyebrows3D", bm_br, brow_mat)
    bm_br.free()
    add_fixed_head_weights_and_join(body, br_obj, "head")

    # 2) Sculpted seamless hairline scalp + tapered longitudinal combed locks (no blocky hairline teeth!)
    bm_h = bmesh.new()
    hs = cfg["hair_style"]
    center_h = mathutils.Vector((0.0, 0.010, skull_crown_z - 0.125))
    rings_u = 16
    segs_v = 64
    forehead_z = skull_crown_z - 0.054
    nape_z = 1.565
    h_grid = []
    for ui in range(rings_u):
        frac_u = ui / (rings_u - 1)
        row = []
        for vi in range(segs_v):
            phi = (vi / segs_v) * math.tau
            front_w = max(0.0, math.cos(phi))
            temple_w = abs(math.sin(phi))
            # Natural smooth widow's-peak & combed temple curve
            part_notch = 0.005 * math.exp(-((abs(phi) if phi < math.pi else math.tau - phi) / 0.26) ** 2)
            base_z = nape_z + (forehead_z - nape_z) * (front_w ** 0.72) - 0.016 * temple_w + part_notch
            if hs == "female_bun" and front_w > 0.60:
                base_z -= 0.014 * (1.0 - min(1.0, abs(math.sin(phi)) * 2.4))
            z_cur = base_z + (skull_crown_z - base_z) * math.sin(frac_u * math.pi * 0.5)
            r_xy = 0.12 * (1.0 - frac_u * 0.92)
            rim_blend = min(1.0, ui / 2.2)
            strand_ripple = math.sin(vi * math.tau * 24.0 / segs_v) * 0.0012 * rim_blend * (1.0 - frac_u * 0.65)
            hair_off = 0.0012 + (0.0055 + 0.002 * (1.0 - frac_u)) * rim_blend + strand_ripple
            dir_v = mathutils.Vector((math.sin(phi) * r_xy, -math.cos(phi) * r_xy, z_cur - center_h.z))
            pt = hug_skull(center_h + dir_v, offset=hair_off)
            row.append(bm_h.verts.new(pt))
        h_grid.append(row)
    for ui in range(rings_u - 1):
        for vi in range(segs_v):
            v2 = (vi + 1) % segs_v
            f = bm_h.faces.new((h_grid[ui][vi], h_grid[ui][v2], h_grid[ui + 1][v2], h_grid[ui + 1][vi]))
            f.smooth = True

    crown_top = hug_skull(mathutils.Vector((0.0, 0.024, skull_crown_z)), 0.008)
    # 24 sculpted tapered hair ribbons starting flush beneath hairline (zero protruding steps!)
    for si in range(24):
        phi = (si / 24.0) * math.tau
        front_w = max(0.0, math.cos(phi))
        temple_w = abs(math.sin(phi))
        start_z = nape_z + (forehead_z - nape_z) * (front_w ** 0.72) - 0.016 * temple_w + 0.008
        r0 = 0.112
        p_start = hug_skull(center_h + mathutils.Vector((math.sin(phi) * r0, -math.cos(phi) * r0, start_z - center_h.z)), offset=0.0020)
        r_mid = 0.068
        z_mid = start_z + (skull_crown_z - start_z) * 0.60
        p_mid = hug_skull(center_h + mathutils.Vector((math.sin(phi) * r_mid, -math.cos(phi) * r_mid, z_mid - center_h.z)), offset=0.0082)
        p_end = crown_top + mathutils.Vector((math.sin(phi) * 0.004, -math.cos(phi) * 0.004, 0.006))
        make_tube_along_pts(bm_h, [p_start, p_mid, p_end], [(0.009, 0.0010), (0.015, 0.0036), (0.009, 0.0030)], segs=6)

    # Sculpted fine temple wisps (鬓角细发) neatly hugging temples/ears without blocking forehead or cheeks
    for sx in (-1.0, 1.0):
        lock_pts = [
            hug_skull(mathutils.Vector((sx * 0.072, -0.018, forehead_z - 0.010)), 0.005),
            hug_skull(mathutils.Vector((sx * 0.076, -0.010, brow_z - 0.018)), 0.005),
            hug_skull(mathutils.Vector((sx * 0.072, -0.002, brow_z - 0.058)), 0.003),
        ]
        make_tube_along_pts(bm_h, lock_pts, [(0.0065, 0.0028), (0.0055, 0.0025), (0.0015, 0.0012)], segs=7)
        if hs in ("topknot_pin", "female_bun", "scholar_band"):
            wisp_pts = [
                hug_skull(mathutils.Vector((sx * 0.068, -0.032, forehead_z - 0.006)), 0.004),
                hug_skull(mathutils.Vector((sx * 0.072, -0.024, brow_z - 0.010)), 0.004),
                hug_skull(mathutils.Vector((sx * 0.073, -0.016, brow_z - 0.044)), 0.003),
                hug_skull(mathutils.Vector((sx * 0.070, -0.010, brow_z - 0.080)), 0.002),
            ]
            make_tube_along_pts(bm_h, wisp_pts, [(0.0032, 0.0018), (0.0028, 0.0015), (0.0018, 0.0011), (0.0009, 0.0007)], segs=7)

    if hs in ("topknot_pin", "browband_topknot", "scholar_band"):
        knot_c = crown_top + mathutils.Vector((0.0, 0.010, 0.026))
        bmesh.ops.create_icosphere(bm_h, subdivisions=2, radius=0.028,
                                   matrix=mathutils.Matrix.Translation(knot_c) @ mathutils.Matrix.Diagonal((1.02, 1.05, 1.10, 1.0)))
        if hs == "topknot_pin":
            for dx, z_end, rad0 in [
                (-0.040, 1.44, 0.016), (-0.026, 1.41, 0.020), (-0.012, 1.38, 0.022),
                (0.0, 1.37, 0.024),
                (+0.012, 1.38, 0.022), (+0.026, 1.41, 0.020), (+0.040, 1.44, 0.016),
            ]:
                tail_pts = [
                    hug_skull(mathutils.Vector((dx * 0.85, 0.095, 1.60)), 0.010),
                    mathutils.Vector((dx * 1.15, 0.092, 1.52)),
                    mathutils.Vector((dx * 1.32, 0.090, z_end)),
                ]
                make_tube_along_pts(bm_h, tail_pts, [(rad0, 0.008), (rad0 * 0.85, 0.007), (0.006, 0.003)], segs=8)

    elif hs == "female_bun":
        bun_c = hug_skull(mathutils.Vector((0.0, 0.085, skull_crown_z - 0.068)), 0.024)
        bmesh.ops.create_icosphere(bm_h, subdivisions=2, radius=0.042,
                                   matrix=mathutils.Matrix.Translation(bun_c) @ mathutils.Matrix.Diagonal((1.08, 0.88, 1.02, 1.0)))
        for dx in (-0.042, -0.016, +0.016, +0.042):
            t_pts = [
                hug_skull(mathutils.Vector((dx, 0.095, 1.63)), 0.013),
                mathutils.Vector((dx * 1.14, 0.092, 1.52)),
                mathutils.Vector((dx * 1.24, 0.086, 1.40)),
            ]
            make_tube_along_pts(bm_h, t_pts, [(0.022, 0.010), (0.019, 0.008), (0.008, 0.004)], segs=8)

    bmesh.ops.recalc_face_normals(bm_h, faces=list(bm_h.faces))
    hair_obj = new_bmesh_obj("HairMesh", bm_h, mat_hair)
    bm_h.free()
    add_fixed_head_weights_and_join(body, hair_obj, "head")

    if hs == "topknot_pin":
        # Sculpted fluted bronze Hair Crown (束发冠) + Jade/Bronze Hairpin seated cleanly on scalp
        bm_cr = bmesh.new()
        pin_c = crown_top + mathutils.Vector((0.0, 0.010, 0.012))
        c_segs = 16
        c_rings = []
        for rz_off, rad_c in [(-0.012, 0.036), (+0.006, 0.032), (+0.022, 0.036)]:
            row = []
            for si in range(c_segs):
                a = (si / c_segs) * math.tau
                flute = 0.0018 if (si % 2 == 0) else -0.0008
                row.append(bm_cr.verts.new(pin_c + mathutils.Vector((math.cos(a) * (rad_c + flute), math.sin(a) * (rad_c + flute), rz_off))))
            c_rings.append(row)
        for ri in range(len(c_rings) - 1):
            for si in range(c_segs):
                s2 = (si + 1) % c_segs
                bm_cr.faces.new((c_rings[ri][si], c_rings[ri][s2], c_rings[ri + 1][s2], c_rings[ri + 1][si])).smooth = True
        bmesh.ops.recalc_face_normals(bm_cr, faces=list(bm_cr.faces))
        cr_obj = new_bmesh_obj("HairCrown", bm_cr, mat_crown)
        bm_cr.free()
        sol_cr = cr_obj.modifiers.new("SolidCrown", "SOLIDIFY")
        sol_cr.thickness = 0.004
        sol_cr.offset = 1.0
        sol_cr.use_rim = True
        bpy.context.view_layer.objects.active = cr_obj
        bpy.ops.object.modifier_apply(modifier="SolidCrown")
        add_fixed_head_weights_and_join(body, cr_obj, "head")

        bm_pin = bmesh.new()
        make_tube_along_pts(bm_pin, [pin_c + mathutils.Vector((-0.072, 0, -0.004)), pin_c + mathutils.Vector((0.072, 0, 0.008))],
                            [(0.0045, 0.0045), (0.0026, 0.0026)], segs=8)
        bmesh.ops.create_icosphere(bm_pin, subdivisions=1, radius=0.0068,
                                   matrix=mathutils.Matrix.Translation(pin_c + mathutils.Vector((-0.073, 0, -0.004))))
        p_obj = new_bmesh_obj("HairPin", bm_pin, mat_jade)
        bm_pin.free()
        add_fixed_head_weights_and_join(body, p_obj, "head")

    elif hs == "female_bun":
        bm_cr = bmesh.new()
        pin_c = hug_skull(mathutils.Vector((0.0, 0.085, skull_crown_z - 0.068)), 0.024)
        bmesh.ops.create_cone(bm_cr, cap_ends=False, segments=16, radius1=0.036, radius2=0.030, depth=0.018,
                              matrix=mathutils.Matrix.Translation(pin_c) @ mathutils.Matrix.Rotation(math.radians(55), 4, "X"))
        cr_obj = new_bmesh_obj("FemaleHairCrown", bm_cr, mat_crown)
        bm_cr.free()
        sol_cr = cr_obj.modifiers.new("SolidFCrown", "SOLIDIFY")
        sol_cr.thickness = 0.0035
        sol_cr.offset = 1.0
        bpy.context.view_layer.objects.active = cr_obj
        bpy.ops.object.modifier_apply(modifier="SolidFCrown")
        add_fixed_head_weights_and_join(body, cr_obj, "head")

        bm_pin = bmesh.new()
        make_tube_along_pts(bm_pin, [pin_c + mathutils.Vector((-0.082, 0, 0.012)), pin_c + mathutils.Vector((0.082, 0, -0.012))],
                            [(0.0038, 0.0038), (0.0030, 0.0030)], segs=8)
        p_obj = new_bmesh_obj("JadePin", bm_pin, mat_jade)
        bm_pin.free()
        add_fixed_head_weights_and_join(body, p_obj, "head")

    elif hs == "browband_topknot":
        bm_b = bmesh.new()
        band_segs = 32
        row0, row1 = [], []
        for si in range(band_segs):
            a = (si / band_segs) * math.tau
            ray = mathutils.Vector((math.sin(a), -math.cos(a), 0.0))
            p0 = hug_skull(mathutils.Vector((0.0, 0.005, brow_z + 0.016)) + ray * 0.12, offset=0.010)
            p1 = hug_skull(mathutils.Vector((0.0, 0.005, brow_z + 0.048)) + ray * 0.12, offset=0.011)
            row0.append(bm_b.verts.new(p0))
            row1.append(bm_b.verts.new(p1))
        for si in range(band_segs):
            s2 = (si + 1) % band_segs
            bm_b.faces.new((row0[si], row0[s2], row1[s2], row1[si])).smooth = True
        make_tube_along_pts(bm_b, [hug_skull(mathutils.Vector((0.01, 0.11, brow_z + 0.01)), 0.014), mathutils.Vector((0.03, 0.13, 1.54))],
                            [(0.012, 0.005), (0.009, 0.004)], segs=7)
        b_obj = new_bmesh_obj("MartialBrowband", bm_b, mat_cap)
        bm_b.free()
        add_fixed_head_weights_and_join(body, b_obj, "head")

    elif hs == "scholar_band":
        bm_r = bmesh.new()
        kc = crown_top + mathutils.Vector((0.0, 0.010, 0.014))
        bmesh.ops.create_cone(bm_r, cap_ends=False, segments=16, radius1=0.034, radius2=0.031, depth=0.024,
                              matrix=mathutils.Matrix.Translation(kc))
        r_obj = new_bmesh_obj("ScholarCrown", bm_r, mat_crown)
        bm_r.free()
        add_fixed_head_weights_and_join(body, r_obj, "head")
        bm_rb = bmesh.new()
        make_tube_along_pts(bm_rb, [kc + mathutils.Vector((0.018, 0.022, 0.0)), kc + mathutils.Vector((0.035, 0.070, -0.095))],
                            [(0.010, 0.004), (0.012, 0.003)], segs=7)
        rb_obj = new_bmesh_obj("ScholarRibbon", bm_rb, mat_cap)
        bm_rb.free()
        add_fixed_head_weights_and_join(body, rb_obj, "head")

    elif hs == "merchant_cap":
        bm_c = bmesh.new()
        cap_segs = 32
        cz0 = brow_z + 0.018
        cap_rings = [
            (cz0, 0.014, 1.00),
            (cz0 + 0.028, 0.017, 1.00),
            (cz0 + 0.062, 0.019, 0.88),
            (cz0 + 0.088, 0.016, 0.62),
            (cz0 + 0.100, 0.010, 0.25),
        ]
        c_grid = []
        for cz, off, xy_sc in cap_rings:
            row = []
            for si in range(cap_segs):
                a = (si / cap_segs) * math.tau
                ray = mathutils.Vector((math.sin(a), -math.cos(a), 0.0))
                base_ring_pt = mathutils.Vector((0.0, 0.010, min(skull_crown_z - 0.005, cz))) + ray * (0.115 * xy_sc)
                pt = hug_skull(base_ring_pt, offset=off)
                if cz > skull_crown_z - 0.005:
                    pt.z = cz
                    pt.x *= xy_sc
                    pt.y = 0.012 + (pt.y - 0.012) * xy_sc
                row.append(bm_c.verts.new(pt))
            c_grid.append(row)
        for ri in range(len(c_grid) - 1):
            for si in range(cap_segs):
                s2 = (si + 1) % cap_segs
                bm_c.faces.new((c_grid[ri][si], c_grid[ri][s2], c_grid[ri + 1][s2], c_grid[ri + 1][si])).smooth = True
        bm_c.faces.new(c_grid[-1]).smooth = True
        bmesh.ops.create_icosphere(bm_c, subdivisions=1, radius=0.011, matrix=mathutils.Matrix.Translation((0.0, 0.012, cz0 + 0.106)))
        bmesh.ops.recalc_face_normals(bm_c, faces=list(bm_c.faces))
        c_obj = new_bmesh_obj("MerchantCap", bm_c, mat_cap)
        bm_c.free()
        add_fixed_head_weights_and_join(body, c_obj, "head")

        # Decorative jade front brow clasp on merchant cap
        bm_mj = bmesh.new()
        mp_j = hug_skull(mathutils.Vector((0.0, -0.095, cz0 + 0.016)), offset=0.020)
        bmesh.ops.create_icosphere(bm_mj, subdivisions=1, radius=0.009,
                                   matrix=mathutils.Matrix.Translation(mp_j) @ mathutils.Matrix.Diagonal((1.0, 0.45, 1.25, 1.0)))
        mj_obj = new_bmesh_obj("MerchantCapJade", bm_mj, mat_jade)
        bm_mj.free()
        add_fixed_head_weights_and_join(body, mj_obj, "head")

    elif hs == "headscarf":
        bm_hs = bmesh.new()
        hs_segs = 28
        hz0 = brow_z + 0.014
        hs_rings = [
            (hz0, 0.011, 1.00),
            (hz0 + 0.036, 0.014, 0.94),
            (hz0 + 0.072, 0.013, 0.72),
            (hz0 + 0.094, 0.008, 0.30),
        ]
        hs_grid = []
        for cz, off, xy_sc in hs_rings:
            row = []
            for si in range(hs_segs):
                a = (si / hs_segs) * math.tau
                ray = mathutils.Vector((math.sin(a), -math.cos(a), 0.0))
                pt = hug_skull(mathutils.Vector((0.0, 0.010, min(skull_crown_z - 0.005, cz))) + ray * (0.115 * xy_sc), offset=off)
                if cz > skull_crown_z - 0.005:
                    pt.z = cz
                    pt.x *= xy_sc
                    pt.y = 0.012 + (pt.y - 0.012) * xy_sc
                row.append(bm_hs.verts.new(pt))
            hs_grid.append(row)
        for ri in range(len(hs_grid) - 1):
            for si in range(hs_segs):
                s2 = (si + 1) % hs_segs
                bm_hs.faces.new((hs_grid[ri][si], hs_grid[ri][s2], hs_grid[ri + 1][s2], hs_grid[ri + 1][si])).smooth = True
        bm_hs.faces.new(hs_grid[-1]).smooth = True
        bmesh.ops.create_icosphere(bm_hs, subdivisions=1, radius=0.019, matrix=mathutils.Matrix.Translation((0.084, 0.055, hz0 + 0.022)))
        make_tube_along_pts(bm_hs, [mathutils.Vector((0.088, 0.060, hz0 + 0.018)), mathutils.Vector((0.100, 0.078, hz0 - 0.08))],
                            [(0.012, 0.004), (0.009, 0.004)], segs=6)
        bmesh.ops.recalc_face_normals(bm_hs, faces=list(bm_hs.faces))
        hs_obj = new_bmesh_obj("BrawlerHeadscarf", bm_hs, mat_cap)
        bm_hs.free()
        add_fixed_head_weights_and_join(body, hs_obj, "head")

    # 3) Sculpted Mustaches & Mature Beards (hug chin & lip landmarks)
    bs = cfg["beard_style"]
    if bs != "none":
        bm_bd = bmesh.new()
        lip_z = brow_z - 0.064
        chin_z_l = lip_z - 0.042
        for sx in (-1.0, 1.0):
            m_pts = [
                hug_skull(mathutils.Vector((sx * 0.004, -0.095, lip_z + 0.002)), 0.004),
                hug_skull(mathutils.Vector((sx * 0.020, -0.092, lip_z)), 0.004),
                hug_skull(mathutils.Vector((sx * 0.032, -0.084, lip_z - 0.014)), 0.004),
            ]
            if bs in ("goatee", "full_short"):
                m_pts.append(hug_skull(mathutils.Vector((sx * 0.030, -0.080, lip_z - 0.032)), 0.004))
            radii = [(0.0055, 0.0038)] * (len(m_pts) - 1) + [(0.0022, 0.0018)]
            make_tube_along_pts(bm_bd, m_pts, radii, segs=7)

        if bs == "goatee":
            for dx, r0 in [(0.0, 0.015), (-0.012, 0.010), (0.012, 0.010)]:
                g_pts = [
                    hug_skull(mathutils.Vector((dx, -0.084, chin_z_l + 0.015)), 0.005),
                    hug_skull(mathutils.Vector((dx * 0.9, -0.082, chin_z_l - 0.012)), 0.006),
                    mathutils.Vector((dx * 0.45, -0.076, chin_z_l - 0.045)),
                ]
                make_tube_along_pts(bm_bd, g_pts, [(r0, 0.007), (r0 * 0.85, 0.006), (0.0035, 0.0025)], segs=7)
        elif bs == "full_short":
            for dx in (-0.038, -0.022, -0.007, 0.007, 0.022, 0.038):
                y_jaw = -0.055 if abs(dx) > 0.032 else -0.080
                j_pts = [
                    hug_skull(mathutils.Vector((dx, y_jaw, chin_z_l + 0.026)), 0.006),
                    hug_skull(mathutils.Vector((dx * 0.92, y_jaw - 0.006, chin_z_l - 0.004)), 0.006),
                    mathutils.Vector((dx * 0.55, -0.070, chin_z_l - 0.036)),
                ]
                make_tube_along_pts(bm_bd, j_pts, [(0.013, 0.007), (0.014, 0.007), (0.005, 0.0035)], segs=7)

        bmesh.ops.recalc_face_normals(bm_bd, faces=list(bm_bd.faces))
        bd_obj = new_bmesh_obj("FacialBeard", bm_bd, mat_hair)
        bm_bd.free()
        add_fixed_head_weights_and_join(body, bd_obj, "head")


# ------------------------------------------------------------------
# Single-Surface Cycles Diffuse Bake + Weapon Rigging + Mocap Clips
# ------------------------------------------------------------------

def _configure_cycles_gpu(scene):
    scene.render.engine = "CYCLES"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "CUDA"
        prefs.get_devices()
        has_cuda = any(d.type == "CUDA" for d in prefs.devices)
        if has_cuda:
            for d in prefs.devices:
                d.use = (d.type == "CUDA")
            scene.cycles.device = "GPU"
            return
    except Exception:
        pass
    scene.cycles.device = "CPU"


def bake_single_material(obj, img_name, size=256):
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    for uv in list(obj.data.uv_layers):
        uv.active = True
    bake_uv = obj.data.uv_layers.new(name="BakeUV")
    obj.data.uv_layers.active = bake_uv
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(85.0), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")

    img = bpy.data.images.new(img_name, width=size, height=size, alpha=False)
    img.colorspace_settings.name = "sRGB"
    img.pixels.foreach_set([0.42, 0.37, 0.34, 1.0] * (size * size))

    for mat in obj.data.materials:
        if not mat:
            continue
        mat.use_nodes = True
        nodes = mat.node_tree.nodes
        for n in nodes:
            n.select = False
        tex_n = nodes.new("ShaderNodeTexImage")
        tex_n.image = img
        tex_n.select = True
        nodes.active = tex_n

    scene = bpy.context.scene
    _configure_cycles_gpu(scene)
    scene.cycles.samples = 8
    scene.cycles.bake_type = "DIFFUSE"
    scene.render.bake.use_pass_direct = False
    scene.render.bake.use_pass_indirect = False
    scene.render.bake.use_pass_color = True
    scene.render.bake.margin = 10
    scene.render.bake.margin_type = "EXTEND"
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.bake(type="DIFFUSE")

    for uv in list(obj.data.uv_layers):
        if uv.name != "BakeUV":
            obj.data.uv_layers.remove(uv)
    obj.data.uv_layers["BakeUV"].name = "UVMap"
    obj.data.uv_layers["UVMap"].active = True
    obj.data.uv_layers["UVMap"].active_render = True

    final_mat = bpy.data.materials.new(img_name + "_Mat")
    final_mat.use_nodes = True
    nt = final_mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.45
    tx = nt.nodes.new("ShaderNodeTexImage")
    tx.image = img
    nt.links.new(tx.outputs["Color"], bsdf.inputs["Base Color"])
    obj.data.materials.clear()
    obj.data.materials.append(final_mat)
    img.pack()


def bake_pbr_single_material(obj, img_name, size=2048, nrm_size=1024, orm_size=1024):
    """CUDA Cycles multi-map bake: 2K Albedo + 1K Tangent Normal + 1K ORM (R=AO, G=Roughness, B=Metallic)."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    for uv in list(obj.data.uv_layers):
        uv.active = True
    bake_uv = obj.data.uv_layers.new(name="BakeUV")
    obj.data.uv_layers.active = bake_uv
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(82.0), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")

    alb_img = bpy.data.images.new(img_name + "_Alb", width=size, height=size, alpha=False)
    alb_img.colorspace_settings.name = "sRGB"
    alb_img.pixels.foreach_set([0.38, 0.34, 0.31, 1.0] * (size * size))

    nrm_img = bpy.data.images.new(img_name + "_Nrm", width=nrm_size, height=nrm_size, alpha=False)
    nrm_img.colorspace_settings.name = "Non-Color"
    nrm_img.pixels.foreach_set([0.5, 0.5, 1.0, 1.0] * (nrm_size * nrm_size))

    ao_img = bpy.data.images.new(img_name + "_AO", width=orm_size, height=orm_size, alpha=False)
    ao_img.colorspace_settings.name = "Non-Color"
    ao_img.pixels.foreach_set([1.0, 1.0, 1.0, 1.0] * (orm_size * orm_size))

    rgh_img = bpy.data.images.new(img_name + "_Rgh", width=orm_size, height=orm_size, alpha=False)
    rgh_img.colorspace_settings.name = "Non-Color"
    rgh_img.pixels.foreach_set([0.72, 0.72, 0.72, 1.0] * (orm_size * orm_size))

    met_img = bpy.data.images.new(img_name + "_Met", width=orm_size, height=orm_size, alpha=False)
    met_img.colorspace_settings.name = "Non-Color"
    met_img.pixels.foreach_set([0.0, 0.0, 0.0, 1.0] * (orm_size * orm_size))

    bake_nodes = []
    saved_metal = []
    for mat in obj.data.materials:
        if not mat:
            continue
        mat.use_nodes = True
        nt = mat.node_tree
        nodes = nt.nodes
        for n in nodes:
            n.select = False
        tex_n = nodes.new("ShaderNodeTexImage")
        tex_n.name = "_BakeTarget"
        tex_n.select = True
        nodes.active = tex_n
        bake_nodes.append((nt, tex_n))
        bsdf = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
        out = next((n for n in nodes if n.type == "OUTPUT_MATERIAL"), None)
        if bsdf and out:
            met_in = bsdf.inputs["Metallic"]
            old_val = float(met_in.default_value)
            old_src = met_in.links[0].from_socket if met_in.links else None
            surf_src = out.inputs["Surface"].links[0].from_socket if out.inputs["Surface"].links else None
            saved_metal.append((nt, bsdf, out, old_val, old_src, surf_src))
            for lk in list(met_in.links):
                nt.links.remove(lk)
            met_in.default_value = 0.0  # Keep metallic objects colored cleanly during DIFFUSE pass

    scene = bpy.context.scene
    _configure_cycles_gpu(scene)
    scene.render.bake.margin = 12
    scene.render.bake.margin_type = "EXTEND"

    def _set_target(im):
        for _nt, tn in bake_nodes:
            tn.image = im
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = obj
        obj.select_set(True)

    # 1) 2K Albedo
    _set_target(alb_img)
    scene.cycles.samples = 8
    scene.render.bake.use_pass_direct = False
    scene.render.bake.use_pass_indirect = False
    scene.render.bake.use_pass_color = True
    bpy.ops.object.bake(type="DIFFUSE")

    # Restore metallic before remaining passes
    for nt, bsdf, _out, old_val, old_src, _surf_src in saved_metal:
        bsdf.inputs["Metallic"].default_value = old_val
        if old_src:
            nt.links.new(old_src, bsdf.inputs["Metallic"])

    # 2) 2K Tangent Normal Map
    _set_target(nrm_img)
    scene.cycles.samples = 4
    scene.render.bake.normal_space = "TANGENT"
    bpy.ops.object.bake(type="NORMAL")

    # 3) 1K Ambient Occlusion + Roughness
    _set_target(ao_img)
    scene.cycles.samples = 16
    bpy.ops.object.bake(type="AO")

    _set_target(rgh_img)
    scene.cycles.samples = 4
    bpy.ops.object.bake(type="ROUGHNESS")

    # 4) 1K Metallic via EMIT pass
    emit_temp = []
    for nt, _bsdf, out, old_val, old_src, surf_src in saved_metal:
        em = nt.nodes.new("ShaderNodeEmission")
        em.inputs["Color"].default_value = (old_val, old_val, old_val, 1.0)
        if old_src:
            comb = nt.nodes.new("ShaderNodeCombineColor")
            nt.links.new(old_src, comb.inputs["Red"])
            nt.links.new(old_src, comb.inputs["Green"])
            nt.links.new(old_src, comb.inputs["Blue"])
            nt.links.new(comb.outputs["Color"], em.inputs["Color"])
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
        emit_temp.append((nt, out, surf_src))
    _set_target(met_img)
    scene.cycles.samples = 2
    bpy.ops.object.bake(type="EMIT")
    for nt, out, surf_src in emit_temp:
        if surf_src:
            nt.links.new(surf_src, out.inputs["Surface"])

    # Pack ORM (R=AO, G=Roughness, B=Metallic)
    n_px = orm_size * orm_size * 4
    ao_arr = np.empty(n_px, dtype=np.float32)
    rgh_arr = np.empty(n_px, dtype=np.float32)
    met_arr = np.empty(n_px, dtype=np.float32)
    ao_img.pixels.foreach_get(ao_arr)
    rgh_img.pixels.foreach_get(rgh_arr)
    met_img.pixels.foreach_get(met_arr)
    orm_arr = np.ones((orm_size * orm_size, 4), dtype=np.float32)
    orm_arr[:, 0] = np.clip(ao_arr[0::4], 0.0, 1.0)
    orm_arr[:, 1] = np.clip(rgh_arr[0::4], 0.14, 0.96)
    orm_arr[:, 2] = np.clip(met_arr[0::4], 0.0, 1.0)

    orm_img = bpy.data.images.new(img_name + "_ORM", width=orm_size, height=orm_size, alpha=False)
    orm_img.colorspace_settings.name = "Non-Color"
    orm_img.pixels.foreach_set(orm_arr.ravel())

    bpy.data.images.remove(ao_img)
    bpy.data.images.remove(rgh_img)
    bpy.data.images.remove(met_img)

    for uv in list(obj.data.uv_layers):
        if uv.name != "BakeUV":
            obj.data.uv_layers.remove(uv)
    obj.data.uv_layers["BakeUV"].name = "UVMap"
    obj.data.uv_layers["UVMap"].active = True
    obj.data.uv_layers["UVMap"].active_render = True

    # Save Albedo as clean high-quality JPG and reload so GLB keeps compact Albedo + lossless Normal/ORM
    alb_tmp = os.path.join(SCRATCH, f"{img_name}_alb_tmp.jpg")
    alb_img.filepath_raw = alb_tmp
    alb_img.file_format = "JPEG"
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 93
    alb_img.save()
    bpy.data.images.remove(alb_img)
    alb_loaded = bpy.data.images.load(alb_tmp)
    alb_loaded.name = img_name + "_Alb"
    alb_loaded.colorspace_settings.name = "sRGB"

    alb_loaded.pack()
    nrm_img.pack()
    orm_img.pack()
    if os.path.isfile(alb_tmp):
        os.remove(alb_tmp)

    final_mat = bpy.data.materials.new(img_name + "_PBR")
    final_mat.use_nodes = True
    nt = final_mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tx_a = nt.nodes.new("ShaderNodeTexImage"); tx_a.image = alb_loaded
    tx_n = nt.nodes.new("ShaderNodeTexImage"); tx_n.image = nrm_img
    tx_o = nt.nodes.new("ShaderNodeTexImage"); tx_o.image = orm_img
    nrm_node = nt.nodes.new("ShaderNodeNormalMap")
    sep_orm = nt.nodes.new("ShaderNodeSeparateColor")

    nt.links.new(tx_a.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tx_n.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(tx_o.outputs["Color"], sep_orm.inputs["Color"])
    nt.links.new(sep_orm.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep_orm.outputs["Blue"], bsdf.inputs["Metallic"])

    gltf_grp = bpy.data.node_groups.get("glTF Material Output")
    if gltf_grp is None:
        gltf_grp = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        gltf_grp.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    gn = nt.nodes.new("ShaderNodeGroup")
    gn.node_tree = gltf_grp
    nt.links.new(sep_orm.outputs["Red"], gn.inputs["Occlusion"])

    obj.data.materials.clear()
    obj.data.materials.append(final_mat)


WEAPON_ORIENT_RULES = {
    "Katana.glb": {"hilt_frac": 0.16, "flip": True},
    "sword_E.glb": {"hilt_frac": 0.15, "flip": True},
    "odache.glb": {"hilt_frac": 0.14, "flip": True},
    "staff_B.glb": {"hilt_frac": 0.36, "flip": True},
    "Club.glb": {"hilt_frac": 0.14, "flip": True},
}


def canonicalize_weapon_mesh(w_obj, w_glb, target_len):
    bpy.ops.object.select_all(action="DESELECT")
    w_obj.select_set(True)
    bpy.context.view_layer.objects.active = w_obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    pts = [v.co.copy() for v in w_obj.data.vertices]
    spans = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
    major_ax = spans.index(max(spans))

    if major_ax == 0:
        rot = mathutils.Matrix.Rotation(math.radians(-90.0), 4, "Y")
        for v in w_obj.data.vertices:
            v.co = rot @ v.co
    elif major_ax == 1:
        rot = mathutils.Matrix.Rotation(math.radians(90.0), 4, "X")
        for v in w_obj.data.vertices:
            v.co = rot @ v.co
    w_obj.data.update()

    rule = WEAPON_ORIENT_RULES.get(os.path.basename(w_glb), {"hilt_frac": 0.16, "flip": True})
    zs = [v.co.z for v in w_obj.data.vertices]
    zmin, zmax = min(zs), max(zs)
    raw_len = max(zmax - zmin, 1e-4)

    if rule.get("flip", True):
        flip_mat = mathutils.Matrix.Rotation(math.pi, 4, "X")
        for v in w_obj.data.vertices:
            v.co = flip_mat @ v.co
        w_obj.data.update()
        zs = [v.co.z for v in w_obj.data.vertices]
        zmin, zmax = min(zs), max(zs)
        hilt_z = zmax - rule["hilt_frac"] * (zmax - zmin)
    else:
        hilt_z = zmin + rule["hilt_frac"] * (zmax - zmin)

    xs = [v.co.x for v in w_obj.data.vertices]
    ys = [v.co.y for v in w_obj.data.vertices]
    near_hilt = [v.co for v in w_obj.data.vertices if abs(v.co.z - hilt_z) < raw_len * 0.08]
    if not near_hilt:
        cx, cy = (min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5
    else:
        cx = sum(p.x for p in near_hilt) / len(near_hilt)
        cy = sum(p.y for p in near_hilt) / len(near_hilt)

    sc = target_len / raw_len
    for v in w_obj.data.vertices:
        v.co.x = (v.co.x - cx) * sc
        v.co.y = (v.co.y - cy) * sc
        v.co.z = (v.co.z - hilt_z) * sc
    w_obj.data.update()


def attach_weapon(armature, body, cfg):
    w_glb = cfg.get("weapon_glb")
    if not w_glb:
        return
    w_path = os.path.join(RAW, w_glb)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=w_path)
    new_objs = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new_objs if o.type == "MESH"]
    for o in new_objs:
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    if not meshes:
        return
    if len(meshes) > 1:
        bpy.ops.object.select_all(action="DESELECT")
        for m in meshes:
            m.select_set(True)
        bpy.context.view_layer.objects.active = meshes[0]
        bpy.ops.object.join()
        w_obj = bpy.context.active_object
    else:
        w_obj = meshes[0]

    w_obj.name = cfg["weapon_name"]
    canonicalize_weapon_mesh(w_obj, w_glb, cfg["weapon_len"])

    if len(w_obj.data.materials) > 1:
        bake_single_material(w_obj, cfg["weapon_name"] + "_Tex", size=256)

    chest_bone = armature.data.bones.get("chest")
    hand_bone = armature.data.bones.get("hand.R")
    chest_head_z = chest_bone.head_local.z if chest_bone else 1.00
    chest_tail_z = chest_bone.tail_local.z if chest_bone else 1.15
    torso_back_pts = [
        v.co.y for v in body.data.vertices
        if (chest_head_z - 0.12) <= v.co.z <= (chest_tail_z + 0.06) and abs(v.co.x) < 0.16
    ]
    back_y = max(torso_back_pts) if torso_back_pts else 0.14

    parent_bone = cfg["weapon_parent"]
    bone = armature.data.bones[parent_bone]
    bone_tail_mat = (
        armature.matrix_world
        @ mathutils.Matrix.Translation(bone.tail_local)
        @ bone.matrix_local.to_3x3().to_4x4()
    )

    if parent_bone == "chest":
        hilt_world = mathutils.Vector((-0.16, back_y + 0.085, min(1.42, chest_tail_z + 0.06)))
        tip_world = mathutils.Vector((+0.20, back_y + 0.090, max(0.45, chest_head_z - 0.56)))
        minus_z = (tip_world - hilt_world).normalized()
        local_z = -minus_z
        back_hint = mathutils.Vector((0.0, 1.0, 0.0))
        local_x = back_hint.cross(local_z).normalized()
        local_y = local_z.cross(local_x).normalized()
        rot_world = mathutils.Matrix((local_x, local_y, local_z)).transposed().to_4x4()
        target_world = mathutils.Matrix.Translation(hilt_world) @ rot_world
    else:
        if hand_bone:
            hilt_world = armature.matrix_world @ hand_bone.head_local.lerp(hand_bone.tail_local, 0.45)
        else:
            hilt_world = mathutils.Vector((-0.55, 0.0, 1.32))
        fwd_down = mathutils.Vector((-0.12, -0.86, -0.49)).normalized()
        local_z = -fwd_down
        up_hint = mathutils.Vector((0.0, 0.0, 1.0))
        local_x = up_hint.cross(local_z).normalized()
        local_y = local_z.cross(local_x).normalized()
        rot_world = mathutils.Matrix((local_x, local_y, local_z)).transposed().to_4x4()
        target_world = mathutils.Matrix.Translation(hilt_world) @ rot_world

    w_obj.parent = armature
    w_obj.parent_type = "BONE"
    w_obj.parent_bone = parent_bone
    w_obj.matrix_parent_inverse = mathutils.Matrix.Identity(4)
    w_obj.matrix_basis = bone_tail_mat.inverted() @ target_world
    bpy.context.view_layer.update()


def rename_action_bones(act, pelvis_scale):
    for fc in act.fcurves:
        dp = fc.data_path
        if 'pose.bones["' in dp:
            old_b = dp.split('"')[1]
            if old_b in BONE_RENAME:
                new_b = BONE_RENAME[old_b]
                fc.data_path = dp.replace(f'pose.bones["{old_b}"]', f'pose.bones["{new_b}"]')
                dp = fc.data_path
        if 'pose.bones["hips"]' in dp and dp.endswith(".location"):
            for kp in fc.keyframe_points:
                kp.co.y *= pelvis_scale
                kp.handle_left.y *= pelvis_scale
                kp.handle_right.y *= pelvis_scale


def build_character(cfg):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    arm, body, weight_src, brow_mat = prepare_base_and_head(cfg)

    build_hanfu_outfit(arm, body, weight_src, cfg)
    build_jianghu_hair_and_beard(arm, body, cfg, brow_mat)

    bpy.data.objects.remove(weight_src, do_unlink=True)
    body.name = "Shenyan"

    if body.data.shape_keys:
        body.shape_key_clear()

    # Keep full crisp facial geometry; bake 2K Albedo + 2K Tangent Normal + 1K ORM (CUDA)
    tex_name = cfg["out"][0].replace(".glb", "") + "_Tex"
    bake_pbr_single_material(body, tex_name, size=2048, orm_size=1024)

    # Normalize rest-pose height to exact target_h & feet at z=0.000
    zs = [v.co.z for v in body.data.vertices]
    min_z, max_z = min(zs), max(zs)
    raw_h = max_z - min_z
    sc = cfg["target_h"] / max(raw_h, 0.01)
    ws = cfg.get("width_scale", (1.0, 1.0, 1.0))

    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    if abs(min_z) > 1e-4:
        for v in body.data.vertices:
            v.co.z -= min_z
        body.data.update()
        bpy.context.view_layer.objects.active = arm
        bpy.ops.object.mode_set(mode="EDIT")
        for b in arm.data.edit_bones:
            b.head.z -= min_z
            b.tail.z -= min_z
        bpy.ops.object.mode_set(mode="OBJECT")

    arm.scale = (sc * ws[0], sc * ws[1], sc)
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

    zs2 = [v.co.z for v in body.data.vertices]
    print(f"BODY {cfg['out'][0]} | polys={len(body.data.polygons)} | mats={len(body.data.materials)} | z=[{min(zs2):.4f}, {max(zs2):.4f}] | sc={sc:.4f}")

    for old_b, new_b in BONE_RENAME.items():
        b = arm.data.bones.get(old_b)
        if b:
            b.name = new_b

    attach_weapon(arm, body, cfg)

    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)

    arm.animation_data_create()
    for clip_name, rel_anim in cfg["anims"].items():
        before_acts = set(bpy.data.actions)
        before_objs = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(RAW, rel_anim))
        for o in list(bpy.data.objects):
            if o not in before_objs:
                bpy.data.objects.remove(o, do_unlink=True)
        new_acts = [a for a in bpy.data.actions if a not in before_acts]
        if not new_acts:
            continue
        act = new_acts[0]
        act.name = clip_name
        rename_action_bones(act, sc)
        track = arm.animation_data.nla_tracks.new()
        track.name = clip_name
        strip = track.strips.new(clip_name, int(act.frame_range[0]), act)
        strip.name = clip_name

    arm.animation_data.action = None
    delete_icosphere()
    bpy.ops.outliner.orphans_purge(do_recursive=True)

    for rel_out in cfg["out"]:
        out_path = os.path.join(OUT_GLB, rel_out)
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        bpy.ops.export_scene.gltf(
            filepath=out_path,
            export_format="GLB",
            export_texcoords=True,
            export_normals=True,
            export_materials="EXPORT",
            export_image_format="AUTO",
            export_image_quality=93,
            export_skins=True,
            export_animations=True,
            export_nla_strips=True,
            export_nla_strips_merged_animation_name="",
            export_apply=False,
        )
        print(f"EXPORTED {out_path} ({os.path.getsize(out_path)//1024} KB)")


def verify_exported_characters():
    """Verify height, mature head ratio, PBR maps, single material, upright idle posture, and weapon clearance."""
    import json
    import struct
    for cfg in CHAR_CONFIGS:
        rel_glb = cfg["out"][-1]
        path = os.path.join(OUT_GLB, rel_glb)
        raw = open(path, "rb").read()
        jlen = struct.unpack("<I", raw[12:16])[0]
        gltf_json = json.loads(raw[20:20 + jlen])
        body_mats = [m for m in gltf_json.get("materials", []) if "Tex" in m.get("name", "") or "PBR" in m.get("name", "")]
        assert body_mats, f"{rel_glb} missing baked PBR material in glTF JSON"
        bm0 = body_mats[0]
        assert "normalTexture" in bm0, f"{rel_glb} missing normalTexture in glTF!"
        assert "occlusionTexture" in bm0, f"{rel_glb} missing occlusionTexture in glTF!"
        assert "metallicRoughnessTexture" in bm0.get("pbrMetallicRoughness", {}), f"{rel_glb} missing ORM metallicRoughnessTexture!"

        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=path)
        arm = [o for o in bpy.data.objects if o.type == "ARMATURE"][0]
        arm.data.pose_position = "REST"
        bpy.context.view_layer.update()

        body = bpy.data.objects.get("Shenyan")
        assert body is not None, f"Missing Shenyan body in {rel_glb}"
        assert len(body.data.materials) == 1, f"{rel_glb} body has {len(body.data.materials)} materials!"

        pts = [body.matrix_world @ v.co for v in body.data.vertices]
        z_min, z_max = min(p.z for p in pts), max(p.z for p in pts)
        total_h = z_max - z_min
        assert abs(z_min) < 0.02, f"{rel_glb} feet not at z=0: {z_min:.4f}"
        assert 1.62 <= total_h <= 1.78, f"{rel_glb} unexpected height: {total_h:.3f}"

        neck_b = arm.data.bones.get("neck")
        head_b = arm.data.bones.get("head")
        chin_z = head_b.head_local.z - 0.012 if head_b else 1.44
        head_h = z_max - chin_z
        head_ratio = total_h / max(head_h, 0.05)

        w_name = cfg["weapon_name"]
        if w_name and cfg["weapon_parent"] == "chest":
            w_obj = bpy.data.objects.get(w_name)
            assert w_obj is not None, f"Missing weapon {w_name} in {rel_glb}"
            wpts = [w_obj.matrix_world @ v.co for v in w_obj.data.vertices]
            wy0 = min(p.y for p in wpts)
            wz0, wz1 = min(p.z for p in wpts), max(p.z for p in wpts)
            assert wy0 > 0.06, f"{rel_glb} {w_name} clipped neck/back! min_y={wy0:.3f}"
            assert wz1 < 1.56, f"{rel_glb} {w_name} too high above shoulder! max_z={wz1:.3f}"
            assert (wz1 - wz0) > 0.48, f"{rel_glb} {w_name} span too small"

        # Check animated POSE idle uprightness (anti-bandit-squat check!)
        act_names = [a.name for a in bpy.data.actions]
        for expected_clip in cfg["anims"].keys():
            assert any(an.startswith(expected_clip) for an in act_names), f"{rel_glb} missing clip {expected_clip}: {act_names}"
        idle_act = next((a for a in bpy.data.actions if a.name.startswith("idle")), None)
        assert idle_act is not None, f"{rel_glb} missing idle action"
        arm.data.pose_position = "POSE"
        arm.animation_data_create()
        arm.animation_data.action = idle_act
        bpy.context.scene.frame_set(10)
        bpy.context.view_layer.update()
        hips_pb = arm.pose.bones.get("hips")
        head_pb = arm.pose.bones.get("head")
        pelvis_z = (arm.matrix_world @ hips_pb.head).z
        head_z = (arm.matrix_world @ head_pb.head).z
        print(f"VERIFY {rel_glb:22s} | h={total_h:.3f}m | neck_z={neck_b.tail_local.z:.3f} | idle_pelvis_z={pelvis_z:.3f} | idle_head_z={head_z:.3f} | head_ratio=1:{head_ratio:.2f} | PBR=Al+Nrm+ORM")
        assert 5.8 <= head_ratio <= 8.5, f"{rel_glb} bad head proportion! head_ratio=1:{head_ratio:.2f}"
        assert pelvis_z >= 0.45 * total_h, f"{rel_glb} idle hunched/squatting! pelvis_z={pelvis_z:.3f}"
        assert head_z >= 0.80 * total_h, f"{rel_glb} idle chin/head too low! head_z={head_z:.3f}"


def render_contact_sheets():
    """Render full-body, group closeup, and Shenyan hero closeup studio PBR renders using CUDA."""
    models = [
        ("opt/shenyan_hero.glb", -2.25),
        ("linzhaowan.glb", -1.35),
        ("gesancheng.glb", -0.45),
        ("liheng.glb", +0.45),
        ("yaoxing_dashou.glb", +1.35),
        ("shenyan_script.glb", +2.25),
    ]
    bpy.ops.wm.read_factory_settings(use_empty=True)

    bpy.ops.mesh.primitive_plane_add(size=18, location=(0, 0, -0.005))
    bpy.data.objects[-1].data.materials.append(make_woven_mat("Floor", (0.28, 0.30, 0.33, 1.0), 0.05, 0.15, rough=0.72))

    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.56, 0.60, 0.66, 1.0)
        bg.inputs["Strength"].default_value = 0.85

    for lname, loc, energy, rot_deg in [
        ("KeySun", (3.0, -4.0, 5.0), 3.2, (48, 0, 28)),
        ("FillLight", (-3.5, -3.5, 2.5), 145.0, (70, 0, -40)),
        ("RimLight", (0.0, 4.0, 3.2), 200.0, (-65, 0, 0)),
    ]:
        ltype = "SUN" if lname == "KeySun" else "AREA"
        bpy.ops.object.light_add(type=ltype, location=loc)
        lo = bpy.context.active_object
        lo.name = lname
        lo.data.energy = energy
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        if ltype == "AREA":
            lo.data.size = 2.5

    for rel_glb, xpos in models:
        before = set(bpy.data.objects)
        before_acts = set(bpy.data.actions)
        bpy.ops.import_scene.gltf(filepath=os.path.join(OUT_GLB, rel_glb))
        imported = [o for o in bpy.data.objects if o not in before]
        new_acts = [a for a in bpy.data.actions if a not in before_acts]
        idle_act = next((a for a in new_acts if a.name.startswith("idle")), None)
        for o in imported:
            if "icosphere" in o.name.lower():
                bpy.data.objects.remove(o, do_unlink=True)
                continue
            if o.type == "ARMATURE":
                o.location.x = xpos
                o.data.pose_position = "POSE"
                if idle_act:
                    o.animation_data_create()
                    o.animation_data.action = idle_act

    bpy.context.scene.frame_set(8)
    bpy.context.view_layer.update()

    scene = bpy.context.scene
    _configure_cycles_gpu(scene)
    scene.cycles.samples = 48
    scene.render.image_settings.file_format = "PNG"
    scene.render.resolution_x = 2200
    scene.render.resolution_y = 900

    bpy.ops.object.camera_add(location=(0.0, -7.8, 0.90), rotation=(math.radians(89.5), 0.0, 0.0))
    cam = bpy.context.active_object
    cam.data.lens = 42
    scene.camera = cam
    scene.render.filepath = os.path.join(SCRATCH, "v2_chars_upright_full.png")
    bpy.ops.render.render(write_still=True)

    scene.render.resolution_x = 1920
    scene.render.resolution_y = 900
    cam.location = (0.0, -5.2, 1.38)
    cam.data.lens = 42
    scene.render.filepath = os.path.join(SCRATCH, "v2_chars_pbr_closeup.png")
    bpy.ops.render.render(write_still=True)

    # Focused portrait/upper-body studio shot on upright Shenyan hero (x = -2.25)
    scene.render.resolution_x = 1100
    scene.render.resolution_y = 1350
    cam.location = (-2.05, -2.55, 1.18)
    direction = mathutils.Vector((-2.25, 0.0, 1.05)) - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = 50
    scene.render.filepath = os.path.join(SCRATCH, "v2_shenyan_closeup.png")
    bpy.ops.render.render(write_still=True)
    print("RENDERED CONTACT SHEETS")


def main():
    if not os.environ.get("VERIFY_ONLY"):
        for cfg in CHAR_CONFIGS:
            build_character(cfg)
    verify_exported_characters()
    render_contact_sheets()
    print("ALL_JIANGHU_CHARACTERS_BUILT_AND_VERIFIED")


if __name__ == "__main__":
    main()
