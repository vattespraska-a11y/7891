# -*- coding: utf-8 -*-
"""
《山河剑行》 UE 5.9 自动化场景构建与资产导入脚本 (ue5_build_world.py)

运行方式 (Headless):
  UnrealEditor-Cmd.exe "<path>/ShanheMMO.uproject" ^
    -ExecutePythonScript="<path>/Scripts/ue5_build_world.py" ^
    -unattended -nop4 -nosplash -NullRHI

也可在 UE 5.9 编辑器运行中通过 UE MCP (@runreal/unreal-mcp) 直接执行本脚本。
幂等设计: 重复执行可增量导入 ArtSource 中新增的 Blender FBX/GLB 资产并重建
/Game/Shanhe/Maps/L_QingxiVillage。
"""

import os
import math
import unreal


PROJECT_DIR = os.path.normpath(unreal.Paths.project_dir())
ART_SOURCE_DIR = os.path.join(PROJECT_DIR, "ArtSource")
ART_CHARS_DIR = os.path.join(ART_SOURCE_DIR, "Characters")
ART_ENV_DIR = os.path.join(ART_SOURCE_DIR, "Environment")
ART_MODULAR_DIR = os.path.join(ART_SOURCE_DIR, "ModularKit")

GAME_ROOT = "/Game/Shanhe"
GAME_MAPS_DIR = f"{GAME_ROOT}/Maps"
GAME_CHARS_DIR = f"{GAME_ROOT}/Characters"
GAME_ENV_DIR = f"{GAME_ROOT}/Environment"
GAME_MODULAR_DIR = f"{GAME_ROOT}/ModularKit"
GAME_MATS_DIR = f"{GAME_ROOT}/Materials"
MAP_OBJECT_PATH = f"{GAME_MAPS_DIR}/L_QingxiVillage"
MAP_CANGWU_PATH = f"{GAME_MAPS_DIR}/L_CangwuSwordArena"

SUPPORTED_EXTS = (".fbx", ".glb", ".gltf")


def log_info(msg: str) -> None:
    unreal.log(f"[ShanheBuild] {msg}")


def log_warn(msg: str) -> None:
    unreal.log_warning(f"[ShanheBuild] {msg}")


def ensure_game_directories() -> None:
    for d in (GAME_ROOT, GAME_MAPS_DIR, GAME_CHARS_DIR, GAME_ENV_DIR, GAME_MODULAR_DIR, GAME_MATS_DIR):
        if not unreal.EditorAssetLibrary.does_directory_exist(d):
            unreal.EditorAssetLibrary.make_directory(d)


def collect_source_files(folder: str):
    if not os.path.isdir(folder):
        return []
    found = []
    for root, _, files in os.walk(folder):
        for fname in sorted(files):
            if fname.lower().endswith(SUPPORTED_EXTS):
                found.append(os.path.join(root, fname))
    return found


def build_fbx_options(is_character: bool) -> unreal.FbxImportUI:
    opts = unreal.FbxImportUI()
    opts.set_editor_property("import_materials", True)
    opts.set_editor_property("import_textures", True)
    opts.set_editor_property("automated_import_should_detect_type", False)

    if is_character:
        opts.set_editor_property("import_as_skeletal", True)
        opts.set_editor_property("import_mesh", True)
        opts.set_editor_property("import_animations", True)
        opts.set_editor_property("mesh_type_to_import", unreal.FBXImportType.FBXIT_SKELETAL_MESH)
        try:
            sk_data = opts.skeletal_mesh_import_data
            sk_data.set_editor_property("update_skeleton_reference_pose", False)
            sk_data.set_editor_property("use_t0_as_ref_pose", True)
            sk_data.set_editor_property("preserve_smoothing_groups", True)
            sk_data.set_editor_property("import_meshes_in_bone_hierarchy", True)
            sk_data.set_editor_property("convert_scene", True)
            sk_data.set_editor_property("force_front_x_axis", False)
        except Exception as exc:
            log_warn(f"Skeletal import sub-option skipped: {exc}")
    else:
        opts.set_editor_property("import_as_skeletal", False)
        opts.set_editor_property("import_mesh", True)
        opts.set_editor_property("import_animations", False)
        opts.set_editor_property("mesh_type_to_import", unreal.FBXImportType.FBXIT_STATIC_MESH)
        try:
            sm_data = opts.static_mesh_import_data
            sm_data.set_editor_property("combine_meshes", True)
            sm_data.set_editor_property("generate_lightmap_u_vs", True)
            sm_data.set_editor_property("auto_generate_collision", True)
            sm_data.set_editor_property("convert_scene", True)
            try:
                sm_data.set_editor_property("build_nanite", True)
            except Exception:
                pass
        except Exception as exc:
            log_warn(f"StaticMesh import sub-option skipped: {exc}")
    return opts


def enable_nanite_on_static_mesh(asset_path: str) -> None:
    asset = unreal.EditorAssetLibrary.load_asset(asset_path)
    if not isinstance(asset, unreal.StaticMesh):
        return
    try:
        nanite_settings = asset.get_editor_property("nanite_settings")
        if nanite_settings is not None:
            nanite_settings.set_editor_property("enabled", True)
            asset.set_editor_property("nanite_settings", nanite_settings)
            try:
                static_mesh_subsys = unreal.get_editor_subsystem(unreal.StaticMeshEditorSubsystem)
                if static_mesh_subsys is not None:
                    static_mesh_subsys.set_nanite_settings(asset, nanite_settings, apply_changes=True)
            except Exception:
                pass
            unreal.EditorAssetLibrary.save_loaded_asset(asset, only_if_is_dirty=False)
            log_info(f"Enabled Nanite on StaticMesh: {asset_path}")
    except Exception as exc:
        log_warn(f"Could not enable Nanite on {asset_path}: {exc}")


