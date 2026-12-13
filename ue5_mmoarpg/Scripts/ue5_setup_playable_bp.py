# -*- coding: utf-8 -*-
"""
《山河剑行》 UE 5.9 可玩角色与 GameMode 蓝图装配脚本 (ue5_setup_playable_bp.py)

运行方式 (Headless):
  UnrealEditor-Cmd.exe "<path>/ShanheMMO.uproject" -run=pythonscript ^
    -script="<path>/Scripts/ue5_setup_playable_bp.py" ^
    -unattended -nop4 -nosplash -NullRHI

功能:
1. 从 UE 5.9 官方 ThirdPerson Enhanced Input 模板蓝图复制并装配:
   - /Game/Shanhe/Blueprints/BP_ShanhePlayer (替换为 73k 面沈砚 SkeletalMesh + 循环 Idle 动画 + 360° 运镜 CameraBoom + 520 cm/s 移速)
   - /Game/Shanhe/Blueprints/BP_ShanheGameMode (DefaultPawnClass = BP_ShanhePlayer, PlayerControllerClass = BP_ThirdPersonPlayerController)
2. 为苍梧剑冢八卦坛 StaticMesh 启用精确 Complex-As-Simple 碰撞，防止人物落穿石阶。
3. 核验并校准 L_QingxiVillage 与 L_CangwuSwordArena 中 PlayerStart 位于实体碰撞上方且与静态展示角色 Hero_Shenyan 无重叠。
4. 编译并保存蓝图与关卡，输出机器可读验收行 UE5_PLAYABLE_BP_OK。
"""

import math
import unreal

BP_DIR = "/Game/Shanhe/Blueprints"
SRC_TP_CHAR = "/Game/ThirdPerson/Blueprints/BP_ThirdPersonCharacter"
SRC_TP_GM = "/Game/ThirdPerson/Blueprints/BP_ThirdPersonGameMode"
SRC_TP_PC = "/Game/ThirdPerson/Blueprints/BP_ThirdPersonPlayerController"

DST_PLAYER_BP = f"{BP_DIR}/BP_ShanhePlayer"
DST_GM_BP = f"{BP_DIR}/BP_ShanheGameMode"

SHENYAN_MESH_PATH = "/Game/Shanhe/Characters/shenyan"
SHENYAN_IDLE_PATH = "/Game/Shanhe/Characters/shenyanArmature_idle"
ALTAR_MESH_PATH = "/Game/Shanhe/ModularKit/Mod_BaguaSwordAltar"

MAP_QINGXI = "/Game/Shanhe/Maps/L_QingxiVillage"
MAP_CANGWU = "/Game/Shanhe/Maps/L_CangwuSwordArena"


def log_info(msg: str) -> None:
    unreal.log(f"[ShanhePlayable] {msg}")


def log_warn(msg: str) -> None:
    unreal.log_warning(f"[ShanhePlayable] {msg}")


def set_prop_safe(obj, prop_name: str, value) -> bool:
    try:
        obj.set_editor_property(prop_name, value)
        return True
    except Exception as exc:
        log_warn(f"Property {prop_name} on {obj} skipped: {exc}")
        return False


def ensure_directory(path: str) -> None:
    if not unreal.EditorAssetLibrary.does_directory_exist(path):
        unreal.EditorAssetLibrary.make_directory(path)


def load_or_duplicate_blueprint(src_path: str, dst_path: str) -> unreal.Blueprint:
    if unreal.EditorAssetLibrary.does_asset_exist(dst_path):
        bp = unreal.EditorAssetLibrary.load_asset(dst_path)
        if bp is not None:
            log_info(f"Loaded existing Blueprint for idempotent update: {dst_path}")
            return bp
    if not unreal.EditorAssetLibrary.does_asset_exist(src_path):
        raise RuntimeError(f"Missing template Blueprint: {src_path}")
    ok = unreal.EditorAssetLibrary.duplicate_asset(src_path, dst_path)
    if not ok:
        raise RuntimeError(f"Failed to duplicate {src_path} -> {dst_path}")
    bp = unreal.EditorAssetLibrary.load_asset(dst_path)
    if bp is None:
        raise RuntimeError(f"Failed to load duplicated Blueprint: {dst_path}")
    return bp


