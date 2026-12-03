class_name ChaseCamera
extends Camera3D
## Third-person camera, no mouse. Stopped: high and tilted down (road, nearby cars and your car).
## As speed rises: lower, tilted up and looking further ahead (your car stays in frame).
## Follows the car's yaw, sits in front of the car while reversing, and shifts sideways away
## from the turn (turning right -> camera moves left).

const DIST_STOP := 9.5
const DIST_FAST := 7.0
const ELEV_STOP := 0.85      # rad above horizontal (camera looks steeply down)
const ELEV_FAST := 0.50
const AHEAD_STOP := 3.0      # m: look-at point ahead of the car (in the direction of travel)
const AHEAD_FAST := 11.0
const FOV_STOP := 72.0
const FOV_FAST := 80.0
const FAST_SPEED := 14.0     # m/s at which the "fast" view is fully reached
const SPEED_RATE := 2.5      # smoothing of the stopped<->fast blend
const PIVOT_H := 0.8
const SWING_GAIN := 1.0      # rad of sideways orbit per rad of steering (negate to flip the side)
const SWING_RATE := 4.0
const FLIP_RATE := 3.5
const PIVOT_RATE := 25.0
const REVERSE_ON := -0.6     # m/s
const REVERSE_OFF := 0.6

var target: Vehicle
var _sf := 0.0               # 0 = stopped view, 1 = fast view
var _flip := 0.0             # 0 = behind the car, PI = in front of it (reversing)
var _swing := 0.0
var _reversing := false
var _pivot := Vector3.ZERO

func _ready() -> void:
	near = 0.1
	far = 300.0
	make_current()

func set_target(v: Vehicle) -> void:
	target = v
	_pivot = v.global_position + Vector3(0, PIVOT_H, 0)

func _process(dt: float) -> void:
	if target == null:
		return
	var spd := target.speed
	if spd < REVERSE_ON:
		_reversing = true
	elif spd > REVERSE_OFF:
		_reversing = false
	var g := clampf(absf(spd) / FAST_SPEED, 0.0, 1.0)
	_sf = lerpf(_sf, g * g * (3.0 - 2.0 * g), 1.0 - exp(-SPEED_RATE * dt))
	_flip = lerpf(_flip, PI if _reversing else 0.0, 1.0 - exp(-FLIP_RATE * dt))
	var swing_goal := target.steer * SWING_GAIN * clampf(absf(spd) / 8.0, 0.0, 1.0) * (-1.0 if _reversing else 1.0)
	_swing = lerpf(_swing, swing_goal, 1.0 - exp(-SWING_RATE * dt))
	var yaw := target.rotation.y + _flip + _swing
	var elev := lerpf(ELEV_STOP, ELEV_FAST, _sf)
	_pivot = _pivot.lerp(target.global_position + Vector3(0, PIVOT_H, 0), 1.0 - exp(-PIVOT_RATE * dt))
	var back := Vector3(sin(yaw) * cos(elev), sin(elev), cos(yaw) * cos(elev))
	var desired := _pivot + back * lerpf(DIST_STOP, DIST_FAST, _sf)
	var q := PhysicsRayQueryParameters3D.create(_pivot, desired, 1)   # keep out of buildings/trees
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		desired = _pivot + back * maxf(_pivot.distance_to(hit.position) - 0.4, 0.8)
	global_position = desired
	var ahead := Vector3(-sin(yaw), 0.0, -cos(yaw)) * lerpf(AHEAD_STOP, AHEAD_FAST, _sf)
	look_at(_pivot + ahead + Vector3(0, -0.5 * (1.0 - _sf), 0), Vector3.UP)
	fov = lerpf(FOV_STOP, FOV_FAST, _sf)
