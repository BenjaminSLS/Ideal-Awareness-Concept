class_name AssetLibrary
extends RefCounted
## Finds the Kenney .glb/.gltf models anywhere in the project (by file name) and loads them.

const CAR_ALLOW: Array[String] = ["sedan", "sedan-sports", "hatchback-sports", "suv", "suv-luxury", "taxi", "van", "police", "delivery"]
const MODEL_EXTS: Array[String] = ["glb", "gltf"]
const SKIP_DIRS: Array[String] = ["addons"]

var cars: Array[Resource] = []
var buildings: Array[Resource] = []
var trees: Array[Resource] = []

func scan() -> void:
	var files: Array[String] = []
	_find_models("res://", files)
	for p in files:
		var stem := p.get_file().get_basename().to_lower()
		var bucket: Array[Resource]
		if stem in CAR_ALLOW:
			bucket = cars
		elif stem.begins_with("building") and not stem.contains("skyscraper"):
			bucket = buildings
		elif stem.begins_with("tree"):
			bucket = trees
		else:
			continue
		var r := load(p)
		if r != null:
			bucket.append(r)
	print(status_text())

func status_text() -> String:
	var s := "Models loaded - cars: %d, buildings: %d, trees: %d" % [cars.size(), buildings.size(), trees.size()]
	if cars.is_empty() or buildings.is_empty():
		s += "\nWARNING: some models are missing, so placeholder boxes are used. Check the folder layout and that Godot finished importing."
	return s

func instance(list: Array[Resource], rng: RandomNumberGenerator) -> Node3D:
	if list.is_empty():
		return null
	var r := list[rng.randi() % list.size()]
	if r is PackedScene:
		return (r as PackedScene).instantiate() as Node3D
	if r is Mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = r as Mesh
		return mi
	return null

func _find_models(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for sub in d.get_directories():
		if not sub in SKIP_DIRS:
			_find_models(dir_path.path_join(sub), out)
	for f in d.get_files():
		var n := f.trim_suffix(".remap").trim_suffix(".import")
		if n.get_extension().to_lower() in MODEL_EXTS:
			var full := dir_path.path_join(n)
			if not out.has(full):
				out.append(full)
