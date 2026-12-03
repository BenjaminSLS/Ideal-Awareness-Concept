class_name HazardZones
extends Node3D
## Per-vehicle hazard areas. All curve with the steering angle and are always computed.
##  - immediate zone : swept strip ahead of the car (direction of travel)
##  - far zone       : swept strip beyond the immediate zone
##  - cone zone      : fan reaching as far as the far zone, between the "full left" and "full right"
##                     paths (steering ramps at a real-car rate). Visual only: never an overlap,
##                     violation or NPC braking trigger.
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
const CONE_STEPS := 24
const CONE_CAP := 6             # segments in the curved far edge of the cone
const CONE_STEER_RATE := 0.45   # rad/s of road-wheel angle change (real-car rate)
const CONE_MIN_SPEED := 3.0     # m/s used to convert time to distance when slower
const CONE_MAX_TURN := 1.6      # rad: stop a path once it has turned this far (keeps it simple)
const CIRCLE_R := 2.9
const IMM_Y := 0.14
const FAR_Y := 0.12
const CIRCLE_Y := 0.11
const CONE_Y := 0.10

var imm_poly := PackedVector2Array()
var far_poly := PackedVector2Array()
var cone_poly := PackedVector2Array()   # display only
var body_poly := PackedVector2Array()
var reach := 0.0            # max distance from the car centre to any overlap zone point
var player_owned := false
var _imm_mi: MeshInstance3D
var _far_mi: MeshInstance3D
var _cone_mi: MeshInstance3D
var _disc: MeshInstance3D
var _have := false
var _last_xf := Transform3D.IDENTITY
var _last_steer := 0.0
var _last_speed := 0.0
var _vis_ver := -1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # so visibility toggles apply while paused
	top_level = true                          # polygons are already in world coordinates
	global_transform = Transform3D.IDENTITY   # top_level copies the car's transform - reset it
	var p := get_parent()
	player_owned = p != null and p.get("is_player") == true
	_cone_mi = _make_mi(HazardSettings.Layer.CONE)
	_far_mi = _make_mi(HazardSettings.Layer.FAR)
	_imm_mi = _make_mi(HazardSettings.Layer.IMMEDIATE)
	var cm := CylinderMesh.new()
	cm.top_radius = CIRCLE_R
	cm.bottom_radius = CIRCLE_R
	cm.height = 0.01
	cm.radial_segments = 32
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
	if _vis_ver == HazardSettings.version:
		return
	_vis_ver = HazardSettings.version
	var who := HazardSettings.Who.PLAYER if player_owned else HazardSettings.Who.NPC
	_imm_mi.visible = HazardSettings.is_shown(HazardSettings.Layer.IMMEDIATE, who)
	_far_mi.visible = HazardSettings.is_shown(HazardSettings.Layer.FAR, who)
	_cone_mi.visible = HazardSettings.is_shown(HazardSettings.Layer.CONE, who)
	_disc.visible = HazardSettings.is_shown(HazardSettings.Layer.CIRCLE, who)

## `limit` = the car's current maximum road-wheel angle (Vehicle.steer_limit()).
func update(xf: Transform3D, steer: float, speed: float, limit: float) -> void:
	if _have and steer == _last_steer and speed == _last_speed and xf == _last_xf:
		return   # nothing changed (parked car): keep everything as it is
	_have = true
	_last_steer = steer
	_last_speed = speed
	_last_xf = xf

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
	imm_poly = _arc_poly(zf, st, fr, fr + d_imm, Config.WIDTH * 0.5 + IMM_MARGIN)
	far_poly = _arc_poly(zf, st, fr + d_imm, fr + d_far, Config.WIDTH * 0.5 + FAR_MARGIN)
	cone_poly = _cone_poly(zf, st, v, limit, fr + d_far)
	body_poly = PackedVector2Array()
	for c in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		var w: Vector3 = xf * Vector3(c.x * Config.WIDTH * 0.5, 0, c.z * Config.LENGTH * 0.5)
		body_poly.append(Vector2(w.x, w.z))
	_disc.position = Vector3(xf.origin.x, CIRCLE_Y, xf.origin.z)
	_fill(_cone_mi, cone_poly, CONE_Y)
	_fill(_far_mi, far_poly, FAR_Y)
	_fill(_imm_mi, imm_poly, IMM_Y)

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

## Swept strip along the circular path implied by the steering angle, from s0 to s1 metres ahead.
func _arc_poly(xf: Transform3D, steer: float, s0: float, s1: float, hw: float) -> PackedVector2Array:
	var k := tan(steer) / Config.WHEELBASE
	if absf(k) > 0.001:
		s1 = minf(s1, 2.6 / absf(k))   # keep the arc simple (< ~150 deg)
	if s1 - s0 < 0.3:
		return PackedVector2Array()
	var n := clampi(2 + int(ceilf(absf(k) * (s1 - s0) * 6.0)) + int((s1 - s0) / 10.0), 3, 24)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in n + 1:
		var s := lerpf(s0, s1, float(i) / n)
		left.append(_pt(xf, k, s, hw))
		right.append(_pt(xf, k, s, -hw))
	right.reverse()
	left.append_array(right)
	return left

## Path from the front bumper to s_end while steering ramps from st0 toward `target`
## at CONE_STEER_RATE (per second of travel at speed v). `off` = sideways offset (+ = left).
func _cone_path(xf: Transform3D, st0: float, target: float, v: float, s_end: float, off: float) -> PackedVector2Array:
	var fr := Config.LENGTH * 0.5
	var per_m := CONE_STEER_RATE / maxf(v, CONE_MIN_SPEED)   # rad of steering per metre
	var ds := (s_end - fr) / CONE_STEPS
	var st := st0
	var th := 0.0
	var x := 0.0
	var z := 0.0
	var out := PackedVector2Array()
	for i in CONE_STEPS + 1:
		var step := fr if i == 0 else ds
		st = move_toward(st, target, per_m * step)
		var dth := tan(st) / Config.WHEELBASE * step
		var mid := th + dth * 0.5
		x -= sin(mid) * step
		z -= cos(mid) * step
		th += dth
		var w := xf * Vector3(x - cos(th) * off, 0.0, z + sin(th) * off)
		out.append(Vector2(w.x, w.z))
		if absf(th) > CONE_MAX_TURN:
			break
	return out

## Fan between the full-left and full-right paths, with a curved far edge.
func _cone_poly(xf: Transform3D, st: float, v: float, limit: float, s_end: float) -> PackedVector2Array:
	var hw := Config.WIDTH * 0.5
	var poly := _cone_path(xf, st, limit, v, s_end, hw)            # left edge, near -> far
	for j in range(1, CONE_CAP):                                   # far edge, left -> right
		var path := _cone_path(xf, st, lerpf(limit, -limit, float(j) / CONE_CAP), v, s_end, 0.0)
		poly.append(path[path.size() - 1])
	var right := _cone_path(xf, st, -limit, v, s_end, -hw)         # right edge, near -> far
	right.reverse()                                                # far -> near
	poly.append_array(right)
	return poly

func _fill(mi: MeshInstance3D, poly: PackedVector2Array, y: float) -> void:
	var im := mi.mesh as ImmediateMesh
	im.clear_surfaces()
	if poly.size() < 3:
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
