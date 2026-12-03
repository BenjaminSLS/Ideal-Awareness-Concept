class_name PauseMenu
extends CanvasLayer
## Start / pause / game-over menu (Esc). Violations (hazard overlaps always first), the
## Resume / Restart / Quit buttons and the hazard visibility grid appear in ALL menus.

signal restart_requested

const WHO_NAMES: Array[String] = ["1. Player", "2. NPC", "3. Overlap"]
const ROW_NAMES: Array[String] = ["1. Cone", "2. Non-Immediate", "3. Immediate"]

var tracker: ViolationTracker
var _title: Label
var _reason: Label
var _viol: Label
var _resume: Button
var _restart: Button
var _extras: VBoxContainer          # controls + asset status (hidden on the game-over screen)
var _checks: Array = []             # 9 entries, index who * 3 + row (null = n/a cell)
var _status: Label
var _over := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # keep working while the game is paused
	layer = 20
	_build()
	hide()

func set_status(text: String) -> void:
	_status.text = text

func open(start_screen := false) -> void:
	_title.text = "Town Driver" if start_screen else "Paused"
	_resume.text = "Start driving" if start_screen else "Resume"
	_sync()
	show()
	get_tree().paused = true
	_resume.grab_focus()

func close() -> void:
	hide()
	get_tree().paused = false

func game_over(reason: String) -> void:
	_over = true
	_title.text = "Game over"
	_reason.text = reason
	_reason.show()
	_resume.hide()
	_extras.hide()
	_sync()
	show()
	get_tree().paused = true
	_restart.grab_focus()

func _unhandled_input(e: InputEvent) -> void:
	if _over:
		return
	if e.is_action_pressed("ui_cancel"):
		if visible:
			close()
		else:
			open(false)
		get_viewport().set_input_as_handled()

# ------------------------------------------------------------ UI construction
func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 560)
	margin.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	_title = _label(box, "", 30)
	_reason = _label(box, "", 18)
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.custom_minimum_size.x = 520
	_reason.hide()
	box.add_child(HSeparator.new())
	_label(box, "Violations", 22)
	_viol = _label(box, "", 18)
	box.add_child(HSeparator.new())

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_resume = _button(row, "", close)
	_restart = _button(row, "Restart game", func() -> void: restart_requested.emit())
	_button(row, "Quit", func() -> void: get_tree().quit())
	box.add_child(HSeparator.new())

	_label(box, "Hide hazard zones (hidden zones stay active)", 22)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 24)
	box.add_child(grid)
	_label(grid, "", 16)
	for w in WHO_NAMES:
		var h := _label(grid, w, 16)
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_checks.resize(9)
	for r in 3:
		_label(grid, ROW_NAMES[r], 16)
		for w in 3:
			if w == HazardSettings.Who.OVERLAP and r == HazardSettings.Row.CONE:
				var na := _label(grid, "n/a", 14)   # the cone never creates overlaps
				na.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				continue
			var c := CheckBox.new()
			c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			c.tooltip_text = "Hide %s - %s" % [WHO_NAMES[w], ROW_NAMES[r]]
			c.toggled.connect(func(on: bool) -> void: HazardSettings.set_hidden(w, r, on))
			grid.add_child(c)
			_checks[w * 3 + r] = c
	var note := _label(box, "Cone: where a car could be, within the same time as its other zones, if it turns left or right (never a violation). Overlap rows: Non-Immediate = yellow/orange, Immediate = red. Overlap changes apply once you resume.", 14)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 520
	box.add_child(HSeparator.new())

	_extras = VBoxContainer.new()
	_extras.add_theme_constant_override("separation", 8)
	box.add_child(_extras)
	_label(_extras, "Controls", 22)
	_label(_extras, "W - accelerate     S - brake / reverse\nA / D - steer (wheels turn gradually and stay turned)\nThe camera follows the car and shifts away from the turn\nEsc - open / close this menu", 16)
	_extras.add_child(HSeparator.new())
	_status = _label(_extras, "", 14)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 520

func _label(parent: Control, text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l

func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

# ------------------------------------------------------------ state
func _sync() -> void:
	for i in 9:
		if _checks[i] != null:
			(_checks[i] as CheckBox).set_pressed_no_signal(HazardSettings.hidden[i])
	if tracker == null:
		return
	# Hazard overlaps are always first (even at 0); the others appear once they have happened.
	var lines := PackedStringArray()
	for k in ViolationTracker.NAMES.size():
		if k == ViolationTracker.V.HAZARD or tracker.counts[k] > 0:
			lines.append("%s: %d" % [ViolationTracker.NAMES[k], tracker.counts[k]])
	_viol.text = "\n".join(lines)
