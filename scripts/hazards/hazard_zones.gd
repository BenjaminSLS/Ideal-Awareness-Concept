class_name HazardZones
extends Node3D
## Per-vehicle hazard areas. All follow the steering angle, are always computed, and are cut like a
## field of view by immovable objects (anything on physics layer 1: buildings, trees, walls, signs).
##  - cone zone      : fan from the bumper to the far distance, between the "full left" and "full right"
##                     paths (steering ramps at a real-car rate). Covers the two zones below.
##  - immediate zone : swept strip along the current steering path, ending on the cone's curve at s_i
##  - far zone       : swept strip from that curve to the cone's far edge
##  - ground circle  : small visual-only disc around the car (hides with the immediate zone)
## Reversing projects everything behind the car.
## The logic polygons (imm_poly, far_poly, cone_poly) are cut by static objects only. The DRAWN
## copies (_d_*) are also cut by other cars, so AI braking and violations are unaffected.

const IMM_REACT := 0.7      # s
const IMM_DECEL := 7.0      # m/s^2
const IMM_MIN := 2.5        # m
const IMM_MARGIN := 0.1
const FAR_REACT := 2.0
const FAR_DECEL := 4.5
const FAR_MIN_EXTRA := 4.0
const FAR_MARGIN := 0.5
const CONE_STEER_RATE := 0.45   # rad/s of road-wheel angle change (real-car rate)
const CONE_MIN_SPEED := 3.0     # m/s used to convert time to distance when slower
const CONE_CAP := 10            # segments along the cone's curved far edge
const CONE_STEP := 1.5          # m between samples along a cone path
const MAX_ARC := 3.2            # rad: longest turn a zone may sweep (keeps shapes simple)
const EXT := 2.5                # m the strips overshoot before the cone trims them
const CIRCLE_R := 2.9
const IMM_Y := 0.14
const FAR_Y := 0.12
const CIRCLE_Y := 0.11
const CONE_Y := 0.10
const NPC_EVERY := 2            # NPC zones rebuild every Nth physics tick (player: every tick)

# Field-of-view clipping
const FOV_CLIP := true          # false = zones ignore obstacles (cheaper)
const CLIP_VEHICLES := true     # drawn zones also stop at other cars (logic zones don't)
const RAY_Y := 0.9              # m above the car's origin
const RAY_GAP := 0.9            # m between neighbouring rays at the far edge
const RAY_MIN := 10
const RAY_MAX := 96
const RAY_TRIGGER := 0.25       # m: hit distance change that makes us look closer
const REFINE_TOL := 0.12        # m: allowed deviation from a straight edge
const REFINE_DEPTH := 5

static var _ray_q: PhysicsRayQueryParameters3D

var imm_poly := PackedVector2Array()
var far_poly := PackedVector2Array()
var cone_poly := PackedVector2Array()
var body_poly := PackedVector2Array()
var _d_cone := PackedVector2Array()   # what is drawn (logic polys also cut by other cars)
var _d_far := PackedVector2Array()
var _d_imm := PackedVector2Array()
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
# ray-cast context (set by _visibility)
var _space: PhysicsDirectSpaceState3D
var _vo := Vector2.ZERO
var _vy := 0.0
var _vf := Vector2.UP
var _vr := 10.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # so visibility toggles apply while paused
	top_level = true                          # polygons are already in world coordinates
	global_transform = Transform3D.IDENTITY   # top_level copies the car's transform - reset it
	_phase = int(get_instance_id() % NPC_EVERY)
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
	var po: bool = get_parent().get("is_player") == true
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
	_fill(_cone_mi, _d_cone, CONE_Y)
	_fill(_far_mi, _d_far, FAR_Y)
	_fill(_imm_mi, _d_imm, IMM_Y)

