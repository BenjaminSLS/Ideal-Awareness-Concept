class_name SpeedLimits
extends Node3D
## Per-road speed limits (km/h): one limit per road line, with a sign after every junction.

const CHOICES: Array[int] = [30, 40, 50]
const SIGN_ALONG := Config.ROAD_W * 0.5 + 2.6   # metres past the junction centre
const SIGN_SIDE := Config.ROAD_W * 0.5 + 0.8    # metres right of the road centre line

var limits: Array = [[], []]   # limits[axis][line]: axis 0 = road along x (line = row), 1 = along z (line = column)

func build(rng: RandomNumberGenerator) -> void:
	for a in 2:
		for i in Config.GRID:
			limits[a].append(CHOICES[rng.randi() % CHOICES.size()])
	var pole := CylinderMesh.new()
	pole.top_radius = 0.05
	pole.bottom_radius = 0.05
	pole.height = 2.4
	var plate := BoxMesh.new()
	plate.size = Vector3(0.6, 0.8, 0.03)
	var grey := ModelUtils.material(Color(0.5, 0.5, 0.54))
	var white := ModelUtils.material(Color(0.95, 0.95, 0.95))
	for i in Config.GRID:
		for j in Config.GRID:
			var n := Vector2i(i, j)
			for d in Config.DIRS:
				if Config.in_grid(n + d):
					_make_sign(n, d, pole, plate, grey, white)

## Limit for a vehicle leaving junction n in direction d (km/h).
func limit_kmh(n: Vector2i, d: Vector2i) -> int:
	var ax := TrafficControl.axis_of(d)
	return int(limits[ax][n.y if ax == 0 else n.x])

## Limit of the road at world XZ position p (heading fwd); 0 when off-road.
func limit_at(p: Vector2, fwd: Vector2) -> int:
	var B := Config.BLOCK
	var half := Config.ROAD_W * 0.5
	var span := (Config.GRID - 1) * B
	var row := clampi(roundi(p.y / B), 0, Config.GRID - 1)
	var col := clampi(roundi(p.x / B), 0, Config.GRID - 1)
	var on_x := absf(p.y - row * B) < half and p.x > -half and p.x < span + half
	var on_z := absf(p.x - col * B) < half and p.y > -half and p.y < span + half
	if on_x and on_z:
		return int(limits[0][row]) if absf(fwd.x) >= absf(fwd.y) else int(limits[1][col])
	if on_x:
		return int(limits[0][row])
	if on_z:
		return int(limits[1][col])
	return 0

func _make_sign(n: Vector2i, d: Vector2i, pole: Mesh, plate: Mesh, grey: Material, white: Material) -> void:
	var dv := Vector2(d)
	var p := Config.node_pos(n) + dv * SIGN_ALONG + Config.right_of(dv) * SIGN_SIDE
	var root := Node3D.new()
	root.position = Vector3(p.x, 0.08, p.y)
	root.basis = Config.facing(dv)   # local +Z faces the approaching driver
	add_child(root)
	ModelUtils.add_mesh(root, pole, grey, Transform3D(Basis.IDENTITY, Vector3(0, 1.2, 0)))
	ModelUtils.add_mesh(root, plate, white, Transform3D(Basis.IDENTITY, Vector3(0, 2.0, 0)))
	_label(root, "SPEED\nLIMIT", 40, 0.002, Vector3(0, 2.2, 0.025))
	_label(root, str(limit_kmh(n, d)), 120, 0.0035, Vector3(0, 1.88, 0.025))
	ModelUtils.add_cylinder_collider(root, 0.1, 2.4)

func _label(parent: Node3D, text: String, size: int, px: float, pos: Vector3) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = px
	l.modulate = Color.BLACK
	l.outline_size = 0
	l.position = pos
	parent.add_child(l)
