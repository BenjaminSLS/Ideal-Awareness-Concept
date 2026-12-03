class_name TrafficControl
extends Node3D
## Randomly assigns stop signs (2-way / all-way) and traffic lights to junctions,
## builds their visuals, runs the light cycle and answers NPC right-of-way queries.

enum Kind { NONE, TWO_WAY, ALL_WAY, LIGHT }
enum Rule { NONE, STOP, GREEN, YELLOW, RED }

const GREEN_T := 8.0
const YELLOW_T := 2.0
const ALL_RED_T := 1.5
const PHASE := GREEN_T + YELLOW_T + ALL_RED_T
const CYCLE := PHASE * 2.0
const STOP_LINE := Config.STOP_LINE    # stop line distance before junction centre
const SIGN_ALONG := Config.ROAD_W * 0.5 + 0.6
const SIGN_SIDE := Config.ROAD_W * 0.5 + 0.8
const P_LIGHT := 0.35
const P_TWO_WAY := 0.30
const P_ALL_WAY := 0.25    # remainder = uncontrolled
const LAMP_COL: Array[Color] = [Color(1, 0.1, 0.1), Color(1, 0.8, 0.1), Color(0.1, 1, 0.25)]

var time := 0.0
var vehicles: Array = []
var nodes := {}      # Vector2i -> {kind, stop_axis, offset}
var _waiting := {}   # Vehicle -> {node, t}
var _lamps: Array = []
var _white := ModelUtils.material(Color(0.92, 0.92, 0.92))
var _grey := ModelUtils.material(Color(0.5, 0.5, 0.54))

func build(rng: RandomNumberGenerator) -> void:
	for i in Config.GRID:
		for j in Config.GRID:
			var n := Vector2i(i, j)
			var links := 0
			for d in Config.DIRS:
				if Config.in_grid(n + d):
					links += 1
			if links < 3:
				continue
			var r := rng.randf()
			var kind := Kind.NONE
			if r < P_LIGHT:
				kind = Kind.LIGHT
			elif r < P_LIGHT + P_TWO_WAY:
				kind = Kind.TWO_WAY
			elif r < P_LIGHT + P_TWO_WAY + P_ALL_WAY:
				kind = Kind.ALL_WAY
			if kind == Kind.NONE:
				continue
			nodes[n] = {"kind": kind, "stop_axis": rng.randi() % 2, "offset": rng.randf() * CYCLE}
			_build_node(n)

# ------------------------------------------------------------ rules
## Axis: 0 = travelling along x, 1 = along z.
static func axis_of(d: Vector2i) -> int:
	return 0 if d.x != 0 else 1

func light_state(n: Vector2i, axis: int) -> int:
	var c: Dictionary = nodes[n]
	var t := fposmod(time + float(c.offset) + (PHASE if axis == 1 else 0.0), CYCLE)
	if t < GREEN_T:
		return Rule.GREEN
	if t < GREEN_T + YELLOW_T:
		return Rule.YELLOW
	return Rule.RED

## Rule for a vehicle approaching junction `n` while travelling in direction `dir`.
func rule_for(n: Vector2i, dir: Vector2i) -> int:
	if not nodes.has(n):
		return Rule.NONE
	var c: Dictionary = nodes[n]
	var axis := axis_of(dir)
	match int(c.kind):
		Kind.ALL_WAY:
			return Rule.STOP
		Kind.TWO_WAY:
			return Rule.STOP if axis == int(c.stop_axis) else Rule.NONE
		Kind.LIGHT:
			return light_state(n, axis)
	return Rule.NONE

func register_wait(v: Vehicle, n: Vector2i) -> void:
	if not _waiting.has(v):
		_waiting[v] = {"node": n, "t": time}

func clear_wait(v: Vehicle) -> void:
	_waiting.erase(v)

## Can a stopped vehicle enter the junction? (box empty, no one closing in, all-way order)
func may_proceed(v: Vehicle, n: Vector2i, _dir: Vector2i) -> bool:
	var c := Config.node_pos(n)
	var all_way := int((nodes[n] as Dictionary).kind) == Kind.ALL_WAY
	var half := Config.ROAD_W * 0.5 + 2.0
	var my_t: float = (_waiting[v] as Dictionary).t if _waiting.has(v) else time
	for o: Vehicle in vehicles:
		if o == v:
			continue
		var rel := Vector2(o.global_position.x, o.global_position.z) - c
		if absf(rel.x) < half and absf(rel.y) < half:
			return false
		var b := o.global_transform.basis
		var fwd := Vector2(-b.z.x, -b.z.z)
		var dist := rel.length()
		var min_speed := 4.0 if all_way else 1.0
		var radius := 12.0 if all_way else 24.0
		if o.speed > min_speed and dist < radius and fwd.dot(-rel / dist) > 0.8:
			return false
		if all_way and _waiting.has(o):
			var w: Dictionary = _waiting[o]
			if w.node == n and (w.t < my_t or (w.t == my_t and o.get_instance_id() < v.get_instance_id())):
				return false
	return true