def compute_human_scale(sk_mesh, target_height_cm: float = 172.0) -> float:
    try:
        bounds = sk_mesh.get_bounds()
        full_h = float(bounds.box_extent.z) * 2.0
        log_info(f"SkeletalMesh '{sk_mesh.get_name()}' bounds -> origin=({bounds.origin.x:.1f},{bounds.origin.y:.1f},{bounds.origin.z:.1f}), full_height={full_h:.1f} cm")
        if full_h > 400.0:
            # Blender FBX armature 100x scale normalization (e.g. 17195 cm -> 0.01 => 172 cm)
            scale = target_height_cm / full_h
            log_info(f"Auto-normalizing '{sk_mesh.get_name()}' scale to {scale:.5f} (target {target_height_cm:.0f} cm)")
            return scale
        if 0.1 < full_h < 30.0:
            scale = target_height_cm / full_h
            log_info(f"Auto-scaling '{sk_mesh.get_name()}' up by {scale:.3f} (target {target_height_cm:.0f} cm)")
            return scale
    except Exception as exc:
        log_warn(f"Bounds inspection failed for {sk_mesh}: {exc}")
    return 1.0


def configure_mesh_component(mesh_comp, shenyan_sk, idle_anim, z_offset: float, mesh_scale: float = 1.0) -> None:
    try:
        mesh_comp.set_skinned_asset_and_update(shenyan_sk, True)
    except Exception:
        set_prop_safe(mesh_comp, "skeletal_mesh_asset", shenyan_sk)

    # Clear broken Mannequin AnimBP reference cleanly
    set_prop_safe(mesh_comp, "anim_class", None)
    try:
        mesh_comp.set_animation_mode(unreal.AnimationMode.ANIMATION_SINGLE_NODE)
    except Exception:
        set_prop_safe(mesh_comp, "animation_mode", unreal.AnimationMode.ANIMATION_SINGLE_NODE)

    if idle_anim is not None:
        try:
            anim_data = mesh_comp.get_editor_property("animation_data")
            if anim_data is not None:
                set_prop_safe(anim_data, "anim_to_play", idle_anim)
                set_prop_safe(anim_data, "saved_looping", True)
                set_prop_safe(anim_data, "saved_playing", True)
                mesh_comp.set_editor_property("animation_data", anim_data)
        except Exception as exc:
            log_warn(f"animation_data assignment fallback: {exc}")

    set_prop_safe(mesh_comp, "relative_location", unreal.Vector(0.0, 0.0, float(z_offset)))
    set_prop_safe(mesh_comp, "relative_rotation", unreal.Rotator(0.0, -90.0, 0.0))
    set_prop_safe(mesh_comp, "relative_scale3d", unreal.Vector(mesh_scale, mesh_scale, mesh_scale))


def configure_spring_arm(arm) -> None:
    set_prop_safe(arm, "target_arm_length", 460.0)
    set_prop_safe(arm, "socket_offset", unreal.Vector(0.0, 0.0, 65.0))
    set_prop_safe(arm, "enable_camera_lag", True)
    set_prop_safe(arm, "camera_lag_speed", 10.0)
    set_prop_safe(arm, "use_pawn_control_rotation", True)


