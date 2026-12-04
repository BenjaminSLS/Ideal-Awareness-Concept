class_name HazardZones
extends Node3D
## Per-vehicle hazard areas. All follow the steering angle, are always computed, and stop at the
## first immovable object (anything on physics layer 1: buildings, trees, walls, signs).
##  - immediate zone : swept strip ahead of the car (direction of travel)
##  - far zone       : swept strip beyond the immediate zone
##  - cone zone      : fan reaching as far as the far zone between the "full left" and "full right"
##                     paths (steering ramps at a real-car rate). Overlaps are drawn, never counted.
##  - ground circle  : small visual-only disc around the car (hides with the immediate zone)
## Reversing projects everything behind the car.

const IMM_REACT := 0.7      # s
const IMM_DECEL := 7.0      # m/s^2
const IMM_MIN := 2.5        # m
const IMM_MARGIN := 0.1
const FAR_REACT := 2.0
const FAR_DECEL := 4.5
const FAR_MIN_EXTRA := 4.0
const FAR_MARGIN := 0.5
const CONE_CAP := 4             # inner paths forming the curved far edge of the cone
const CONE_STEER_RATE := 0.45   # rad/s of road-wheel angle change (real-car rate)
const CONE_MIN_SPEED := 3.0     # m/s used to convert time to distance when slower
const CONE_MAX_TURN := 1.6      # rad: stop a path once it has turned this far
const CIRCLE_R := 2.9
const IMM_Y := 0.14
const FAR_Y := 0.12
const CIRCLE_Y := 0.11
const CONE_Y := 0.10
const NPC_EVERY := 2            # NPC zones rebuild every Nth physics tick (player: every tick)

# Obstacle clipping
const CLIP_OBSTACLES := true    # false = zones ignore obstacles (cheaper)
const CELL := 1.0               # m, obstacle grid resolution
const GRID_ORIGIN := -(Config.WORLD_MARGIN + 10.0)
const CLIP_PROBE_R := 0.5       # m, sphere used to test a cell
const CLIP_PROBE_Y := 1.0       # m above ground

# Static obstacle cache: 0 = unknown, 1 = free, 2 = blocked. Cleared when a new scene starts.
static var _grid := PackedByteArray()
static var _grid_n := 0
static var _grid_frame := -1
static var _probe_q: PhysicsShapeQueryParameters3D

var imm_poly := PackedVector2Array()
var far_poly := PackedVector2Array()
var cone_poly := PackedVector2Array()
var body_poly := PackedVector2Array()
## Same polygons indexed by HazardSettings.Row (0 cone, 1 far, 2 immediate) + BODY (3), with bounding boxes.
var polys: Array[PackedVector2Array] = [
	PackedVector2Array(), PackedVector2Array(), PackedVector2Array(), PackedVector2Array()]
var bounds: Array[Rect2] = [Rect2(), Rect2(), Rect2(), Rect2()]
var reach := 0.0            # max distance from the car centre to any unclipped zone point (broad-phase)
var player_owned := false
var _imm_mi: MeshInstance3D
var _far_mi: MeshInstance3D
var _cone_mi: MeshInstance3D
var _disc: MeshInstance3D
var _have := false
var _dirty := false
var _phase := 0
var _last_xf := Transform3D.IDENTITY
var _last_steer := 0.0
var _last_speed := 0.0
var _vis_ver := -1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # so visibility toggles apply while paused
	top_level = true                          # polygons are already in world coordinates
	global_transform = Transform3D.IDENTITY   # top_level copies the car's transform - reset it
	_phase = int(get_instance_id() % NPC_EVERY)
	var f := Engine.get_process_frames()
	if f != _grid_frame:                      # a new scene (restart) = new town = fresh cache
		_grid_frame = f
		_grid_n = int(((Config.GRID - 1) * Config.BLOCK + 2.0 * (Config.WORLD_MARGIN + 10.0)) / CELL) + 1
		_grid = PackedByteArray()
		_grid.resize(_grid_n * _grid_n)
	_cone_mi = _make_mi(HazardSettings.Layer.CONE)
	_far_mi = _make_mi(HazardSettings.Layer.FAR)
	_imm_mi = _make_mi(HazardSettings.Layer.IMMEDIATE)
	var cm := CylinderMesh.new()
	cm.top_radius = CIRCLE_R
	cm.bottom_radius = CIRCLE_R
	cm.height = 0.01
	cm.radial_segments = 40
	cm.rings = 1
	_disc = MeshInstance3D.new()
	_disc.mesh = cm
	_disc.material_override = HazardSettings.material(HazardSettings.Layer.CIRCLE)
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_disc)

