class_name ModelUtils
extends RefCounted
## Small helpers for building meshes, fitting imported models and adding colliders.

static func material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	return m

static func add_mesh(parent: Node3D, mesh: Mesh, mat: Material, xf: Transform3D = Transform3D.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	parent.add_child(mi)
	return mi

static func add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return add_mesh(parent, bm, mat, Transform3D(Basis.IDENTITY, pos))

static func add_box_collider(parent: Node3D, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position.y = size.y * 0.5
	body.add_child(cs)
	parent.add_child(body)

static func add_cylinder_collider(parent: Node3D, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	cs.shape = cyl
	cs.position.y = height * 0.5
	body.add_child(cs)
	parent.add_child(body)

static func _collect_aabb(n: Node3D, xf: Transform3D, acc: Array) -> void:
	if n is MeshInstance3D:
		var b: AABB = xf * (n as MeshInstance3D).get_aabb()
		if acc.is_empty():
			acc.append(b)
		else:
			acc[0] = (acc[0] as AABB).merge(b)
	for c in n.get_children():
		if c is Node3D:
			_collect_aabb(c, xf * (c as Node3D).transform, acc)

## Scales a model so its longest horizontal side (or height) equals `target` metres,
## centres it on XZ and puts its base at y=0. Footprint is stored in meta "fit_size".
static func wrap_model(model: Node3D, target: float, by_height := false, yaw := 0.0, auto_orient := false) -> Node3D:
	var holder := Node3D.new()
	holder.add_child(model)
	var acc: Array = []
	_collect_aabb(model, Transform3D.IDENTITY, acc)
	if acc.is_empty():
		return holder
	var bb: AABB = acc[0]
	if auto_orient and bb.size.x > bb.size.z:
		yaw += PI * 0.5
	var ref := bb.size.y if by_height else maxf(bb.size.x, bb.size.z)
	var s := target / maxf(ref, 0.001)
	model.basis = Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
	var c := bb.get_center()
	model.position = -(model.basis * Vector3(c.x, bb.position.y, c.z))
	var fit := bb.size * s
	if absf(sin(yaw)) > 0.7:
		fit = Vector3(fit.z, fit.y, fit.x)
	holder.set_meta("fit_size", fit)
	return holder
