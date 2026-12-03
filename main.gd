extends Node3D
## Entry point: builds the world, traffic, vehicles, camera, rules and UI.

const SEED := 0   # 0 = different random town/traffic layout every run

var _assets := AssetLibrary.new()
var _traffic: TrafficControl
var _limits: SpeedLimits
var _spawner: VehicleSpawner
var _cam: ChaseCamera
var _overlay: HazardOverlay
var _tracker: ViolationTracker
var _hud: Hud
var _menu: PauseMenu
var _over := false

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	if SEED == 0:
		rng.randomize()
	else:
		rng.seed = SEED
	_assets.scan()
	var world := WorldBuilder.new()
	add_child(world)
	world.build(_assets, rng)
	_traffic = TrafficControl.new()
	add_child(_traffic)
	_traffic.build(rng)
	_limits = SpeedLimits.new()
	add_child(_limits)
	_limits.build(rng)
	_spawner = VehicleSpawner.new()
	add_child(_spawner)
	_traffic.vehicles = _spawner.vehicles
	_spawner.spawn(_assets, rng, _traffic, _limits)
	_spawner.crashed.connect(_on_crash)
	_cam = ChaseCamera.new()
	add_child(_cam)
	_cam.set_target(_spawner.player)
	_overlay = HazardOverlay.new()
	add_child(_overlay)
	_tracker = ViolationTracker.new()
	_tracker.player = _spawner.player
	_tracker.traffic = _traffic
	_tracker.limits = _limits
	add_child(_tracker)
	_hud = Hud.new()
	add_child(_hud)
	_menu = PauseMenu.new()
	_menu.tracker = _tracker
	add_child(_menu)
	_menu.set_status(_assets.status_text())
	_menu.restart_requested.connect(_restart)
	if Config.skip_start_menu:
		_menu.close()
	else:
		_menu.open(true)

func _process(_dt: float) -> void:
	var p := _spawner.player
	_hud.set_speed(roundi(absf(p.speed) * 3.6), _tracker.limit_kmh)
	_tracker.report_overlaps(_overlay.update(p, _spawner.vehicles))

## Any collision involving the player ends the game.
func _on_crash(v: Vehicle, other: Object) -> void:
	var p := _spawner.player
	if _over or (v != p and other != p):
		return
	_over = true
	var veh: Object = other if v == p else v
	if veh is Vehicle:
		_tracker.report_overlaps([veh])   # crashing into a vehicle counts as a hazard overlap
	var msg := "A vehicle crashed into you."
	if v == p:
		msg = "You crashed into another vehicle." if other is Vehicle else "You crashed into an obstacle (building, tree, sign or wall)."
	_menu.game_over(msg)

func _restart() -> void:
	Config.skip_start_menu = true
	get_tree().paused = false
	get_tree().reload_current_scene()
