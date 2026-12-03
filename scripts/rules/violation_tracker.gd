class_name ViolationTracker
extends Node
## Counts the player's violations. The menu always lists hazard overlaps first.

enum V { HAZARD, SPEEDING, RED_LIGHT, STOP_SIGN, WRONG_SIDE }

const NAMES: Array[String] = ["Hazard zone overlaps", "Speeding", "Ran a red light", "Ran a stop sign", "Wrong side of the road"]
const SPEED_TOL_KMH := 3.0      # allowed over the limit
const SPEED_GRACE := 1.0        # s over the limit before it counts (once per episode)
const WRONG_SIDE_MIN := 0.6     # m past the centre line
const WRONG_SIDE_GRACE := 1.0   # s
const HAZARD_REARM := 1.0       # s without overlap before the same NPC can count again
const STOP_SPEED := 1.0         # m/s: slower than this counts as "stopped"
const APPROACH_LEN := 24.0      # m before a junction where the approach is tracked

var counts: Array[int] = [0, 0, 0, 0, 0]
var limit_kmh := 0              # limit of the road the player is on (0 = off-road)
var player: Vehicle
var traffic: TrafficControl
var limits: SpeedLimits

var _clock := 0.0
var _seen := {}                 # NPC -> time it last overlapped the player
var _speed_t := 0.0
var _speeding := false
var _wrong_t := 0.0
var _wrong := false
var _ap_active := false
var _ap_node := Vector2i.ZERO
var _ap_dir := Vector2i.ZERO
var _ap_min := 0.0
var _ap_rule := -1              # rule in force when the front bumper crossed the stop line

## NPCs currently overlapping the player's hazard areas while both are moving.
func report_overlaps(list: Array) -> void:
	for n in list:
		if _clock - float(_seen.get(n, -99.0)) > HAZARD_REARM:
			counts[V.HAZARD] += 1
		_seen[n] = _clock

func _physics_process(dt: float) -> void:
	if player == null:
		return
	_clock += dt
	var b := player.global_transform.basis
	var fwd := Vector2(-b.z.x, -b.z.z)
	var p := Vector2(player.global_position.x, player.global_position.z)
	_check_speed(dt, p, fwd)
	_check_lane(dt, p, fwd)
	_check_junction(p, fwd)

func _check_speed(dt: float, p: Vector2, fwd: Vector2) -> void:
	limit_kmh = limits.limit_at(p, fwd)
	var kmh := absf(player.speed) * 3.6
	if limit_kmh > 0 and kmh > limit_kmh + SPEED_TOL_KMH:
		_speed_t += dt
		if _speed_t >= SPEED_GRACE and not _speeding:
			_speeding = true
			counts[V.SPEEDING] += 1
	else:
		_speed_t = 0.0
		if limit_kmh == 0 or kmh <= limit_kmh:
			_speeding = false

func _check_lane(dt: float, p: Vector2, fwd: Vector2) -> void:
	var bad := false
	var ax := 0 if absf(fwd.x) > 0.9 else (1 if absf(fwd.y) > 0.9 else -1)
	if ax >= 0 and player.speed > 1.0:
		var B := Config.BLOCK
		var half := Config.ROAD_W * 0.5
		var span := (Config.GRID - 1) * B
		var along := p.x if ax == 0 else p.y
		var across := p.y if ax == 0 else p.x
		var s := signf(fwd.x if ax == 0 else fwd.y)
		var line := clampi(roundi(across / B), 0, Config.GRID - 1)
		var off := across - line * B
		var node_i := roundi(along / B)
		if absf(off) < half and absf(along - node_i * B) > half + 1.5 and along > -half and along < span + half:
			var right := off * s * (1.0 if ax == 0 else -1.0)
			bad = right < -WRONG_SIDE_MIN
	if bad:
		_wrong_t += dt
		if _wrong_t >= WRONG_SIDE_GRACE and not _wrong:
			_wrong = true
			counts[V.WRONG_SIDE] += 1
	else:
		_wrong_t = 0.0
		_wrong = false

func _check_junction(p: Vector2, fwd: Vector2) -> void:
	var B := Config.BLOCK
	var n := Vector2i(clampi(roundi(p.x / B), 0, Config.GRID - 1), clampi(roundi(p.y / B), 0, Config.GRID - 1))
	if not traffic.nodes.has(n):
		_ap_active = false
		return
	var rel := p - Config.node_pos(n)
	var half := Config.ROAD_W * 0.5
	if absf(rel.x) < half and absf(rel.y) < half:   # entered the junction box
		if _ap_active and _ap_node == n:
			var rule := _ap_rule if _ap_rule >= 0 else traffic.rule_for(n, _ap_dir)
			if rule == TrafficControl.Rule.RED:
				counts[V.RED_LIGHT] += 1
			elif rule == TrafficControl.Rule.STOP and _ap_min > STOP_SPEED:
				counts[V.STOP_SIGN] += 1
		_ap_active = false
		return
	var found := false
	for d in Config.DIRS:
		var dv := Vector2(d)
		var a := rel.dot(dv)
		if a < -half and a > -APPROACH_LEN and absf(rel.dot(Config.right_of(dv))) < half and fwd.dot(dv) > 0.6:
			found = true
			if not _ap_active or _ap_node != n or _ap_dir != d:
				_ap_active = true
				_ap_node = n
				_ap_dir = d
				_ap_min = INF
				_ap_rule = -1
			_ap_min = minf(_ap_min, absf(player.speed))
			if _ap_rule < 0 and a + Config.LENGTH * 0.5 >= -TrafficControl.STOP_LINE:
				_ap_rule = traffic.rule_for(n, d)
			break
	if not found:
		_ap_active = false