## `limit` = the car's current maximum road-wheel angle (Vehicle.steer_limit()).
func update(xf: Transform3D, steer: float, speed: float, limit: float) -> void:
	var same := steer == _last_steer and speed == _last_speed and xf == _last_xf
	if _have and same and not _dirty and not CLIP_VEHICLES:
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
	if _have and (not same or CLIP_VEHICLES) and not player_owned and (Engine.get_physics_frames() + _phase) % NPC_EVERY != 0:
		_dirty = true   # NPC: rebuild the zones on its next turn
		return
	_dirty = false
	var physics_ok := Engine.is_in_physics_frame()
	_have = physics_ok   # a build outside a physics frame is unclipped, so redo it on the first tick

	var v := absf(speed)
	var d_imm := maxf(v * IMM_REACT + v * v / (2.0 * IMM_DECEL), IMM_MIN)
	var d_far := maxf(v * FAR_REACT + v * v / (2.0 * FAR_DECEL), d_imm + FAR_MIN_EXTRA)
	var fr := Config.LENGTH * 0.5
	var zf := xf     # zones project in the direction of travel (behind the car while reversing)
	var st := steer
	if speed < -0.1:
		zf = xf * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
		st = -steer
	var lim := maxf(limit, absf(st))
	var k_max := tan(lim) / Config.WHEELBASE
	var s_cap := fr + d_far
	if k_max > 0.001:
		s_cap = minf(s_cap, MAX_ARC / k_max)
	s_cap = maxf(s_cap, fr + 1.5)
	var s_i := minf(fr + d_imm, s_cap)
	var hw_i := Config.WIDTH * 0.5 + IMM_MARGIN
	var hw_f := Config.WIDTH * 0.5 + FAR_MARGIN
	var kc := tan(st) / Config.WHEELBASE
	reach = maxf(s_cap + hw_f + 1.0, CIRCLE_R)

	# cone first: its curves trim the strips
	var cones := _cone_polys(zf, st, v, lim, s_i, s_cap, hw_f + 0.03)
	var c_i: PackedVector2Array = cones[0]
	var c_f: PackedVector2Array = cones[1]
	var imm_p := _best(Geometry2D.intersect_polygons(_arc_poly(zf, kc, fr, s_i + EXT, hw_i), c_i))
	var far_p := PackedVector2Array()
	if s_cap - s_i >= 0.3:
		var strip := _arc_poly(zf, kc, maxf(fr, s_i - 0.5), s_cap + EXT, hw_f)
		far_p = _best(Geometry2D.intersect_polygons(strip, c_f))
		if far_p.size() >= 3:
			far_p = _best(Geometry2D.clip_polygons(far_p, c_i))

	# field-of-view clip against immovable objects (world only)
	if FOV_CLIP and physics_ok:
		var vis := _visibility(zf, xf.origin, c_f, 1)
		if vis.size() >= 3:
			c_f = _best(Geometry2D.intersect_polygons(c_f, vis), 0.0)
			if imm_p.size() >= 3:
				imm_p = _best(Geometry2D.intersect_polygons(imm_p, vis), 0.0)
			if far_p.size() >= 3:
				far_p = _best(Geometry2D.intersect_polygons(far_p, vis), 0.0)

	cone_poly = c_f
	imm_poly = imm_p
	far_poly = far_p
	polys[0] = cone_poly
	polys[1] = far_poly
	polys[2] = imm_poly
	bounds[0] = _bound(cone_poly)
	bounds[1] = _bound(far_poly)
	bounds[2] = _bound(imm_poly)

	# drawn copies: also cut by other cars (logic polygons above stay untouched)
	_d_cone = c_f
	_d_imm = imm_p
	_d_far = far_p
	if FOV_CLIP and CLIP_VEHICLES and physics_ok and c_f.size() >= 3:
		var vv := _visibility(zf, xf.origin, c_f, 3)
		if vv.size() >= 3:
			_d_cone = _best(Geometry2D.intersect_polygons(c_f, vv), 0.0)
			if imm_p.size() >= 3:
				_d_imm = _best(Geometry2D.intersect_polygons(imm_p, vv), 0.0)
			if far_p.size() >= 3:
				_d_far = _best(Geometry2D.intersect_polygons(far_p, vv), 0.0)
	_refill()

# ------------------------------------------------------------ polygon helpers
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

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	var n := p.size()
	for i in n:
		var q := p[(i + 1) % n]
		a += p[i].x * q.y - q.x * p[i].y
	return absf(a) * 0.5

static func _clean(p: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in p:
		if out.is_empty() or out[out.size() - 1].distance_squared_to(q) > 1e-6:
			out.append(q)
	if out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) < 1e-6:
		out.remove_at(out.size() - 1)
	return out

## Largest polygon of a boolean-operation result (empty if none is bigger than min_area).
static func _best(arr: Array, min_area := 0.2) -> PackedVector2Array:
	var best := PackedVector2Array()
	var ba := min_area
	for item in arr:
		var p := _clean(item as PackedVector2Array)
		if p.size() < 3:
			continue
		var a := _area(p)
		if a > ba:
			ba = a
			best = p
	return best

# ------------------------------------------------------------ field of view
## Star-shaped visibility polygon around the car (empty = no clipping needed).
## mask: 1 = world only, 3 = world + other cars.
func _visibility(zf: Transform3D, o3: Vector3, cone: PackedVector2Array, mask: int) -> PackedVector2Array:
	if cone.size() < 3:
		return PackedVector2Array()
	if _ray_q == null:
		_ray_q = PhysicsRayQueryParameters3D.new()
	_ray_q.collision_mask = mask                                      # 1 = world, 3 = world + cars
	_ray_q.exclude = [(get_parent() as CollisionObject3D).get_rid()]  # never block on its own car
	_space = get_world_3d().direct_space_state
	_vo = Vector2(o3.x, o3.z)
	_vy = o3.y + RAY_Y
	_vf = Vector2(-zf.basis.z.x, -zf.basis.z.z).normalized()
	var amin := 10.0
	var amax := -10.0
	var rmax := 0.0
	for p in cone:
		var rel := p - _vo
		var a := _vf.angle_to(rel)
		amin = minf(amin, a)
		amax = maxf(amax, a)
		rmax = maxf(rmax, rel.length())
	_vr = rmax + 1.0
	amin -= 0.04
	amax += 0.04
	var full := (amax - amin) > 3.0
	if full:
		amin = -PI
		amax = PI
	var n := clampi(ceili((amax - amin) * _vr / RAY_GAP), RAY_MIN, RAY_MAX)
	var pts := _cast(amin, amax, n)
	if full:
		pts.remove_at(pts.size() - 1)   # first and last ray are the same direction
		return pts
	var poly := PackedVector2Array([_vo])
	poly.append_array(pts)
	return poly