func _make_mi(layer: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = ImmediateMesh.new()
	mi.material_override = HazardSettings.material(layer)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0   # never frustum-cull: the mesh is rebuilt on change
	add_child(mi)
	return mi

func _process(_dt: float) -> void:
	var po : bool = get_parent().get("is_player") == true
	if _vis_ver == HazardSettings.version and po == player_owned:
		return
	player_owned = po
	_vis_ver = HazardSettings.version
	var who := HazardSettings.Who.PLAYER if po else HazardSettings.Who.NPC
	_imm_mi.visible = HazardSettings.is_shown(HazardSettings.Layer.IMMEDIATE, who)
	_far_mi.visible = HazardSettings.is_shown(HazardSettings.Layer.FAR, who)
	_cone_mi.visible = HazardSettings.is_shown(HazardSettings.Layer.CONE, who)
	_disc.visible = HazardSettings.is_shown(HazardSettings.Layer.CIRCLE, who)
	_refill()

func _refill() -> void:
	_fill(_cone_mi, cone_poly, CONE_Y)
	_fill(_far_mi, far_poly, FAR_Y)
	_fill(_imm_mi, imm_poly, IMM_Y)

## `limit` = the car's current maximum road-wheel angle (Vehicle.steer_limit()).
func update(xf: Transform3D, steer: float, speed: float, limit: float) -> void:
	var same := steer == _last_steer and speed == _last_speed and xf == _last_xf
	if _have and same and not _dirty:
		return   # nothing changed (parked car): keep everything as it is
	_last_steer = steer
	_last_speed = speed
	_last_xf = xf
	player_owned = get_parent().get("is_player") == true

	body_poly = PackedVector2Array()
	for c in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		var w: Vector3 = xf * Vector3(c.x * Config.WIDTH * 0.5, 0, c.z * Config.LENGTH * 0.5)
		body_poly.append(Vector2(w.x, w.z))
	polys[3] = body_poly
	bounds[3] = _bound(body_poly)
	_disc.position = Vector3(xf.origin.x, CIRCLE_Y, xf.origin.z)
	if _have and not same and not player_owned and (Engine.get_physics_frames() + _phase) % NPC_EVERY != 0:
		_dirty = true   # NPC: rebuild the zones on its next turn
		return
	_dirty = false
	_have = true

	var v := absf(speed)
	var d_imm := maxf(v * IMM_REACT + v * v / (2.0 * IMM_DECEL), IMM_MIN)
	var d_far := maxf(v * FAR_REACT + v * v / (2.0 * FAR_DECEL), d_imm + FAR_MIN_EXTRA)
	var fr := Config.LENGTH * 0.5
	reach = maxf(fr + d_far + 1.5, CIRCLE_R)
	var zf := xf     # zones project in the direction of travel (behind the car while reversing)
	var st := steer
	if speed < -0.1:
		zf = xf * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
		st = -steer
	var k := tan(st) / Config.WHEELBASE
	var s_cap := fr + d_far
	if absf(k) > 0.001:
		s_cap = minf(s_cap, 2.6 / absf(k))   # keep the arc simple (< ~150 deg)
	var hw_i := Config.WIDTH * 0.5 + IMM_MARGIN
	var hw_f := Config.WIDTH * 0.5 + FAR_MARGIN
	var s_i := minf(fr + d_imm, s_cap)
	var imm_end := _clip(zf, k, fr, s_i, hw_i)
	imm_poly = _arc_poly(zf, k, fr, imm_end, hw_i)
	far_poly = PackedVector2Array()
	if imm_end >= s_i:   # the far zone only exists if the immediate zone was not cut short
		far_poly = _arc_poly(zf, k, s_i, _clip(zf, k, s_i, s_cap, hw_f), hw_f)
	cone_poly = _cone_poly(zf, st, v, limit, s_cap)
	polys[0] = cone_poly
	polys[1] = far_poly
	polys[2] = imm_poly
	bounds[0] = _bound(cone_poly)
	bounds[1] = _bound(far_poly)
	bounds[2] = _bound(imm_poly)
	_refill()

static func _bound(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var x0 := poly[0].x
	var x1 := x0
	var y0 := poly[0].y
	var y1 := y0
	for p in poly:
		x0 = minf(x0, p.x)
		x1 = maxf(x1, p.x)
		y0 = minf(y0, p.y)
		y1 = maxf(y1, p.y)
	return Rect2(x0, y0, x1 - x0, y1 - y0)

# ------------------------------------------------------------ obstacles
func _blocked(x: float, z: float) -> bool:
	var ix := int(floorf((x - GRID_ORIGIN) / CELL))
	var iz := int(floorf((z - GRID_ORIGIN) / CELL))
	if ix < 0 or iz < 0 or ix >= _grid_n or iz >= _grid_n:
		return true
	var idx := iz * _grid_n + ix
	var c := _grid[idx]
	if c == 0:
		c = _probe(ix, iz)
		if Engine.is_in_physics_frame():   # only trust the physics world during physics frames
			_grid[idx] = c
	return c == 2

func _probe(ix: int, iz: int) -> int:
	if _probe_q == null:
		var sh := SphereShape3D.new()
		sh.radius = CLIP_PROBE_R
		_probe_q = PhysicsShapeQueryParameters3D.new()
		_probe_q.shape = sh
		_probe_q.collision_mask = 1   # world only (buildings, trees, walls, signs)
	_probe_q.transform = Transform3D(Basis.IDENTITY,
		Vector3(GRID_ORIGIN + (ix + 0.5) * CELL, CLIP_PROBE_Y, GRID_ORIGIN + (iz + 0.5) * CELL))
	return 1 if get_world_3d().direct_space_state.intersect_shape(_probe_q, 1).is_empty() else 2

func _any_blocked(xf: Transform3D, k: float, s: float, hw: float) -> bool:
	var c := _pt(xf, k, s, 0.0)
	if _blocked(c.x, c.y):
		return true
	var l := _pt(xf, k, s, hw)
	if _blocked(l.x, l.y):
		return true
	var r := _pt(xf, k, s, -hw)
	return _blocked(r.x, r.y)

## Largest arc length in [s0, s1] reachable by the strip (centre + both edges) before an obstacle.
func _clip(xf: Transform3D, k: float, s0: float, s1: float, hw: float) -> float:
	if not CLIP_OBSTACLES or s1 <= s0:
		return s1
	var step := clampf((s1 - s0) / 30.0, 1.0, 2.0)
	var s := s0
	var last := s0
	while true:
		if _any_blocked(xf, k, s, hw):
			var lo := last
			var hi := s
			for _i in 3:   # refine where the obstacle starts
				var mid := (lo + hi) * 0.5
				if _any_blocked(xf, k, mid, hw):
					hi = mid
				else:
					lo = mid
			return lo
		last = s
		if s >= s1:
			return s1
		s = minf(s + step, s1)
	return s1

# ------------------------------------------------------------ geometry
## World XZ point at arc length s along the path of curvature k, offset sideways by `off` (+ = left).
func _pt(xf: Transform3D, k: float, s: float, off: float) -> Vector2:
	var p := Vector3(0, 0, -s)
	var nrm := Vector3(-1, 0, 0)
	if absf(k) >= 1e-4:
		var a := k * s
		p = Vector3(-(1.0 - cos(a)) / k, 0, -sin(a) / k)
		nrm = Vector3(-cos(a), 0, sin(a))
	var w := xf * (p + nrm * off)
	return Vector2(w.x, w.z)

## Swept strip along the circular path of curvature k, from s0 to s1 metres ahead.
func _arc_poly(xf: Transform3D, k: float, s0: float, s1: float, hw: float) -> PackedVector2Array:
	if s1 - s0 < 0.3:
		return PackedVector2Array()
	var n := clampi(3 + int(ceilf(absf(k) * (s1 - s0) * 8.0)) + int((s1 - s0) / 6.0), 3, 32)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in n + 1:
		var s := lerpf(s0, s1, float(i) / n)
		left.append(_pt(xf, k, s, hw))
		right.append(_pt(xf, k, s, -hw))
	right.reverse()
	left.append_array(right)
	return left

## Path from the car centre to s_end while steering ramps from st0 toward `target` at CONE_STEER_RATE
## (per second of travel at speed v). `off` = sideways offset (+ = left). Stops at obstacles.
func _cone_path(xf: Transform3D, st0: float, target: float, v: float, s_end: float, off: float, n: int) -> PackedVector2Array:
	var fr := Config.LENGTH * 0.5
	var per_m := CONE_STEER_RATE / maxf(v, CONE_MIN_SPEED)   # rad of steering per metre
	var ds := (s_end - fr) / n
	var st := st0
	var th := 0.0
	var x := 0.0
	var z := 0.0
	var out := PackedVector2Array()
	for i in n + 1:
		var step := fr if i == 0 else ds
		st = move_toward(st, target, per_m * step)
		var dth := tan(st) / Config.WHEELBASE * step
		var mid := th + dth * 0.5
		x -= sin(mid) * step
		z -= cos(mid) * step
		th += dth
		var w := xf * Vector3(x - cos(th) * off, 0.0, z + sin(th) * off)
		if CLIP_OBSTACLES and _blocked(w.x, w.z):
			break
		out.append(Vector2(w.x, w.z))
		if absf(th) > CONE_MAX_TURN:
			break
	return out

## Fan between the full-left and full-right paths, with a curved far edge.
func _cone_poly(xf: Transform3D, st: float, v: float, limit: float, s_end: float) -> PackedVector2Array:
	var fr := Config.LENGTH * 0.5
	if s_end - fr < 1.0:
		return PackedVector2Array()
	var n := clampi(ceili((s_end - fr) / 1.5), 6, 28)
	var hw := Config.WIDTH * 0.5
	var poly := _cone_path(xf, st, limit, v, s_end, hw, n)            # left edge, near -> far
	for j in range(1, CONE_CAP):                                      # far edge, left -> right
		var path := _cone_path(xf, st, lerpf(limit, -limit, float(j) / CONE_CAP), v, s_end, 0.0, n)
		if not path.is_empty():
			poly.append(path[path.size() - 1])
	var right := _cone_path(xf, st, -limit, v, s_end, -hw, n)         # right edge, near -> far
	right.reverse()                                                   # far -> near
	poly.append_array(right)
	if poly.size() < 3:
		return PackedVector2Array()
	return poly

func _fill(mi: MeshInstance3D, poly: PackedVector2Array, y: float) -> void:
	var im := mi.mesh as ImmediateMesh
	im.clear_surfaces()
	if not mi.visible or poly.size() < 3:
		return
	var tri := Geometry2D.triangulate_polygon(poly)
	if tri.is_empty():
		return
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	add_poly(im, poly, tri, y, Color.WHITE)
	im.surface_end()

static func add_poly(im: ImmediateMesh, poly: PackedVector2Array, tri: PackedInt32Array, y: float, col: Color) -> void:
	for idx in tri:
		im.surface_set_color(col)
		im.surface_add_vertex(Vector3(poly[idx].x, y, poly[idx].y))