def _game_asset_disk_path(game_asset_path: str) -> str:
    rel = game_asset_path.replace("/Game/", "", 1).replace("/", os.sep)
    return os.path.join(PROJECT_DIR, "Content", f"{rel}.uasset")


def import_art_folder(src_folder: str, dest_game_path: str, is_character: bool):
    files = collect_source_files(src_folder)
    if not files:
        log_info(f"No art files in {src_folder} yet (skipped cleanly).")
        return []

    force_reimport = os.environ.get("SHANHE_FORCE_REIMPORT", "0") == "1"
    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()
    tasks = []
    for fpath in files:
        base_name = os.path.splitext(os.path.basename(fpath))[0]
        clean_name = "".join(ch if (ch.isalnum() or ch == "_") else "_" for ch in base_name)
        target_asset = f"{dest_game_path}/{clean_name}"
        asset_exists = unreal.EditorAssetLibrary.does_asset_exist(target_asset)
        needs_reimport = force_reimport or (not asset_exists)
        if asset_exists and not force_reimport:
            disk_uasset = _game_asset_disk_path(target_asset)
            if os.path.isfile(disk_uasset) and os.path.getmtime(fpath) > (os.path.getmtime(disk_uasset) + 1.0):
                needs_reimport = True
                log_info(f"Source FBX is newer than .uasset (re-importing): {target_asset}")
        if not needs_reimport:
            log_info(f"Already up-to-date (skipping): {target_asset}")
            continue
        task = unreal.AssetImportTask()
        task.set_editor_property("filename", fpath)
        task.set_editor_property("destination_path", dest_game_path)
        task.set_editor_property("destination_name", clean_name)
        task.set_editor_property("automated", True)
        task.set_editor_property("replace_existing", True)
        task.set_editor_property("replace_existing_settings", True)
        task.set_editor_property("save", True)
        if fpath.lower().endswith(".fbx"):
            try:
                task.set_editor_property("options", build_fbx_options(is_character))
            except Exception as exc:
                log_warn(f"FBX options fallback for {fpath}: {exc}")
        tasks.append(task)
        log_info(f"Queued import: {fpath} -> {target_asset}")

    if tasks:
        asset_tools.import_asset_tasks(tasks)

    imported = []
    for task in tasks:
        paths = list(task.get_editor_property("imported_object_paths") or [])
        for p in paths:
            imported.append(p)
            if not is_character:
                enable_nanite_on_static_mesh(p)

    # Also discover all assets present in destination folder (covers Interchange multi-asset output)
    existing = unreal.EditorAssetLibrary.list_assets(dest_game_path, recursive=True, include_folder=False)
    for p in existing:
        if p not in imported:
            imported.append(p)
            if not is_character and tasks:
                enable_nanite_on_static_mesh(p)

    log_info(f"Imported/available in {dest_game_path}: {len(imported)} asset(s)")
    return imported


def create_solid_material(mat_name: str, rgb, roughness: float = 0.65, metallic: float = 0.0, emissive_scale: float = 0.0):
    mat_path = f"{GAME_MATS_DIR}/{mat_name}"
    if unreal.EditorAssetLibrary.does_asset_exist(mat_path):
        return unreal.EditorAssetLibrary.load_asset(mat_path)

    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()
    factory = unreal.MaterialFactoryNew()
    mat = asset_tools.create_asset(mat_name, GAME_MATS_DIR, unreal.Material, factory)
    if mat is None:
        return None

    mel = unreal.MaterialEditingLibrary
    col_node = mel.create_material_expression(mat, unreal.MaterialExpressionConstant3Vector, -380, -120)
    col_node.set_editor_property("constant", unreal.LinearColor(rgb[0], rgb[1], rgb[2], 1.0))
    mel.connect_material_property(col_node, "", unreal.MaterialProperty.MP_BASE_COLOR)

    rough_node = mel.create_material_expression(mat, unreal.MaterialExpressionConstant, -380, 60)
    rough_node.set_editor_property("r", float(roughness))
    mel.connect_material_property(rough_node, "", unreal.MaterialProperty.MP_ROUGHNESS)

    if metallic > 0.0:
        met_node = mel.create_material_expression(mat, unreal.MaterialExpressionConstant, -380, 160)
        met_node.set_editor_property("r", float(metallic))
        mel.connect_material_property(met_node, "", unreal.MaterialProperty.MP_METALLIC)

    if emissive_scale > 0.0:
        em_node = mel.create_material_expression(mat, unreal.MaterialExpressionConstant3Vector, -380, 260)
        em_node.set_editor_property(
            "constant",
            unreal.LinearColor(rgb[0] * emissive_scale, rgb[1] * emissive_scale, rgb[2] * emissive_scale, 1.0),
        )
        mel.connect_material_property(em_node, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR)

    try:
        mel.recompile_material(mat)
    except Exception as exc:
        log_info(f"Material graph saved (deferred shader compile under -NullRHI) for {mat_name}: {exc}")
    unreal.EditorAssetLibrary.save_loaded_asset(mat, only_if_is_dirty=False)
    return mat


def _get_level_subsys():
    try:
        sub = unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
        if sub is not None:
            return sub
    except Exception:
        pass
    return None


def _get_actor_subsys():
    try:
        sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
        if sub is not None:
            return sub
    except Exception:
        pass
    return None


def spawn_actor(actor_subsys, actor_class, label: str, loc, rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0), folder: str = ""):
    v_loc = unreal.Vector(float(loc[0]), float(loc[1]), float(loc[2]))
    v_rot = unreal.Rotator(float(rot[0]), float(rot[1]), float(rot[2]))
    if actor_subsys is not None:
        actor = actor_subsys.spawn_actor_from_class(actor_class, v_loc, v_rot)
    else:
        actor = unreal.EditorLevelLibrary.spawn_actor_from_class(actor_class, v_loc, v_rot)
    if actor is None:
        log_warn(f"Failed to spawn {label} ({actor_class})")
        return None
    actor.set_actor_label(label)
    actor.set_actor_scale3d(unreal.Vector(float(scale[0]), float(scale[1]), float(scale[2])))
    if folder:
        try:
            actor.set_folder_path(folder)
        except Exception:
            pass
    return actor