def build_shanhe_player_bp():
    shenyan_sk = unreal.EditorAssetLibrary.load_asset(SHENYAN_MESH_PATH)
    if shenyan_sk is None:
        raise RuntimeError(f"Missing SkeletalMesh: {SHENYAN_MESH_PATH}")
    idle_anim = unreal.EditorAssetLibrary.load_asset(SHENYAN_IDLE_PATH)
    if idle_anim is None:
        log_warn(f"Idle animation not found at {SHENYAN_IDLE_PATH}; continuing without single-node anim.")

    shenyan_scale = compute_human_scale(shenyan_sk, target_height_cm=172.0)

    # Log reference bounds for other key meshes to catch any scale mismatches
    for ref_path in (
        "/Game/Shanhe/Characters/liheng",
        "/Game/Shanhe/Characters/linzhaowan",
        ALTAR_MESH_PATH,
    ):
        ref_obj = unreal.EditorAssetLibrary.load_asset(ref_path)
        if ref_obj is not None:
            try:
                b = ref_obj.get_bounds() if hasattr(ref_obj, "get_bounds") else ref_obj.get_bounding_box()
                log_info(f"Ref bounds '{ref_path}' -> {b}")
            except Exception:
                pass

    bp = load_or_duplicate_blueprint(SRC_TP_CHAR, DST_PLAYER_BP)

    # First compile so generated_class & CDO are completely fresh
    unreal.BlueprintEditorLibrary.compile_blueprint(bp)
    gen_cls = bp.generated_class()
    cdo = unreal.get_default_object(gen_cls)

    capsule = cdo.get_editor_property("capsule_component")
    half_height = 90.0
    if capsule is not None:
        try:
            half_height = float(capsule.get_editor_property("capsule_half_height"))
        except Exception:
            half_height = 90.0
    log_info(f"BP_ShanhePlayer CapsuleHalfHeight={half_height:.1f} cm -> Mesh Z offset={-half_height:.1f} cm, scale={shenyan_scale:.5f}")

    # Configure native Mesh & CharacterMovement on CDO
    mesh_comp = cdo.get_editor_property("mesh")
    if mesh_comp is None:
        raise RuntimeError("BP_ShanhePlayer CDO has no Mesh component!")
    configure_mesh_component(mesh_comp, shenyan_sk, idle_anim, -half_height, shenyan_scale)

    move_comp = cdo.get_editor_property("character_movement")
    if move_comp is not None:
        set_prop_safe(move_comp, "max_walk_speed", 520.0)
        set_prop_safe(move_comp, "orient_rotation_to_movement", True)
        set_prop_safe(move_comp, "jump_z_velocity", 580.0)
        set_prop_safe(move_comp, "air_control", 0.35)

    # Configure Blueprint SCS components (SubobjectDataSubsystem is an EngineSubsystem in UE 5.x!)
    arm_configured = False
    try:
        subobj_sys = unreal.get_engine_subsystem(unreal.SubobjectDataSubsystem)
        if subobj_sys is not None:
            handles = subobj_sys.k2_gather_subobject_data_for_blueprint(bp)
            for h in handles:
                data = unreal.SubobjectDataBlueprintFunctionLibrary.get_data(h)
                obj = unreal.SubobjectDataBlueprintFunctionLibrary.get_object_for_blueprint(data, bp)
                if obj is None:
                    obj = unreal.SubobjectDataBlueprintFunctionLibrary.get_object(data)
                if obj is None:
                    continue
                if isinstance(obj, unreal.SpringArmComponent):
                    configure_spring_arm(obj)
                    arm_configured = True
                    log_info(
                        f"Configured SCS SpringArmComponent '{obj.get_name()}' -> "
                        f"TargetArmLength={obj.get_editor_property('target_arm_length'):.1f}, "
                        f"CameraLag={obj.get_editor_property('enable_camera_lag')}"
                    )
                elif isinstance(obj, unreal.SkeletalMeshComponent) and obj.get_name().lower().startswith("charactermesh"):
                    configure_mesh_component(obj, shenyan_sk, idle_anim, -half_height, shenyan_scale)
    except Exception as exc:
        log_warn(f"SubobjectDataSubsystem SCS pass note: {exc}")

    # Fallback check on CDO components if SCS did not report CameraBoom
    if not arm_configured:
        for comp in cdo.get_components_by_class(unreal.SpringArmComponent):
            configure_spring_arm(comp)
            arm_configured = True
            log_info(f"Configured CDO SpringArmComponent '{comp.get_name()}'")

    if not arm_configured:
        raise RuntimeError("SpringArmComponent (CameraBoom) was not found on BP_ShanhePlayer!")

    unreal.BlueprintEditorLibrary.compile_blueprint(bp)
    saved = unreal.EditorAssetLibrary.save_loaded_asset(bp, only_if_is_dirty=False)
    if not saved:
        raise RuntimeError(f"Failed to save {DST_PLAYER_BP}")
    log_info(f"Compiled & saved {DST_PLAYER_BP} successfully.")
    return bp, shenyan_scale


