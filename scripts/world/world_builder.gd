class_name WorldBuilder
extends Node3D
## Static world: sky, ground, roads, sidewalks, Kenney buildings/trees, colliders, boundary walls.

const BUILDING_YAW_DEG := 0.0   # rotate buildings if their fronts face away from the road
const BUILDING_SIZE := 12.0
const BUILDING_OFFSET := 10.5   # building centre from block centre (leaves ~3 m of sidewalk to the road)
const TREE_OFFSET := 17.0
const OUTSKIRT_TREES := 90

var _assets: AssetLibrary
var _rng: RandomNumberGenerator

func build(assets: AssetLibrary, rng: RandomNumberGenerator) -> void:
	_assets = assets
	_rng = rng
	_environment()
	_roads()
	_blocks()
	_outskirts()
	_boundary()

func _environment() -> void:
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	add_child(sun)

func _roads() -> void:
	var G := Config.GRID
	var B := Config.BLOCK
	var W := Config.ROAD_W
	var half := W * 0.5
	var span := (G - 1) * B
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	var gs := span + 2.0 * Config.WORLD_MARGIN + 80.0
	pm.size = Vector2(gs, gs)
	ground.mesh = pm
	ground.position = Vector3(span * 0.5, 0, span * 0.5)
	ground.material_override = ModelUtils.material(Color(0.28, 0.5, 0.26))
	add_child(ground)
	var road := ModelUtils.material(Color(0.16, 0.16, 0.18))
	for k in G:
		ModelUtils.add_box(self, Vector3(span + W, 0.06, W), Vector3(span * 0.5, 0.03, k * B), road)
		ModelUtils.add_box(self, Vector3(W, 0.06, span + W), Vector3(k * B, 0.03, span * 0.5), road)
	# dashed centre lines between junctions (one MultiMesh)
	var xfs: Array[Transform3D] = []
	for k in G:
		for s in G - 1:
			var t := half + 3.0
			while t < B - half - 3.0:
				var a := s * B + t
				xfs.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(a, 0.065, k * B)))
				xfs.append(Transform3D(Basis.IDENTITY, Vector3(k * B, 0.065, a)))
				t += 6.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var dm := BoxMesh.new()
	dm.size = Vector3(0.2, 0.01, 3.0)
	mm.mesh = dm
	mm.instance_count = xfs.size()
	for n in xfs.size():
		mm.set_instance_transform(n, xfs[n])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = ModelUtils.material(Color(0.95, 0.85, 0.3))
	add_child(mmi)

func _new_building() -> Node3D:
	var m := _assets.instance(_assets.buildings, _rng)
	if m == null:
		m = Node3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(BUILDING_SIZE, _rng.randf_range(5, 14), BUILDING_SIZE)
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = ModelUtils.material(Color.from_hsv(_rng.randf(), 0.25, 0.85))
		m.add_child(mi)
	var h := ModelUtils.wrap_model(m, BUILDING_SIZE, false, deg_to_rad(BUILDING_YAW_DEG))
	ModelUtils.add_box_collider(h, h.get_meta("fit_size", Vector3(BUILDING_SIZE, 8, BUILDING_SIZE)) as Vector3)
	return h

func _new_tree(height: float) -> Node3D:
	var m := _assets.instance(_assets.trees, _rng)
	if m == null:
		return null
	var t := ModelUtils.wrap_model(m, height, true)
	ModelUtils.add_cylinder_collider(t, 0.45, 3.0)
	return t

func _blocks() -> void:
	var B := Config.BLOCK
	var side := B - Config.ROAD_W
	var walk := ModelUtils.material(Color(0.62, 0.62, 0.6))
	var tree_spots: Array[Vector3] = [
		Vector3.ZERO, Vector3(0, 0, TREE_OFFSET), Vector3(0, 0, -TREE_OFFSET),
		Vector3(TREE_OFFSET, 0, 0), Vector3(-TREE_OFFSET, 0, 0)]
	for i in Config.GRID - 1:
		for j in Config.GRID - 1:
			var c := Vector3((i + 0.5) * B, 0.0, (j + 0.5) * B)
			ModelUtils.add_box(self, Vector3(side, 0.08, side), c + Vector3(0, 0.04, 0), walk)
			for sx in [-1, 1]:
				for sz in [-1, 1]:
					var out := Vector2(sx, 0) if _rng.randf() < 0.5 else Vector2(0, sz)
					var b := _new_building()
					b.position = c + Vector3(sx * BUILDING_OFFSET, 0.08, sz * BUILDING_OFFSET)
					b.rotation.y = atan2(out.x, out.y)   # assumes model front = +Z
					add_child(b)
			for off in tree_spots:
				var t := _new_tree(5.0 if off == Vector3.ZERO else 4.0)
				if t != null:
					t.position = c + off + Vector3(0, 0.08, 0)
					add_child(t)

func _outskirts() -> void:
	if _assets.trees.is_empty():
		return
	var span := (Config.GRID - 1) * Config.BLOCK
	var inner_lo := -Config.ROAD_W - 6.0
	var inner_hi := span + Config.ROAD_W + 6.0
	var lo := -Config.WORLD_MARGIN + 6.0
	var hi := span + Config.WORLD_MARGIN - 6.0
	var placed := 0
	while placed < OUTSKIRT_TREES:
		var x := _rng.randf_range(lo, hi)
		var z := _rng.randf_range(lo, hi)
		if x > inner_lo and x < inner_hi and z > inner_lo and z < inner_hi:
			continue
		var t := _new_tree(_rng.randf_range(4.0, 7.0))
		if t == null:
			return
		t.position = Vector3(x, 0, z)
		add_child(t)
		placed += 1

func _wall(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = center
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	add_child(body)

func _boundary() -> void:
	var span := (Config.GRID - 1) * Config.BLOCK
	var lo := -Config.ROAD_W * 0.5 - Config.WORLD_MARGIN
	var hi := span + Config.ROAD_W * 0.5 + Config.WORLD_MARGIN
	var mid := (lo + hi) * 0.5
	var length := hi - lo + 2.0
	_wall(Vector3(mid, 1.5, lo - 0.5), Vector3(length, 3, 1))
	_wall(Vector3(mid, 1.5, hi + 0.5), Vector3(length, 3, 1))
	_wall(Vector3(lo - 0.5, 1.5, mid), Vector3(1, 3, length))
	_wall(Vector3(hi + 0.5, 1.5, mid), Vector3(1, 3, length))
