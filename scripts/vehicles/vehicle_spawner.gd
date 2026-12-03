class_name VehicleSpawner
extends Node3D
## Creates the player's car and the NPC cars.

signal crashed(vehicle: Vehicle, other: Object)

const NPC_COUNT := 20

var vehicles: Array = []   # everyone (player + NPCs); shared with AI and traffic control
var npcs: Array = []
var player: Vehicle
var _assets: AssetLibrary
var _rng: RandomNumberGenerator

func spawn(assets: AssetLibrary, rng: RandomNumberGenerator, traffic: TrafficControl, limits: SpeedLimits) -> void:
	_assets = assets
	_rng = rng
	var B := Config.BLOCK
	player = _make(Vector3(12.0, 0.0, 3 * B + Config.LANE), Vector2i(1, 0), true)
	player.name = "Player"
	player.controller = PlayerInput.new()
	var tries := 0
	while npcs.size() < NPC_COUNT and tries < 600:
		tries += 1
		var node := Vector2i(rng.randi() % Config.GRID, rng.randi() % Config.GRID)
		var dir: Vector2i = Config.DIRS[rng.randi() % 4]
		var tgt := node + dir
		if not Config.in_grid(tgt):
			continue
		var d := Vector2(dir)
		var p2 := Config.node_pos(node) + d * rng.randf_range(10.0, B - 10.0) + Config.right_of(d) * Config.LANE
		var pos := Vector3(p2.x, 0.0, p2.y)
		var ok := true
		for o: Vehicle in vehicles:
			if o.position.distance_to(pos) < 14.0:
				ok = false
		if not ok:
			continue
		var n := _make(pos, dir, false)
		n.name = "NPC_%d" % npcs.size()
		var drv := NPCDriver.new()
		drv.vehicles = vehicles
		drv.traffic = traffic
		drv.limits = limits
		drv.start(tgt, dir, rng)
		n.controller = drv
		npcs.append(n)

func _make(pos: Vector3, dir: Vector2i, is_player: bool) -> Vehicle:
	var v := Vehicle.new()
	v.is_player = is_player
	v.position = pos
	v.rotation.y = atan2(-dir.x, -dir.y)
	add_child(v)
	v.set_model(_car_model())
	v.collided.connect(func(other: Object) -> void: crashed.emit(v, other))
	vehicles.append(v)
	return v

func _car_model() -> Node3D:
	var m := _assets.instance(_assets.cars, _rng)
	if m != null:
		return m
	var root := Node3D.new()   # placeholder box if no car models were found
	var bm := BoxMesh.new()
	bm.size = Vector3(1.8, 1.1, 4.2)
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = ModelUtils.material(Color.from_hsv(_rng.randf(), 0.7, 0.8))
	root.add_child(mi)
	return root