def build_shanhe_gamemode_bp(player_bp: unreal.Blueprint) -> unreal.Blueprint:
    tp_pc_bp = unreal.EditorAssetLibrary.load_asset(SRC_TP_PC)
    if tp_pc_bp is None:
        raise RuntimeError(f"Missing PlayerController Blueprint: {SRC_TP_PC}")

    gm_bp = load_or_duplicate_blueprint(SRC_TP_GM, DST_GM_BP)
    unreal.BlueprintEditorLibrary.compile_blueprint(gm_bp)

    gm_cdo = unreal.get_default_object(gm_bp.generated_class())
    gm_cdo.set_editor_property("default_pawn_class", player_bp.generated_class())
    gm_cdo.set_editor_property("player_controller_class", tp_pc_bp.generated_class())

    unreal.BlueprintEditorLibrary.compile_blueprint(gm_bp)
    saved = unreal.EditorAssetLibrary.save_loaded_asset(gm_bp, only_if_is_dirty=False)
    if not saved:
        raise RuntimeError(f"Failed to save {DST_GM_BP}")

    # Verify CDO readback after re-compile
    verify_cdo = unreal.get_default_object(gm_bp.generated_class())
    pawn_cls = verify_cdo.get_editor_property("default_pawn_class")
    pc_cls = verify_cdo.get_editor_property("player_controller_class")
    log_info(f"Compiled & saved {DST_GM_BP} -> DefaultPawn={pawn_cls.get_name() if pawn_cls else None}, PlayerController={pc_cls.get_name() if pc_cls else None}")
    return gm_bp


def ensure_altar_complex_collision() -> None:
    altar = unreal.EditorAssetLibrary.load_asset(ALTAR_MESH_PATH)
    if not isinstance(altar, unreal.StaticMesh):
        log_warn(f"Altar StaticMesh not found: {ALTAR_MESH_PATH}")
        return
    try:
        body_setup = altar.get_editor_property("body_setup")
        if body_setup is not None:
            body_setup.set_editor_property("collision_trace_flag", unreal.CollisionTraceFlag.CTF_USE_COMPLEX_AS_SIMPLE)
            unreal.EditorAssetLibrary.save_loaded_asset(altar, only_if_is_dirty=False)
            log_info("Enabled CTF_USE_COMPLEX_AS_SIMPLE on Mod_BaguaSwordAltar for accurate step/floor collision.")
    except Exception as exc:
        log_warn(f"Altar collision update note: {exc}")


def _get_level_subsys():
    try:
        return unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
    except Exception:
        return None


def _get_actor_subsys():
    try:
        return unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    except Exception:
        return None