def spawn_static_mesh_actor(actor_subsys, mesh_asset, label: str, loc, rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0), material=None, folder: str = ""):
    actor = spawn_actor(actor_subsys, unreal.StaticMeshActor, label, loc, rot, scale, folder)
    if actor is None:
        return None
    comp = actor.static_mesh_component
    comp.set_static_mesh(mesh_asset)
    if material is not None:
        try:
            comp.set_material(0, material)
        except Exception:
            pass
    return actor


def spawn_skeletal_mesh_actor(actor_subsys, sk_asset, label: str, loc, rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0), folder: str = ""):
    eff_scale = list(scale)
    try:
        full_h = float(sk_asset.get_bounds().box_extent.z) * 2.0
        if full_h > 400.0:
            norm = 172.0 / full_h
            eff_scale = [eff_scale[0] * norm, eff_scale[1] * norm, eff_scale[2] * norm]
    except Exception:
        pass
    actor = spawn_actor(actor_subsys, unreal.SkeletalMeshActor, label, loc, rot, tuple(eff_scale), folder)
    if actor is None:
        return None
    comp = actor.skeletal_mesh_component
    try:
        comp.set_skinned_asset_and_update(sk_asset, True)
    except Exception:
        try:
            comp.set_skeletal_mesh_asset(sk_asset)
        except Exception as exc:
            log_warn(f"Could not assign skeletal mesh to {label}: {exc}")
    return actor


def set_prop_safe(obj, prop_name: str, value) -> None:
    try:
        obj.set_editor_property(prop_name, value)
    except Exception:
        pass


def find_assets_by_class(folder: str, cls):
    if not unreal.EditorAssetLibrary.does_directory_exist(folder):
        return []
    out = []
    for path in unreal.EditorAssetLibrary.list_assets(folder, recursive=True, include_folder=False):
        asset = unreal.EditorAssetLibrary.load_asset(path)
        if asset is not None and isinstance(asset, cls):
            out.append((path, asset))
    return out


def pick_matching(assets_list, keywords):
    for path, asset in assets_list:
        low = path.lower()
        for kw in keywords:
            if kw in low:
                return (path, asset)
    return None


def _clear_level_actors(actor_subsys) -> None:
    protected_classes = {
        "WorldSettings",
        "DefaultPhysicsVolume",
        "WorldDataLayers",
        "WorldPartitionMiniMap",
        "GameNetworkManager",
        "Brush",
    }
    if actor_subsys is not None:
        actors = list(actor_subsys.get_all_level_actors())
    else:
        actors = list(unreal.EditorLevelLibrary.get_all_level_actors())
    removed = 0
    for act in actors:
        if act is None:
            continue
        cls_name = act.get_class().get_name()
        if cls_name in protected_classes:
            continue
        try:
            if actor_subsys is not None:
                actor_subsys.destroy_actor(act)
            else:
                unreal.EditorLevelLibrary.destroy_actor(act)
            removed += 1
        except Exception:
            pass
    if removed > 0:
        log_info(f"Cleared {removed} existing actor(s) for clean idempotent rebuild.")


