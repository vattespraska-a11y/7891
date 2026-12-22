class_name RemoteHero
extends Node3D

var team := 0
var nickname := ""
var destination := Vector3.ZERO
var _yaw := 0.0
var _flags := 0
var _attack := 0.0
var _rig := CharacterRig3D.new()
var _label := Label3D.new()

func _ready() -> void:
	_rig._palette["robe"] = Hd2dMaterials.PAL_INDIGO
	_rig.adaptive = true
	add_child(_rig)
	_rig.set_visibility_distance(65.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position.y = 2.35
	_label.font_size = 39
	_label.outline_size = 9
	_label.visibility_range_begin = 3.2
	_label.pixel_size = 0.0046
	add_child(_label)

func apply_snapshot(entity: Dictionary, own_team: int) -> void:
	destination = Vector3(entity.x, entity.y, entity.z)
	_yaw = deg_to_rad(entity.yaw_deg)
	if nickname.is_empty() or position.distance_to(destination) > 5.0:
		position = destination
		_rig.rotation.y = _yaw
	nickname = str(entity.name)
	team = int(entity.party_id)
	var ally := team != 0 and team == own_team
	_label.text = ("同队 · " if ally else "侠客 · ") + nickname
	_label.modulate = Color("#aaf1cc") if ally else Color("#ffe5ae")
	var next := int(entity.state_flags)
	if next & 2 and not (_flags & 2):
		_attack = CharacterRig3D.CUT_DURATION
	_flags = next

func _process(delta: float) -> void:
	var before := position
	var factor := 1.0 - exp(-18.0 * delta)
	position = position.lerp(destination, factor)
	_rig.rotation.y = lerp_angle(_rig.rotation.y, _yaw, factor)
	_attack = maxf(0.0, _attack - delta)
	_rig.update_motion(delta, position.distance_to(before) / maxf(delta, 0.0001), bool(_flags & 1), _attack)
