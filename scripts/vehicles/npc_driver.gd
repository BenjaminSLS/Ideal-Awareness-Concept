class_name NPCDriver
extends RefCounted
## Lane-following AI. Road laws it follows (the same ones the player can violate): keep right,
## obey the posted speed limit, stop at stop signs and red lights, and brake for hazard zones.
## A failsafe puts the car back on its lane if it is knocked off the road or wedged.

const NONE := Vector4i(-99, -99, 0, 0)
const NPC_STEER_RATE := 1.4    # rad/s - NPCs need faster steering than the player to hold lanes
const COMFORT_DECEL := 3.5
const STOP_LINE := Config.STOP_LINE        # keep equal to TrafficControl.STOP_LINE
const STOP_PATIENCE := 12.0    # seconds at a stop sign before it goes anyway
const OFF_LANE_TIME := 5.0     # s off the lane before the failsafe re-places the car

var vehicles: Array = []
var traffic: TrafficControl
var limits: SpeedLimits
var node := Vector2i.ZERO      # junction being approached
var dir := Vector2i(1, 0)
var next := Vector2i(1, 0)
var pace := 0.9                # fraction of the speed limit this driver drives at
var _rng: RandomNumberGenerator
var _cleared := NONE           # approach already cleared to enter
var _wait_t := 0.0
var _stuck := 0.0
var _stuck_limit := 4.0
var _ignore := 0.0
var _off := 0.0

func start(n: Vector2i, d: Vector2i, rng: RandomNumberGenerator) -> void:
	_rng = rng
	node = n
	dir = d
	next = _choose(n, d)
	pace = rng.randf_range(0.85, 0.97)
	_stuck_limit = rng.randf_range(3.0, 5.0)

func _choose(n: Vector2i, d: Vector2i) -> Vector2i:
	var cands: Array[Vector2i] = [d, d, Vector2i(d.y, -d.x), Vector2i(-d.y, d.x)]
	var opts: Array[Vector2i] = []
	for c in cands:
		if Config.in_grid(n + c):
			opts.append(c)
	return opts[_rng.randi() % opts.size()] if not opts.is_empty() else -d

