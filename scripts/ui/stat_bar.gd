extends Control
## Ink-and-gold stat bar with smooth trailing damage bar (fighting-game feel).

var max_value := 100.0
var value := 100.0
var _trail_value := 100.0
var _flash := 0.0
var fill_color := Color("#B24A4A")
var trail_color := Color("#F4E1B2")
var back_color := Color(0.05, 0.05, 0.055, 0.82)
var border_color := Color(0.75, 0.60, 0.36, 0.72)
var display_value := true
var value_text := ""
var _initialized := false

func set_stat(v: float, m: float) -> void:
	var new_max := maxf(m, 0.001)
	var new_val := clampf(v, 0.0, new_max)
	if not _initialized:
		_initialized = true
		_trail_value = new_val
	else:
		if new_val < value:
			_flash = 0.85
		elif new_val > value:
			_trail_value = new_val
	value = new_val
	max_value = new_max
	queue_redraw()

func _process(delta: float) -> void:
	var dirty := false
	if _trail_value > value:
		var speed := maxf(max_value * 0.65, (_trail_value - value) * 3.8)
		_trail_value = maxf(value, _trail_value - speed * delta)
		dirty = true
	elif _trail_value < value:
		_trail_value = value
		dirty = true
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 3.5)
		dirty = true
	if dirty:
		queue_redraw()

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, back_color, true)
	var trail_ratio := clampf(_trail_value / max_value, 0.0, 1.0)
	var ratio := clampf(value / max_value, 0.0, 1.0)
	if trail_ratio > ratio:
		var trail_rect := Rect2(Vector2.ZERO, Vector2(maxf(1.0, r.size.x * trail_ratio), r.size.y))
		draw_rect(trail_rect, trail_color, true)
	if ratio > 0.0:
		var fill_rect := Rect2(Vector2.ZERO, Vector2(maxf(1.0, r.size.x * ratio), r.size.y))
		var col := fill_color.lerp(Color(1.0, 0.96, 0.88), _flash * 0.55)
		draw_rect(fill_rect, col, true)
		# Top gleam keeps the bar tactile instead of flat plastic.
		draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(fill_rect.size.x, maxf(1.0, r.size.y * 0.30))),
			Color(1.0, 1.0, 1.0, 0.22), true)
	draw_rect(r, border_color, false, 1.8)
	if display_value and value_text != "":
		var font := UiTheme.body_font()
		var baseline := size.y * 0.5 + 8.0
		draw_string(font, Vector2(0.0, baseline), value_text, HORIZONTAL_ALIGNMENT_RIGHT,
			size.x - 10.0, 22, Color(0.97, 0.94, 0.88, 0.95))
