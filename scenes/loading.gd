extends Control
## 逐项预热会在世界创建时同步访问的资源，保留引用直到场景切换。
const MAIN := "res://scenes/main.tscn"
const Catalog := preload("res://scripts/inventory/item_catalog.gd")
const TASKS := {
	"res://assets/models_3d/mdl_hero_body_hd_v1.glb": "整装束发",
	"res://assets/models_3d/shenyan.glb": "描摹眉目",
	"res://assets/models_3d/crowd.glb": "迎接江湖客",
	"res://assets/models_3d/travel.glb": "穿戴行装",
	"res://assets/models_3d/qingxi.glb": "铺开四季",
	"res://assets/models_3d/wuxia_inn.glb": "点亮客栈灯火",
	"res://assets/models_3d/wuxia_octagonal_pavilion.glb": "登临山亭",
	"res://assets/models_3d/wuxia_mountain_gate.glb": "推开山门",
	"res://assets/models_3d/wuxia_stone_bridge.glb": "渡过青溪",
	MAIN: "踏入江湖"
}
var _resources: Array[Resource] = []
var _threaded := OS.has_feature("threads") and not OS.has_feature("web")
var _worker: Thread
var _shown := false
var _finished := false
var _tips: Array[String] = []
var _tip_idx := 0
@onready var status: Label = $Band/Status
@onready var bar: ProgressBar = $Band/Bar
@onready var tip_label: Label = $Band/Tip

func _ready() -> void:
	for key in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#385457") if key == "background" else Color("#f6cf88")
		style.set_corner_radius_all(4)
		bar.add_theme_stylebox_override(key, style)
	_tips = Catalog.loading_tips()
	if not _tips.is_empty():
		_tip_idx = randi() % _tips.size()
		_show_tip()
	$Band/Retry.pressed.connect(_retry)
	print("SHANHE_LOADING ", "threaded" if _threaded else "sequential")

func _show_tip() -> void:
	if tip_label != null and not _tips.is_empty():
		tip_label.text = "江湖贴士 · " + _tips[_tip_idx]

func _retry() -> void:
	$Band/Retry.hide()
	_worker = null
	_finished = false
	_resources.clear()
	if not _tips.is_empty():
		_tip_idx = (_tip_idx + 1) % _tips.size()
		_show_tip()
	set_process(true)

func _failed(path: String, reason: String) -> void:
	set_process(false)
	push_error("Loading %s failed: %s" % [path, reason])
	status.text = "载入失败 · %s" % path.get_file()
	$Band/Retry.show()

func _progress(title: String) -> void:
	bar.value = 100.0 * _resources.size() / TASKS.size()
	status.text = "◆   %s   ·   %d%%   ◆" % [title, int(bar.value)]

func _process(_delta: float) -> void:
	if not _shown:
		_shown = true
		return
	if _finished:
		set_process(false)
		# 场景切换会释放本节点，保留预热资源直到新场景完成 _ready。
		var tree := get_tree()
		var viewport := tree.root
		viewport.set_meta("shanhe_preload", _resources)
		var err := get_tree().change_scene_to_packed(_resources.back() as PackedScene)
		if err != OK:
			viewport.remove_meta("shanhe_preload")
			_failed(MAIN, error_string(err))
		else:
			tree.scene_changed.connect(viewport.remove_meta.bind("shanhe_preload"),CONNECT_ONE_SHOT)
		return
	var path: String = TASKS.keys()[_resources.size()]
	var resource: Resource
	if _threaded:
		if _worker == null:
			_progress(TASKS[path])
			_worker = Thread.new()
			var err := _worker.start(ResourceLoader.load.bind(path))
			if err != OK:
				_failed(path,error_string(err))
			return
		if _worker.is_alive():
			return
		resource = _worker.wait_to_finish() as Resource
		_worker = null
	else:
		# 无线程 Web 构建每帧载入一个实际资源。
		resource = ResourceLoader.load(path)
	if resource == null or (path == MAIN and not resource is PackedScene):
		_failed(path, "资源类型或内容错误")
		return
	_resources.append(resource)
	_progress(TASKS[path])
	_finished = _resources.size() == TASKS.size()
	if _finished:
		print("SHANHE_READY ", _resources.size(), "/", TASKS.size())

func _exit_tree() -> void:
	if _worker and _worker.is_started():
		_worker.wait_to_finish()