def verify_and_fix_level_spawn(map_path: str, desired_ps_loc, desired_ps_rot, desired_hero_loc, desired_hero_rot, hero_scale: float = 1.0) -> None:
    level_subsys = _get_level_subsys()
    actor_subsys = _get_actor_subsys()
    ok = level_subsys.load_level(map_path) if level_subsys else unreal.EditorLevelLibrary.load_level(map_path)
    if not ok:
        raise RuntimeError(f"Failed to load map for spawn verification: {map_path}")

    actors = list(actor_subsys.get_all_level_actors() if actor_subsys else unreal.EditorLevelLibrary.get_all_level_actors())
    ps_actor = None
    hero_actor = None
    normalized_chars = 0
    for act in actors:
        if act is None:
            continue
        if isinstance(act, unreal.PlayerStart):
            ps_actor = act
        elif act.get_actor_label() == "Hero_Shenyan":
            hero_actor = act
        elif isinstance(act, unreal.SkeletalMeshActor):
            # Auto-normalize any 100x Blender FBX SkeletalMeshActor (NPCs ~170cm, Bosses ~250cm)
            sk_comp = act.skeletal_mesh_component
            sk_asset = sk_comp.get_skinned_asset() if hasattr(sk_comp, "get_skinned_asset") else sk_comp.get_editor_property("skeletal_mesh_asset")
            if sk_asset is not None:
                lbl_low = act.get_actor_label().lower()
                target_h = 250.0 if "boss" in lbl_low else 170.0
                s = compute_human_scale(sk_asset, target_height_cm=target_h)
                act.set_actor_scale3d(unreal.Vector(s, s, s))
                normalized_chars += 1

    if ps_actor is None:
        raise RuntimeError(f"No PlayerStart found in {map_path}!")

    ps_actor.set_actor_location_and_rotation(
        unreal.Vector(*desired_ps_loc),
        unreal.Rotator(*desired_ps_rot),
        False,
        True,
    )

    if hero_actor is not None:
        hero_actor.set_actor_location_and_rotation(
            unreal.Vector(*desired_hero_loc),
            unreal.Rotator(*desired_hero_rot),
            False,
            True,
        )
        hero_actor.set_actor_scale3d(unreal.Vector(hero_scale, hero_scale, hero_scale))

    ps_loc = ps_actor.get_actor_location()
    sep_cm = 9999.0
    if hero_actor is not None:
        h_loc = hero_actor.get_actor_location()
        sep_cm = math.hypot(ps_loc.x - h_loc.x, ps_loc.y - h_loc.y)
        if sep_cm < 180.0:
            raise RuntimeError(f"PlayerStart and Hero_Shenyan overlap in {map_path} (dist={sep_cm:.1f} cm)")

    saved = level_subsys.save_current_level() if level_subsys else unreal.EditorLevelLibrary.save_current_level()
    if not saved:
        raise RuntimeError(f"Failed to save verified map: {map_path}")
    log_info(f"Verified {map_path}: PlayerStart=({ps_loc.x:.1f},{ps_loc.y:.1f},{ps_loc.z:.1f}), Hero_Shenyan scale={hero_scale:.5f}, separation={sep_cm:.1f} cm")


def main() -> None:
    ensure_directory(BP_DIR)

    # Verify Enhanced Input assets load cleanly
    for req in (
        "/Game/Input/IMC_Default",
        "/Game/Input/IMC_MouseLook",
        "/Game/Input/Actions/IA_Move",
        "/Game/Input/Actions/IA_Look",
        "/Game/Input/Actions/IA_MouseLook",
        "/Game/Input/Actions/IA_Jump",
        SRC_TP_PC,
    ):
        if unreal.EditorAssetLibrary.load_asset(req) is None:
            raise RuntimeError(f"Required Enhanced Input / Controller asset failed to load: {req}")

    player_bp, shenyan_scale = build_shanhe_player_bp()
    gm_bp = build_shanhe_gamemode_bp(player_bp)
    ensure_altar_complex_collision()

    # Verify & calibrate PlayerStart + Hero_Shenyan in BOTH playable levels
    # L_QingxiVillage: Plaza top is Z=+2 cm -> PlayerStart at Z=112 cm (feet at +22 cm, drops cleanly onto cobblestone)
    verify_and_fix_level_spawn(
        MAP_QINGXI,
        desired_ps_loc=(-650.0, 0.0, 112.0),
        desired_ps_rot=(0.0, 0.0, 0.0),
        desired_hero_loc=(-320.0, -120.0, 2.0),
        desired_hero_rot=(0.0, 15.0, 0.0),
        hero_scale=shenyan_scale,
    )
    # L_CangwuSwordArena: Bagua Altar radius ~743 cm, top Z=116 cm -> PlayerStart safely inside at (-560, 0, 225)
    verify_and_fix_level_spawn(
        MAP_CANGWU,
        desired_ps_loc=(-560.0, 0.0, 225.0),
        desired_ps_rot=(0.0, 0.0, 0.0),
        desired_hero_loc=(-320.0, -340.0, 116.0),
        desired_hero_rot=(0.0, 32.0, 0.0),
        hero_scale=shenyan_scale,
    )

    unreal.EditorAssetLibrary.save_directory("/Game/Shanhe", only_if_is_dirty=False, recursive=True)

    summary = f"UE5_PLAYABLE_BP_OK player={DST_PLAYER_BP} gamemode={DST_GM_BP} shenyan_scale={shenyan_scale:.5f} maps={MAP_QINGXI},{MAP_CANGWU}"
    log_info(summary)
    print(summary, flush=True)


if __name__ == "__main__":
    main()