func _physics_process(dt: float) -> void:
	time += dt
	for l in _lamps:
		var s := light_state(l.node, l.axis)
		if s != l.state:
			l.state = s
			_apply_lamps(l.mats, s)

# ------------------------------------------------------------ visuals
func _build_node(n: Vector2i) -> void:
	var c: Dictionary = nodes[n]
	var kind := int(c.kind)
	for d in Config.DIRS:
		if not Config.in_grid(n - d):
			continue   # nobody approaches from outside the map
		var axis := axis_of(d)
		if kind == Kind.TWO_WAY and axis != int(c.stop_axis):
			continue
		var dv := Vector2(d)
		var p := Config.node_pos(n) - dv * SIGN_ALONG + Config.right_of(dv) * SIGN_SIDE
		var root := Node3D.new()
		root.position = Vector3(p.x, 0.08, p.y)
		root.basis = Config.facing(dv)   # local +Z faces the approaching driver
		add_child(root)
		_stop_line(n, dv)
		if kind == Kind.LIGHT:
			_make_signal(root, n, axis)
		else:
			_make_stop_sign(root, kind == Kind.ALL_WAY)

func _stop_line(n: Vector2i, dv: Vector2) -> void:
	var p := Config.node_pos(n) - dv * STOP_LINE + Config.right_of(dv) * Config.LANE
	var mi := ModelUtils.add_box(self, Vector3(Config.LANE * 1.8, 0.012, 0.35), Vector3(p.x, 0.07, p.y), _white)
	mi.basis = Config.facing(dv)

func _label(parent: Node3D, text: String, size: int, px: float, col: Color, pos: Vector3) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 0
	l.position = pos
	parent.add_child(l)

func _make_stop_sign(root: Node3D, all_way: bool) -> void:
	var pole := CylinderMesh.new()
	pole.top_radius = 0.05
	pole.bottom_radius = 0.05
	pole.height = 2.5
	ModelUtils.add_mesh(root, pole, _grey, Transform3D(Basis.IDENTITY, Vector3(0, 1.25, 0)))
	var oct := CylinderMesh.new()
	oct.top_radius = 0.45
	oct.bottom_radius = 0.45
	oct.height = 0.04
	oct.radial_segments = 8
	oct.rings = 1
	var tilt := Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, PI / 8.0)
	ModelUtils.add_mesh(root, oct, ModelUtils.material(Color(0.8, 0.05, 0.05)), Transform3D(tilt, Vector3(0, 2.3, 0.07)))
	_label(root, "STOP", 96, 0.0035, Color.WHITE, Vector3(0, 2.3, 0.1))
	if all_way:
		ModelUtils.add_box(root, Vector3(0.55, 0.18, 0.02), Vector3(0, 1.78, 0.07), _white)
		_label(root, "ALL WAY", 48, 0.0022, Color.BLACK, Vector3(0, 1.78, 0.09))
	ModelUtils.add_cylinder_collider(root, 0.12, 2.5)

func _make_signal(root: Node3D, n: Vector2i, axis: int) -> void:
	var h := 4.6
	var pole := CylinderMesh.new()
	pole.top_radius = 0.08
	pole.bottom_radius = 0.08
	pole.height = h
	ModelUtils.add_mesh(root, pole, _grey, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.5, 0)))
	ModelUtils.add_box(root, Vector3(0.5, 1.3, 0.35), Vector3(0, 4.3, 0), ModelUtils.material(Color(0.08, 0.08, 0.08)))
	var mats: Array[StandardMaterial3D] = []
	for k in 3:
		var sph := SphereMesh.new()
		sph.radius = 0.14
		sph.height = 0.28
		sph.radial_segments = 12
		sph.rings = 6
		var m := ModelUtils.material(LAMP_COL[k])
		mats.append(m)
		ModelUtils.add_mesh(root, sph, m, Transform3D(Basis.IDENTITY, Vector3(0, 4.72 - 0.42 * k, 0.19)))
	ModelUtils.add_cylinder_collider(root, 0.12, h)
	var l := {"node": n, "axis": axis, "mats": mats, "state": -1}
	_lamps.append(l)
	l.state = light_state(n, axis)
	_apply_lamps(mats, l.state)

func _apply_lamps(mats: Array, state: int) -> void:
	var active := 2
	if state == Rule.RED:
		active = 0
	elif state == Rule.YELLOW:
		active = 1
	for k in 3:
		var on := k == active
		var m: StandardMaterial3D = mats[k]
		m.albedo_color = LAMP_COL[k] if on else LAMP_COL[k] * Color(0.15, 0.15, 0.15, 1.0)
		m.emission_enabled = on
		m.emission = LAMP_COL[k]
		m.emission_energy_multiplier = 3.0