def build_qingxi_village_level() -> int:
    level_subsys = _get_level_subsys()
    actor_subsys = _get_actor_subsys()

    if unreal.EditorAssetLibrary.does_asset_exist(MAP_OBJECT_PATH):
        if level_subsys is not None:
            ok = level_subsys.load_level(MAP_OBJECT_PATH)
        else:
            ok = unreal.EditorLevelLibrary.load_level(MAP_OBJECT_PATH)
        if not ok:
            raise RuntimeError(f"Failed to load existing UE 5.9 level: {MAP_OBJECT_PATH}")
        _clear_level_actors(actor_subsys)
        log_info(f"Loaded existing level for idempotent rebuild: {MAP_OBJECT_PATH}")
    else:
        if level_subsys is not None:
            ok = level_subsys.new_level(MAP_OBJECT_PATH)
        else:
            ok = unreal.EditorLevelLibrary.new_level(MAP_OBJECT_PATH)
        if not ok:
            raise RuntimeError(f"Failed to create UE 5.9 level: {MAP_OBJECT_PATH}")
        log_info(f"Created fresh level: {MAP_OBJECT_PATH} (subsystem={'LevelEditorSubsystem' if level_subsys else 'EditorLevelLibrary'})")

    spawned_count = 0

    # 1. Wuxia Atmosphere & Lumen Lighting Rig
    sun = spawn_actor(actor_subsys, unreal.DirectionalLight, "Sun_WuxiaWarm", (0, 0, 600), (-36.0, -42.0, 0.0), folder="Lighting")
    if sun:
        spawned_count += 1
        lc = sun.light_component
        set_prop_safe(lc, "mobility", unreal.ComponentMobility.MOVABLE)
        set_prop_safe(lc, "intensity", 9.0)
        set_prop_safe(lc, "light_color", unreal.Color(255, 241, 214, 255))
        set_prop_safe(lc, "atmosphere_sun_light", True)
        set_prop_safe(lc, "cast_shadows", True)
        set_prop_safe(lc, "cast_volumetric_shadow", True)
        set_prop_safe(lc, "use_temperature", True)
        set_prop_safe(lc, "temperature", 5800.0)

    skylight = spawn_actor(actor_subsys, unreal.SkyLight, "SkyLight_RealTimeLumen", (0, 0, 500), folder="Lighting")
    if skylight:
        spawned_count += 1
        slc = skylight.light_component
        set_prop_safe(slc, "mobility", unreal.ComponentMobility.MOVABLE)
        set_prop_safe(slc, "real_time_capture", True)
        set_prop_safe(slc, "intensity", 1.15)

    sky_atmo = spawn_actor(actor_subsys, unreal.SkyAtmosphere, "SkyAtmosphere_Qingxi", (0, 0, 0), folder="Lighting")
    if sky_atmo:
        spawned_count += 1

    vol_cloud = spawn_actor(actor_subsys, unreal.VolumetricCloud, "VolumetricCloud_Mountains", (0, 0, 0), folder="Lighting")
    if vol_cloud:
        spawned_count += 1

    fog = spawn_actor(actor_subsys, unreal.ExponentialHeightFog, "Fog_CeladonMist", (0, 0, 120), folder="Lighting")
    if fog:
        spawned_count += 1
        fc = fog.component
        set_prop_safe(fc, "fog_density", 0.008)
        set_prop_safe(fc, "fog_height_falloff", 0.18)
        set_prop_safe(fc, "fog_inscattering_luminance", unreal.LinearColor(0.46, 0.62, 0.68, 1.0))
        set_prop_safe(fc, "start_distance", 1600.0)
        set_prop_safe(fc, "volumetric_fog", True)

    ppv = spawn_actor(actor_subsys, unreal.PostProcessVolume, "PostProcess_LumenACES", (0, 0, 200), folder="Lighting")
    if ppv:
        spawned_count += 1
        set_prop_safe(ppv, "unbound", True)
        try:
            settings = ppv.get_editor_property("settings")
            set_prop_safe(settings, "override_bloom_intensity", True)
            set_prop_safe(settings, "bloom_intensity", 0.45)
            set_prop_safe(settings, "override_auto_exposure_min_brightness", True)
            set_prop_safe(settings, "auto_exposure_min_brightness", 0.25)
            set_prop_safe(settings, "override_auto_exposure_max_brightness", True)
            set_prop_safe(settings, "auto_exposure_max_brightness", 2.0)
            ppv.set_editor_property("settings", settings)
        except Exception as exc:
            log_warn(f"PostProcess settings partial skip: {exc}")

    # 2. Core Wuxia Materials & Engine Basic Meshes
    mat_grass = create_solid_material("M_Qingxi_Grass", (0.16, 0.26, 0.13), roughness=0.88)
    mat_cobble = create_solid_material("M_Qingxi_Cobblestone", (0.34, 0.35, 0.33), roughness=0.78)
    mat_arena = create_solid_material("M_Qingxi_BossArenaStone", (0.28, 0.25, 0.22), roughness=0.72)
    mat_jade_ring = create_solid_material("M_Qingxi_JadeRune", (0.12, 0.68, 0.58), roughness=0.35, emissive_scale=1.6)
    mat_crimson_pillar = create_solid_material("M_Qingxi_CrimsonWood", (0.48, 0.10, 0.08), roughness=0.52)
    mat_gold = create_solid_material("M_Qingxi_BronzeGold", (0.76, 0.58, 0.22), roughness=0.32, metallic=0.82)

    cube_mesh = unreal.EditorAssetLibrary.load_asset("/Engine/BasicShapes/Cube")
    cyl_mesh = unreal.EditorAssetLibrary.load_asset("/Engine/BasicShapes/Cylinder")
    plane_mesh = unreal.EditorAssetLibrary.load_asset("/Engine/BasicShapes/Plane")

    # 3. Village Terrain, Cobblestone Plaza, Path & Boss Arena Markers (UE5 units = cm; 100cm = 1m)
    if plane_mesh:
        if spawn_static_mesh_actor(actor_subsys, plane_mesh, "Terrain_QingxiValleyFloor", (0, 0, -4), (0, 0, 0), (180.0, 180.0, 1.0), mat_grass, "Terrain"):
            spawned_count += 1

    if cyl_mesh:
        # Central Cobblestone Village Plaza (radius 18m = 1800cm)
        if spawn_static_mesh_actor(actor_subsys, cyl_mesh, "Plaza_CobblestoneCenter", (0, 0, -4.0), (0, 0, 0), (36.0, 36.0, 0.12), mat_cobble, "Terrain"):
            spawned_count += 1
        # Inner Jade Taiji Medallion (radius 4.5m)
        if spawn_static_mesh_actor(actor_subsys, cyl_mesh, "Plaza_CenterMedallion", (0, 0, 0.5), (0, 0, 0), (9.0, 9.0, 0.06), mat_jade_ring, "Terrain"):
            spawned_count += 1
        # East Boss Arena Platform (matches Rust MMO server Boss zone coordinates around x=28m, z=0)
        if spawn_static_mesh_actor(actor_subsys, cyl_mesh, "BossArena_StonePlatform", (2800, 0, -2.0), (0, 0, 0), (26.0, 26.0, 0.16), mat_arena, "BossArena"):
            spawned_count += 1

    if cube_mesh:
        # Stone Causeway connecting Village Plaza to East Boss Arena
        if spawn_static_mesh_actor(actor_subsys, cube_mesh, "Path_EastCauseway", (1400, 0, -3.0), (0, 0, 0), (14.0, 4.2, 0.10), mat_cobble, "Terrain"):
            spawned_count += 1
        # Stone Causeway North to Mountain Gate
        if spawn_static_mesh_actor(actor_subsys, cube_mesh, "Path_NorthGateRoad", (0, 1500, -3.0), (0, 0, 0), (4.2, 16.0, 0.10), mat_cobble, "Terrain"):
            spawned_count += 1

        # 8 Boss Arena Boundary Obelisk Markers
        for idx in range(8):
            angle = (idx / 8.0) * math.tau
            bx = 2800.0 + math.cos(angle) * 1250.0
            by = math.sin(angle) * 1250.0
            yaw = math.degrees(angle)
            if spawn_static_mesh_actor(actor_subsys, cube_mesh, f"BossArena_Obelisk_{idx+1:02d}", (bx, by, 140.0), (0.0, yaw, 0.0), (0.75, 0.75, 2.8), mat_crimson_pillar, "BossArena"):
                spawned_count += 1
            if spawn_static_mesh_actor(actor_subsys, cube_mesh, f"BossArena_Cap_{idx+1:02d}", (bx, by, 295.0), (0.0, yaw, 0.0), (0.95, 0.95, 0.35), mat_gold, "BossArena"):
                spawned_count += 1

    # 4. PlayerStart facing Village Plaza & East Boss Arena
    pstart = spawn_actor(actor_subsys, unreal.PlayerStart, "PlayerStart_QingxiSpawn", (-650.0, 0.0, 110.0), (0.0, 0.0, 0.0), folder="Gameplay")
    if pstart:
        spawned_count += 1

    # 5. Place Imported Blender Environment & Character Assets (if present in /Game/Shanhe/)
    env_meshes = find_assets_by_class(GAME_ENV_DIR, unreal.StaticMesh)
    char_skeletal = find_assets_by_class(GAME_CHARS_DIR, unreal.SkeletalMesh)
    char_static = find_assets_by_class(GAME_CHARS_DIR, unreal.StaticMesh)

    log_info(f"Discovered imported assets -> Env StaticMeshes: {len(env_meshes)}, Char SkeletalMeshes: {len(char_skeletal)}, Char StaticMeshes: {len(char_static)}")

    placed_env_paths = set()

    # Curated Wuxia Village placement slots matching all 12 Blender Environment FBX assets
    env_slots = [
        (["mountain_gate"], [
            ("Wuxia_MountainGate_North", (0.0, 2350.0, 0.0), (0.0, 180.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["village_gate"], [
            ("Wuxia_VillageGate_East", (1350.0, 0.0, 0.0), (0.0, -90.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["wuxia_hall", "hall"], [
            ("Wuxia_MartialHall_West", (-2000.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["bamboo_pavilion", "pavilion"], [
            ("Wuxia_BambooPavilion_NE", (1150.0, 1450.0, 0.0), (0.0, -135.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["waystation"], [
            ("Wuxia_Waystation_South", (0.0, -2050.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["shrine"], [
            ("Wuxia_Shrine_NW", (-1450.0, 1600.0, 0.0), (0.0, -45.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["cottage"], [
            ("Wuxia_Cottage_SW", (-1350.0, -1450.0, 0.0), (0.0, 40.0, 0.0), (1.0, 1.0, 1.0)),
            ("Wuxia_Cottage_SE", (1050.0, -1500.0, 0.0), (0.0, 135.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["adventurer_statue", "statue"], [
            ("Wuxia_HeroStatue_Plaza", (0.0, 480.0, 0.0), (0.0, 180.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["well"], [
            ("Wuxia_VillageWell", (-420.0, -520.0, 0.0), (0.0, 25.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["lantern"], [
            ("Wuxia_Lantern_GateL", (-320.0, 1850.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0)),
            ("Wuxia_Lantern_GateR", (320.0, 1850.0, 0.0), (0.0, 180.0, 0.0), (1.0, 1.0, 1.0)),
            ("Wuxia_Lantern_ArenaL", (1650.0, 320.0, 0.0), (0.0, -90.0, 0.0), (1.0, 1.0, 1.0)),
            ("Wuxia_Lantern_ArenaR", (1650.0, -320.0, 0.0), (0.0, 90.0, 0.0), (1.0, 1.0, 1.0)),
        ]),
        (["pine"], [
            ("Wuxia_Pine_01", (-1750.0, 1950.0, 0.0), (0.0, 15.0, 0.0), (1.15, 1.15, 1.15)),
            ("Wuxia_Pine_02", (1550.0, 2000.0, 0.0), (0.0, 85.0, 0.0), (1.25, 1.25, 1.25)),
            ("Wuxia_Pine_03", (-1900.0, -1800.0, 0.0), (0.0, 160.0, 0.0), (1.10, 1.10, 1.10)),
            ("Wuxia_Pine_04", (3900.0, 1450.0, 0.0), (0.0, 230.0, 0.0), (1.30, 1.30, 1.30)),
        ]),
        (["bamboo_cluster", "bamboo"], [
            ("Wuxia_Bamboo_01", (850.0, 1650.0, 0.0), (0.0, 10.0, 0.0), (1.0, 1.0, 1.0)),
            ("Wuxia_Bamboo_02", (1350.0, 1180.0, 0.0), (0.0, 75.0, 0.0), (1.1, 1.1, 1.1)),
            ("Wuxia_Bamboo_03", (-950.0, -1700.0, 0.0), (0.0, 140.0, 0.0), (1.05, 1.05, 1.05)),
        ]),
    ]

    for keywords, placements in env_slots:
        hit = pick_matching(env_meshes, keywords)
        if hit:
            path, mesh_asset = hit
            placed_env_paths.add(path)
            for lbl, loc, rot, scl in placements:
                if spawn_static_mesh_actor(actor_subsys, mesh_asset, lbl, loc, rot, scl, None, "Environment"):
                    spawned_count += 1

    # Place any additional uncategorized environment StaticMeshes around the outer plaza rim
    extra_idx = 0
    for path, mesh_asset in env_meshes:
        if path in placed_env_paths:
            continue
        ang = math.radians(30.0 + extra_idx * 42.0)
        ex = math.cos(ang) * 1650.0
        ey = math.sin(ang) * 1650.0
        lbl = f"Wuxia_Env_{os.path.basename(path).split('.')[0]}"
        if spawn_static_mesh_actor(actor_subsys, mesh_asset, lbl, (ex, ey, 0.0), (0.0, math.degrees(ang), 0.0), (1.0, 1.0, 1.0), None, "Environment"):
            spawned_count += 1
        extra_idx += 1

    # Place all 5 imported Xianxia Characters (Shenyan, Lin Zhaowan, Li Heng, Ge Sancheng, Yaoxing Dashou Boss)
    char_placements = [
        (["shenyan"], "Hero_Shenyan", (-320.0, -120.0, 0.0), (0.0, 15.0, 0.0)),
        (["linzhaowan", "zhaowan"], "NPC_LinZhaowan", (-180.0, 210.0, 0.0), (0.0, -35.0, 0.0)),
        (["liheng"], "NPC_LiHeng", (-680.0, 380.0, 0.0), (0.0, -55.0, 0.0)),
        (["gesancheng"], "NPC_GeSancheng", (-640.0, -390.0, 0.0), (0.0, 50.0, 0.0)),
        (["yaoxing", "dashou", "boss"], "Boss_YaoxingDashou", (2800.0, 0.0, 0.0), (0.0, 180.0, 0.0)),
    ]
    placed_char_paths = set()
    for keywords, lbl, loc, rot in char_placements:
        hit = pick_matching(char_skeletal, keywords)
        if hit:
            path, sk_asset = hit
            placed_char_paths.add(path)
            if spawn_skeletal_mesh_actor(actor_subsys, sk_asset, lbl, loc, rot, (1.0, 1.0, 1.0), "Characters"):
                spawned_count += 1
            continue
        hit_sm = pick_matching(char_static, keywords)
        if hit_sm:
            path, sm_asset = hit_sm
            placed_char_paths.add(path)
            if spawn_static_mesh_actor(actor_subsys, sm_asset, lbl, loc, rot, (1.0, 1.0, 1.0), None, "Characters"):
                spawned_count += 1

    # Place any remaining imported SkeletalMeshes near the plaza so every imported character is visible
    extra_c = 0
    for path, sk_asset in char_skeletal:
        if path in placed_char_paths:
            continue
        lbl = f"Char_{os.path.basename(path).split('.')[0]}"
        if spawn_skeletal_mesh_actor(actor_subsys, sk_asset, lbl, (-250.0 + extra_c * 240.0, 420.0, 0.0), (0.0, -90.0, 0.0), (1.0, 1.0, 1.0), "Characters"):
            spawned_count += 1
        extra_c += 1

    # 6. Save Level & Dirty Packages
    if level_subsys is not None:
        saved_map = level_subsys.save_current_level()
    else:
        saved_map = unreal.EditorLevelLibrary.save_current_level()
    if not saved_map:
        raise RuntimeError(f"Failed to save level {MAP_OBJECT_PATH}")
    unreal.EditorAssetLibrary.save_directory(GAME_ROOT, only_if_is_dirty=False, recursive=True)
    log_info(f"Saved level {MAP_OBJECT_PATH} successfully ({spawned_count} spawned actors).")
    return spawned_count


def _open_or_create_level(level_subsys, actor_subsys, map_path: str) -> None:
    if unreal.EditorAssetLibrary.does_asset_exist(map_path):
        if level_subsys is not None:
            ok = level_subsys.load_level(map_path)
        else:
            ok = unreal.EditorLevelLibrary.load_level(map_path)
        if not ok:
            raise RuntimeError(f"Failed to load existing UE 5.9 level: {map_path}")
        _clear_level_actors(actor_subsys)
        log_info(f"Loaded existing level for idempotent rebuild: {map_path}")
    else:
        if level_subsys is not None:
            ok = level_subsys.new_level(map_path)
        else:
            ok = unreal.EditorLevelLibrary.new_level(map_path)
        if not ok:
            raise RuntimeError(f"Failed to create UE 5.9 level: {map_path}")
        log_info(f"Created fresh level: {map_path} (subsystem={'LevelEditorSubsystem' if level_subsys else 'EditorLevelLibrary'})")


def build_cangwu_sword_arena_level() -> int:
    """Build Zone 2 World Boss Arena (/Game/Shanhe/Maps/L_CangwuSwordArena) matching zone2_cangwu_arena.jpg."""
    level_subsys = _get_level_subsys()
    actor_subsys = _get_actor_subsys()

    _open_or_create_level(level_subsys, actor_subsys, MAP_CANGWU_PATH)
    spawned_count = 0

    # 1. Golden-Hour + Cool Celadon-Teal Cloud-Sea Atmosphere Rig
    sun = spawn_actor(actor_subsys, unreal.DirectionalLight, "Sun_GoldenHourCangwu", (0, 0, 900), (-18.0, 48.0, 0.0), folder="Lighting")
    if sun:
        spawned_count += 1
        lc = sun.light_component
        set_prop_safe(lc, "mobility", unreal.ComponentMobility.MOVABLE)
        set_prop_safe(lc, "intensity", 11.5)
        set_prop_safe(lc, "light_color", unreal.Color(255, 220, 160, 255))
        set_prop_safe(lc, "atmosphere_sun_light", True)
        set_prop_safe(lc, "cast_shadows", True)
        set_prop_safe(lc, "cast_volumetric_shadow", True)
        set_prop_safe(lc, "use_temperature", True)
        set_prop_safe(lc, "temperature", 4400.0)

    skylight = spawn_actor(actor_subsys, unreal.SkyLight, "SkyLight_CeladonTeal", (0, 0, 750), folder="Lighting")
    if skylight:
        spawned_count += 1
        slc = skylight.light_component
        set_prop_safe(slc, "mobility", unreal.ComponentMobility.MOVABLE)
        set_prop_safe(slc, "real_time_capture", True)
        set_prop_safe(slc, "intensity", 1.25)
        set_prop_safe(slc, "light_color", unreal.Color(178, 218, 224, 255))

    if spawn_actor(actor_subsys, unreal.SkyAtmosphere, "SkyAtmosphere_Cangwu", (0, 0, 0), folder="Lighting"):
        spawned_count += 1

    if spawn_actor(actor_subsys, unreal.VolumetricCloud, "VolumetricCloud_SeaOfClouds", (0, 0, 0), folder="Lighting"):
        spawned_count += 1

    fog = spawn_actor(actor_subsys, unreal.ExponentialHeightFog, "Fog_CloudSeaMist", (0, 0, -420), folder="Lighting")
    if fog:
        spawned_count += 1
        fc = fog.component
        set_prop_safe(fc, "fog_density", 0.022)
        set_prop_safe(fc, "fog_height_falloff", 0.32)
        set_prop_safe(fc, "fog_inscattering_luminance", unreal.LinearColor(0.62, 0.68, 0.66, 1.0))
        set_prop_safe(fc, "start_distance", 650.0)
        set_prop_safe(fc, "volumetric_fog", True)

    ppv = spawn_actor(actor_subsys, unreal.PostProcessVolume, "PostProcess_CangwuLumenACES", (0, 0, 250), folder="Lighting")
    if ppv:
        spawned_count += 1
        set_prop_safe(ppv, "unbound", True)
        try:
            settings = ppv.get_editor_property("settings")
            set_prop_safe(settings, "override_bloom_intensity", True)
            set_prop_safe(settings, "bloom_intensity", 0.55)
            set_prop_safe(settings, "override_auto_exposure_min_brightness", True)
            set_prop_safe(settings, "auto_exposure_min_brightness", 0.25)
            set_prop_safe(settings, "override_auto_exposure_max_brightness", True)
            set_prop_safe(settings, "auto_exposure_max_brightness", 2.2)
            ppv.set_editor_property("settings", settings)
        except Exception as exc:
            log_warn(f"Cangwu PostProcess settings partial skip: {exc}")

    # 2. Load ModularKit Nanite StaticMeshes & Character SkeletalMeshes
    mod_meshes = find_assets_by_class(GAME_MODULAR_DIR, unreal.StaticMesh)
    char_skeletal = find_assets_by_class(GAME_CHARS_DIR, unreal.SkeletalMesh)
    log_info(f"Cangwu Arena assets -> ModularKit StaticMeshes: {len(mod_meshes)}, Char SkeletalMeshes: {len(char_skeletal)}")

    m_altar = pick_matching(mod_meshes, ["baguaswordaltar", "bagua"])
    m_pillar = pick_matching(mod_meshes, ["brokenaltarpillar", "pillar"])
    m_sword = pick_matching(mod_meshes, ["giantswordmonolith", "monolith", "sword"])
    m_pavilion = pick_matching(mod_meshes, ["cliffruinedpavilion", "pavilion"])
    m_pine = pick_matching(mod_meshes, ["cliffgnarledpine", "pine"])
    m_spire = pick_matching(mod_meshes, ["cliffpeakspire", "spire"])

    # 3. Bagua Sword Altar centered at (0, 0, 0)
    if m_altar:
        if spawn_static_mesh_actor(actor_subsys, m_altar[1], "Altar_BaguaSwordCenter", (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (1.0, 1.0, 1.0), None, "ArenaCore"):
            spawned_count += 1

    # 4. 6 Instanced Broken Altar Pillars around octagonal perimeter (~650 cm radius, varied Z-scale 0.85..1.15)
    if m_pillar:
        pillar_specs = [
            # (label, angle_deg, z_scale, yaw_offset)
            ("AltarPillar_01_FrontLeft",  -142.0, 0.92,  18.0),
            ("AltarPillar_02_FrontRight",  142.0, 1.08, -24.0),
            ("AltarPillar_03_MidLeft",     -95.0, 1.15,  55.0),
            ("AltarPillar_04_MidRight",     95.0, 0.85, -62.0),
            ("AltarPillar_05_BackLeft",    -38.0, 1.04, 112.0),
            ("AltarPillar_06_BackRight",    38.0, 0.90, -130.0),
        ]
        for lbl, ang_deg, z_scl, yaw_off in pillar_specs:
            rad = math.radians(ang_deg)
            px = math.cos(rad) * 650.0
            py = math.sin(rad) * 650.0
            if spawn_static_mesh_actor(actor_subsys, m_pillar[1], lbl, (px, py, 92.0), (0.0, ang_deg + yaw_off, 0.0), (1.0, 1.0, z_scl), None, "ArenaCore"):
                spawned_count += 1

    # 5. Central Cliff Mass + Supporting Plateau Bedrock + Surrounding Cloud-Sea Canyon Spires
    if m_spire:
        spire_placements = [
            # Supporting cliff pedestal directly beneath the octagonal altar plateau
            ("Cliff_AltarPedestal",        (0.0,     0.0, -2580.0), (0.0,   15.0, 0.0), (1.45, 1.45, 0.95)),
            # Massive central cliff rising directly behind the altar & cradling the Giant Sword
            ("Cliff_CentralMainPeak",      (1750.0,  -80.0,  -680.0), (0.0,  -12.0, 0.0), (1.60, 1.50, 1.40)),
            ("Cliff_CentralFlankLeft",     (1280.0, -980.0,  -980.0), (0.0,   42.0, 0.0), (1.15, 1.10, 1.05)),
            ("Cliff_CentralFlankRight",    (1120.0, 1080.0, -1040.0), (0.0,  -58.0, 0.0), (1.20, 1.15, 0.98)),
            # Dramatic canyon & cloud-sea valley peaks framing the golden-hour horizon
            ("Cliff_CanyonMidLeft",        (2250.0, -2650.0, -1380.0), (0.0,   75.0, 0.0), (1.15, 1.10, 1.35)),
            ("Cliff_CanyonForeLeft",       (-420.0, -3450.0, -1620.0), (0.0,  118.0, 0.0), (1.25, 1.05, 1.18)),
            ("Cliff_CanyonFarLeft",        (4600.0, -4800.0, -1850.0), (0.0,  -40.0, 0.0), (1.45, 1.35, 1.55)),
            ("Cliff_CanyonHorizonCenter",  (6200.0, -2400.0, -2100.0), (0.0,  160.0, 0.0), (1.65, 1.55, 1.72)),
            ("Cliff_CanyonMidRight",       (2450.0,  2950.0, -1220.0), (0.0,  -95.0, 0.0), (1.30, 1.25, 1.45)),
            ("Cliff_CanyonFarRight",       (4850.0,  3850.0, -1520.0), (0.0,  135.0, 0.0), (1.55, 1.45, 1.65)),
        ]
        for lbl, loc, rot, scl in spire_placements:
            if spawn_static_mesh_actor(actor_subsys, m_spire[1], lbl, loc, rot, scl, None, "CanyonCliffs"):
                spawned_count += 1

    # 6. Giant Sword Monolith embedded at ~12 deg tilt rising out of central cliff behind altar
    if m_sword:
        if spawn_static_mesh_actor(actor_subsys, m_sword[1], "Monolith_CangwuGiantSword", (960.0, -30.0, 20.0), (0.0, -90.0, 12.0), (1.15, 1.15, 1.15), None, "ArenaCore"):
            spawned_count += 1

    # 7. Cliff Ruined Pavilion perched on the right cliff ledge (~960 cm right, elevated)
    if m_pavilion:
        if spawn_static_mesh_actor(actor_subsys, m_pavilion[1], "Pavilion_CliffRuinedRight", (560.0, 960.0, 145.0), (0.0, -145.0, 0.0), (1.0, 1.0, 1.0), None, "ArenaCore"):
            spawned_count += 1

    # 8. 6 Gnarled Cliff Pines framing left/right/behind cliff ledges
    if m_pine:
        pine_placements = [
            ("Pine_AltarLeftLedge",      (420.0,  -820.0,   95.0), (0.0,   25.0, 0.0), (0.95, 0.95, 0.95)),
            ("Pine_CliffMidRightSword",  (1180.0,  560.0,  860.0), (0.0, -115.0, 0.0), (0.85, 0.85, 0.85)),
            ("Pine_CliffHighLeftSword",  (1320.0, -680.0, 1420.0), (0.0,   40.0, 0.0), (0.78, 0.78, 0.78)),
            ("Pine_PavilionRightLedge",  (-80.0,  1180.0,   75.0), (0.0,  -75.0, 0.0), (0.90, 0.90, 0.90)),
            ("Pine_CliffHighRightPeak",  (1750.0,  920.0, 1580.0), (0.0, -155.0, 0.0), (0.82, 0.82, 0.82)),
            ("Pine_CanyonLeftRidge",     (-360.0, -2950.0,  80.0), (0.0,   15.0, 0.0), (1.00, 1.00, 1.00)),
        ]
        for lbl, loc, rot, scl in pine_placements:
            if spawn_static_mesh_actor(actor_subsys, m_pine[1], lbl, loc, rot, scl, None, "Foliage"):
                spawned_count += 1

    # 9. Gameplay: PlayerStart safely on solid altar surface, showcase Hero_Shenyan offset with no overlap, World Boss Boss_Xuanming at center
    if spawn_actor(actor_subsys, unreal.PlayerStart, "PlayerStart_CangwuAltar", (-560.0, 0.0, 225.0), (0.0, 0.0, 0.0), folder="Gameplay"):
        spawned_count += 1

    hit_shenyan = pick_matching(char_skeletal, ["shenyan"])
    if hit_shenyan:
        if spawn_skeletal_mesh_actor(actor_subsys, hit_shenyan[1], "Hero_Shenyan", (-320.0, -340.0, 116.0), (0.0, 32.0, 0.0), (1.0, 1.0, 1.0), "Characters"):
            spawned_count += 1

    hit_boss = pick_matching(char_skeletal, ["liheng"])
    if hit_boss:
        if spawn_skeletal_mesh_actor(actor_subsys, hit_boss[1], "Boss_Xuanming", (80.0, 0.0, 116.0), (0.0, 180.0, 0.0), (1.5, 1.5, 1.5), "Characters"):
            spawned_count += 1

    # 10. Save Level & Packages
    if level_subsys is not None:
        saved_map = level_subsys.save_current_level()
    else:
        saved_map = unreal.EditorLevelLibrary.save_current_level()
    if not saved_map:
        raise RuntimeError(f"Failed to save level {MAP_CANGWU_PATH}")
    unreal.EditorAssetLibrary.save_directory(GAME_ROOT, only_if_is_dirty=False, recursive=True)
    log_info(f"Saved level {MAP_CANGWU_PATH} successfully ({spawned_count} spawned actors).")
    return spawned_count


def main() -> None:
    log_info(f"ProjectDir={PROJECT_DIR}")
    ensure_game_directories()

    import_art_folder(ART_CHARS_DIR, GAME_CHARS_DIR, is_character=True)
    import_art_folder(ART_ENV_DIR, GAME_ENV_DIR, is_character=False)
    import_art_folder(ART_MODULAR_DIR, GAME_MODULAR_DIR, is_character=False)

    qingxi_actors = build_qingxi_village_level()
    cangwu_actors = build_cangwu_sword_arena_level()

    all_assets = unreal.EditorAssetLibrary.list_assets(GAME_ROOT, recursive=True, include_folder=False)
    total_assets = len(all_assets)

    summary = (
        f"UE5_BUILD_WORLD_OK assets={total_assets} "
        f"qingxi_actors={qingxi_actors} cangwu_actors={cangwu_actors} "
        f"maps={MAP_OBJECT_PATH},{MAP_CANGWU_PATH}"
    )
    log_info(summary)
    print(summary, flush=True)


if __name__ == "__main__":
    main()
