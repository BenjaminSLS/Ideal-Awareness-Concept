class_name Hud
extends CanvasLayer
## In-game HUD: speedometer (with the current road's limit under it).

var _speed: Label
var _red := false

func _ready() -> void:
	layer = 1
	_speed = Label.new()
	_speed.add_theme_font_size_override("font_size", 34)
	_speed.add_theme_color_override("font_outline_color", Color.BLACK)
	_speed.add_theme_constant_override("outline_size", 8)
	_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_speed)
	_speed.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speed.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_speed.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_speed.offset_right = -30.0
	_speed.offset_bottom = -24.0
	set_speed(0, 0)

func set_speed(kmh: int, limit: int) -> void:
	_speed.text = "%d km/h" % kmh
	if limit > 0:
		_speed.text += "\nlimit %d" % limit
	var over := limit > 0 and kmh > limit + ViolationTracker.SPEED_TOL_KMH
	if over != _red:
		_red = over
		_speed.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3) if over else Color.WHITE)