func _ray(a: float) -> float:
	var dir := _vf.rotated(a)
	_ray_q.from = Vector3(_vo.x, _vy, _vo.y)
	_ray_q.to = Vector3(_vo.x + dir.x * _vr, _vy, _vo.y + dir.y * _vr)
	var hit := _space.intersect_ray(_ray_q)
	if hit.is_empty():
		return _vr
	var p: Vector3 = hit.position
	return maxf(Vector2(p.x, p.z).distance_to(_vo) - 0.03, 0.05)

func _cast(amin: float, amax: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var a0 := amin
	var d0 := _ray(a0)
	pts.append(_vo + _vf.rotated(a0) * d0)
	for i in range(1, n + 1):
		var a1 := lerpf(amin, amax, float(i) / n)
		var d1 := _ray(a1)
		if absf(d1 - d0) > RAY_TRIGGER:
			_refine(pts, a0, d0, a1, d1, 0)
		pts.append(_vo + _vf.rotated(a1) * d1)
		a0 = a1
		d0 = d1
	return pts

## Between two rays: if the edge is not a straight line, cast the middle ray and recurse.
func _refine(pts: PackedVector2Array, a0: float, d0: float, a1: float, d1: float, depth: int) -> void:
	var am := (a0 + a1) * 0.5
	var dm := _ray(am)
	var p0 := _vf.rotated(a0) * d0
	var e := _vf.rotated(a1) * d1 - p0
	var um := _vf.rotated(am)
	var den := um.cross(e)
	var pred := dm
	if absf(den) > 1e-4:
		pred = p0.cross(e) / den   # where the middle ray would hit the straight line p0-p1
	if absf(dm - pred) <= REFINE_TOL:
		return
	if depth + 1 < REFINE_DEPTH:
		_refine(pts, a0, d0, am, dm, depth + 1)
	pts.append(_vo + um * dm)
	if depth + 1 < REFINE_DEPTH:
		_refine(pts, am, dm, a1, d1, depth + 1)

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

## Path sampled at arc lengths `ss` while steering ramps from st0 toward `target` (per_m rad per metre).
func _cone_path(xf: Transform3D, st0: float, target: float, per_m: float, ss: PackedFloat32Array, off: float) -> PackedVector2Array:
	var st := st0
	var th := 0.0
	var x := 0.0
	var z := 0.0
	var prev := 0.0
	var out := PackedVector2Array()
	for s in ss:
		var step: float = s - prev
		prev = s
		var st_new := move_toward(st, target, per_m * step)
		var dth := tan((st + st_new) * 0.5) / Config.WHEELBASE * step
		st = st_new
		var chord := step
		if absf(dth) > 1e-5:
			chord = step * sin(dth * 0.5) / (dth * 0.5)   # exact chord of the arc
		var mid := th + dth * 0.5
		x -= sin(mid) * chord
		z -= cos(mid) * chord
		th += dth
		var w := xf * Vector3(x - cos(th) * off, 0.0, z + sin(th) * off)
		out.append(Vector2(w.x, w.z))
	return out

## [cone out to s_i, cone out to s_cap]. Edges = full-left / full-right paths; the far edge is a curve
## through the end points of the paths in between (lateral offset blends from +hw to -hw).
func _cone_polys(xf: Transform3D, st: float, v: float, lim: float, s_i: float, s_cap: float, hw: float) -> Array:
	var fr := Config.LENGTH * 0.5
	var ss := PackedFloat32Array([fr])
	var n1 := clampi(ceili((s_i - fr) / CONE_STEP), 1, 24)
	for i in range(1, n1 + 1):
		ss.append(lerpf(fr, s_i, float(i) / n1))
	if s_cap - s_i >= 0.3:
		var n2 := clampi(ceili((s_cap - s_i) / CONE_STEP), 1, 24)
		for i in range(1, n2 + 1):
			ss.append(lerpf(s_i, s_cap, float(i) / n2))
	var per_m := CONE_STEER_RATE / maxf(v, CONE_MIN_SPEED)
	var paths: Array[PackedVector2Array] = []
	for j in CONE_CAP + 1:
		var f := float(j) / CONE_CAP
		paths.append(_cone_path(xf, st, lerpf(lim, -lim, f), per_m, ss, lerpf(hw, -hw, f)))
	var out := []
	for idx: int in [n1, ss.size() - 1]:
		var poly := PackedVector2Array()
		var left := paths[0]
		for i in idx + 1:
			poly.append(left[i])
		for j in range(1, CONE_CAP):
			var pj := paths[j]
			poly.append(pj[idx])
		var right := paths[CONE_CAP]
		for i in range(idx, -1, -1):
			poly.append(right[i])
		out.append(poly)
	return out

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