func update(v: Vehicle, dt: float) -> void:
	v.steer_rate = NPC_STEER_RATE
	var pos := Vector2(v.global_position.x, v.global_position.z)
	var d := Vector2(dir)
	var left_dir := Vector2i(dir.y, -dir.x)
	var trig := 0.0
	if next == -left_dir:
		trig = Config.TURN_R + Config.LANE   # right turn: start arc early
	elif next == left_dir:
		trig = Config.TURN_R - Config.LANE
	var ahead := (Config.node_pos(node) - pos).dot(d)
	var limit_ms := (limits.limit_kmh(node, dir) / 3.6) if limits != null else 11.0
	var tgt := pace * limit_ms
	var holding := false

	# ---- stop signs / traffic lights
	var key := Vector4i(node.x, node.y, dir.x, dir.y)
	var rule := TrafficControl.Rule.NONE
	if traffic != null:
		rule = traffic.rule_for(node, dir) as TrafficControl.Rule
	var stop_d := maxf(STOP_LINE + Config.LENGTH * 0.5, trig + 0.3)
	if rule != TrafficControl.Rule.NONE and key != _cleared and ahead > stop_d - 1.5:
		var d_line := ahead - stop_d
		var spd := absf(v.speed)
		var need := spd * spd / (2.0 * maxf(d_line, 0.1))   # decel needed to stop at the line
		match rule:
			TrafficControl.Rule.STOP:
				holding = true
			TrafficControl.Rule.RED:
				holding = need <= 5.5
			TrafficControl.Rule.YELLOW:
				holding = need <= COMFORT_DECEL
		if not holding and (rule == TrafficControl.Rule.RED or rule == TrafficControl.Rule.YELLOW):
			_cleared = key   # too close to stop: commit to crossing
		if holding and rule == TrafficControl.Rule.STOP and spd < 0.4 and d_line < 1.5:
			traffic.register_wait(v, node)
			_wait_t += dt
			if _wait_t > 1.0 and (traffic.may_proceed(v, node, dir) or _wait_t > STOP_PATIENCE):
				_cleared = key
				_wait_t = 0.0
				traffic.clear_wait(v)
				holding = false
		else:
			_wait_t = 0.0
		if holding:
			if d_line <= 0.3:
				tgt = 0.0
			else:
				tgt = minf(tgt, sqrt(2.0 * COMFORT_DECEL * d_line) + 0.3)

	# ---- advance to the next road segment (never while holding at a line)
	if ahead < trig and not holding:
		dir = next
		node += dir
		next = _choose(node, dir)
		d = Vector2(dir)
		ahead = (Config.node_pos(node) - pos).dot(d)
		_cleared = NONE   # a new approach must be judged afresh
	if next != dir and ahead < 30.0 + trig:
		tgt = minf(tgt, 5.0)   # slow for turns

	# ---- steering: pure pursuit along the right-hand lane line
	var p0 := Config.node_pos(node) + Config.right_of(d) * Config.LANE
	var look := clampf(4.0 + absf(v.speed) * 0.8, 5.0, 13.0)
	var tp := p0 + d * ((pos - p0).dot(d) + look)
	var lt := v.global_transform.affine_inverse() * Vector3(tp.x, 0.0, tp.y)
	var alpha := atan2(-lt.x, -lt.z)
	var delta := atan2(2.0 * Config.WHEELBASE * sin(alpha), maxf(lt.length(), 0.1))
	v.steer_input = clampf(delta / v.steer_limit(), -1.0, 1.0)

	# ---- other vehicles: same hazard zones the player sees
	var stop := false
	var ignoring := _ignore > 0.0
	if ignoring:
		_ignore -= dt
		tgt = minf(tgt, 3.0)
	for o: Vehicle in vehicles:
		if o == v or (ignoring and not o.is_player):   # never ignore the player
			continue
		var dp := o.global_position - v.global_position
		if dp.x * dp.x + dp.z * dp.z > 3600.0:
			continue
		if not Geometry2D.intersect_polygons(v.hazard.imm_poly, o.hazard.body_poly).is_empty():
			stop = true
			break
		if not Geometry2D.intersect_polygons(v.hazard.far_poly, o.hazard.body_poly).is_empty():
			tgt = minf(tgt, maxf(o.speed - 1.0, 0.0))

	# ---- throttle / brake
	if stop:
		v.axis = -1.0
	else:
		v.axis = clampf((tgt - v.speed) * 0.8, -1.0, 1.0)
	if v.axis < 0.0 and v.speed < 0.3:
		v.axis = 0.0   # NPCs never reverse

	# ---- deadlock breaker (not while legitimately waiting at a sign/light)
	if absf(v.speed) < 0.3 and not holding:
		_stuck += dt
		if _stuck > _stuck_limit:
			_ignore = 2.5
			_stuck = 0.0
	else:
		_stuck = 0.0

	# ---- failsafe: far off the lane, or wedged off the lane -> back onto the road
	var cross := absf((pos - p0).dot(Config.right_of(d)))
	if cross > 8.0 or (cross > 3.0 and absf(v.speed) < 0.3 and not holding):
		_off += dt
		if _off > OFF_LANE_TIME:
			_off = 0.0
			_recover(v, p0, d, pos)
	else:
		_off = 0.0

func _recover(v: Vehicle, p0: Vector2, d: Vector2, pos: Vector2) -> void:
	var a := clampf((pos - p0).dot(d), -(Config.BLOCK - 14.0), -14.0)
	var q := p0 + d * a
	var dest := Vector3(q.x, 0.0, q.y)
	for o: Vehicle in vehicles:
		if o != v and o.global_position.distance_to(dest) < 9.0:
			return   # spot occupied - try again later
	v.global_position = dest
	v.rotation = Vector3(0.0, atan2(-d.x, -d.y), 0.0)
	v.speed = 0.0
	v.steer = 0.0
	_cleared = NONE
	_stuck = 0.0
