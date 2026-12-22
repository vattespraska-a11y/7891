class_name TrainingDummy
extends Node3D
## 只展示服务端下发的木人状态。击败后等 AOI 快照重新加入目标。
var entity_id := 0
var hp := 0
var max_hp := 0
var _title := Label3D.new()
var _body := Node3D.new()
var _recoil: Tween

func build(world: ShanheWorld3D, id: int) -> void:
	entity_id = id
	name = "TrainingDummy_%d" % id
	world.add_child(self)
	add_child(_body)
	var wood := Hd2dMaterials.make_toon_material(Hd2dMaterials.PAL_WARM_GREY)
	var sash := Hd2dMaterials.make_toon_material(Hd2dMaterials.PAL_VERMILION)
	var trim := Hd2dMaterials.make_toon_material(Hd2dMaterials.PAL_WARM_SAND)
	world._add_box_mesh(self, "Base", Vector3(0.88, 0.2, 0.82), Vector3(0, 0.15, 0), wood)
	world._add_box_mesh(_body, "Post", Vector3(0.34, 1.6, 0.34), Vector3(0, 1, 0), wood)
	world._add_box_mesh(_body, "Arms", Vector3(1.32, 0.16, 0.18), Vector3(0, 1.24, 0), trim)
	world._add_box_mesh(_body, "Belt", Vector3(0.39, 0.18, 0.39), Vector3(0, 0.91, 0), sash)
	world._add_box_mesh(_body, "Head", Vector3(0.45, 0.42, 0.45), Vector3(0, 1.74, 0), trim)
	world._add_box_mesh(_body, "Band", Vector3(0.47, 0.11, 0.47), Vector3(0, 1.8, 0), sash)
	_title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_title.position.y = 2.54
	_title.font_size = 40
	_title.outline_size = 10
	_title.pixel_size = 0.007
	add_child(_title)

func apply_snapshot(record: Dictionary) -> void:
	position = Vector3(record.x, record.y, record.z)
	if hp == int(record.hp) and max_hp == int(record.max_hp):
		return
	hp = int(record.hp)
	max_hp = int(record.max_hp)
	var filled := clampi(ceili(10.0 * hp / max_hp), 0, 10)
	_title.text = "%s  %d/%d\n%s%s" % [record.name, hp, max_hp, "■".repeat(filled), "□".repeat(10 - filled)]
	_title.modulate = Color("#ffba93") if filled <= 3 else Color("#ffe5ae")

func show_hit(critical: bool) -> void:
	if _recoil:
		_recoil.kill()
	_body.rotation.x = -0.18 if critical else -0.1
	_recoil = create_tween()
	_recoil.tween_property(_body, "rotation:x", 0.0, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
