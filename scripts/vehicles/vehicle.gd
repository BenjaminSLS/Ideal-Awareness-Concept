class_name Vehicle
extends CharacterBody3D
## One car. The player and every NPC use exactly this physics; only `controller` differs.
## A controller is any object with `update(vehicle, dt)` that sets `axis` and `steer_input`.

signal collided(other: Object)

const MAX_STEER := 0.55         # rad at standstill
const STEER_RATE := 0.45        # rad/s - progressive steering
const SELF_CENTER_RATE := 0.30  # rad/s, only while moving with no steer key (0 = never)
const STEER_SPEED_REF := 10.0   # steering limit halves at roughly this speed (m/s)
const ACCEL := 2.2
const BRAKE := 6.0
const COAST := 1.0
const MAX_SPEED := 16.0
const MAX_REVERSE := 3.5
const MODEL_YAW_DEG := 0.0      # set 180 if a car model drives backwards
const ANIMATE_WHEELS := true    # false if front wheels pivot oddly

var is_player := false
var controller                  # PlayerInput or NPCDriver
var axis := 0.0                 # -1..1 (W / S)
var steer_input := 0.0          # -1..1 (+1 = left)
var steer := 0.0                # actual wheel angle, rad (+ = left)
var speed := 0.0
var steer_rate := STEER_RATE
var hazard: HazardZones
var _wheels: Array = []         # front wheels: [node, rest basis]
var _backs: Array = []

func _ready() -> void:
	collision_layer = 2   # vehicles
	collision_mask = 3    # world + vehicles
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(Config.WIDTH, 1.4, Config.LENGTH)
	cs.shape = bs
	cs.position.y = 0.7
	add_child(cs)
	hazard = HazardZones.new()
	add_child(hazard)
	hazard.update(global_transform, steer, speed, steer_limit())

func steer_limit() -> float:
	var r := absf(speed) / STEER_SPEED_REF
	return MAX_STEER / (1.0 + r * r)

func set_model(m: Node3D) -> void:
	var holder := ModelUtils.wrap_model(m, Config.LENGTH, false, deg_to_rad(MODEL_YAW_DEG), true)
	add_child(holder)
	_find_wheels(m)
	# auto-detect facing: front wheels must be toward -Z (our forward)
	if not _wheels.is_empty() and not _backs.is_empty():
		var fz := 0.0
		for w in _wheels:
			fz += holder.to_local((w[0] as Node3D).global_position).z
		fz /= _wheels.size()
		var bz := 0.0
		for w in _backs:
			bz += holder.to_local((w as Node3D).global_position).z
		bz /= _backs.size()
		if fz > bz:
			holder.rotation.y += PI
	if not ANIMATE_WHEELS:
		_wheels.clear()

func _find_wheels(n: Node) -> void:
	var nm := String(n.name).to_lower()
	if n is Node3D and nm.contains("wheel"):
		if nm.contains("front"):
			_wheels.append([n, (n as Node3D).basis])
		elif nm.contains("back") or nm.contains("rear"):
			_backs.append(n)
	for c in n.get_children():
		_find_wheels(c)

func _physics_process(dt: float) -> void:
	if controller != null:
		controller.update(self, dt)
	_drive(dt)
	hazard.update(global_transform, steer, speed, steer_limit())
	for w in _wheels:
		(w[0] as Node3D).basis = Basis(Vector3.UP, steer) * (w[1] as Basis)

func _drive(dt: float) -> void:
	if absf(steer_input) > 0.001:
		steer = move_toward(steer, steer_input * steer_limit(), steer_rate * dt)
	elif absf(speed) > 1.0:
		steer = move_toward(steer, 0.0, SELF_CENTER_RATE * dt)
	# stationary with no key: wheels stay where they are
	if axis > 0.0:
		if speed < -0.1:
			speed = move_toward(speed, 0.0, BRAKE * dt)
		else:
			speed = move_toward(speed, MAX_SPEED, ACCEL * axis * (1.0 - 0.6 * maxf(speed, 0.0) / MAX_SPEED) * dt)
	elif axis < 0.0:
		if speed > 0.1:
			speed = move_toward(speed, 0.0, BRAKE * -axis * dt)
		else:
			speed = move_toward(speed, -MAX_REVERSE, ACCEL * 0.6 * -axis * dt)
	else:
		speed = move_toward(speed, 0.0, COAST * dt)
	rotation.y += speed * tan(steer) / Config.WHEELBASE * dt
	var hit := move_and_collide(-global_transform.basis.z * speed * dt)
	if hit:
		var impact := absf(speed)
		speed = 0.0
		if impact > 0.05:
			collided.emit(hit.get_collider())
