class_name HazardOverlay
extends MeshInstance3D
## Highlight where ANY two vehicles' immediate/far zones (or bodies) overlap.
## Yellow = far/far, orange = immediate/far or zone/body, red = immediate/immediate or immediate/body.
## Overlaps are always detected and counted; HazardSettings only decides which colours are drawn.
## The cone zone and ground circle are NOT part of this: they never highlight or count.
## update() returns the NPCs that count as player violations (player and NPC both moving).

const LEVEL_COL := {1: Color(1.0, 0.95, 0.1), 2: Color(1.0, 0.5, 0.0), 3: Color(1.0, 0.05, 0.05)}
const MOVING_SPEED := 0.5   # m/s: slower than this = "still" (never a violation)
const MIN_LEVEL := 1        # lowest overlap severity that counts (2 = ignore far/far)
const Y := 0.16

func _ready() -> void:
	top_level = true
	mesh = ImmediateMesh.new()
	material_override = HazardSettings.material(HazardSettings.Layer.OVERLAP)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0

func update(player: Vehicle, vehicles: Array) -> Array:
	var im := mesh as ImmediateMesh
	im.clear_surfaces()
	var hits: Array = []
	var open := false
	var show := [false, HazardSettings.overlap_shown(1), HazardSettings.overlap_shown(2), HazardSettings.overlap_shown(3)]
	var count := vehicles.size()
	for i in count:
		var a: Vehicle = vehicles[i]
		for j in range(i + 1, count):
			var b: Vehicle = vehicles[j]
			var dp := b.global_position - a.global_position
			var r := a.hazard.reach + b.hazard.reach
			if dp.x * dp.x + dp.z * dp.z > r * r:
				continue
			var az := a.hazard
			var bz := b.hazard
			var worst := 0
			for p in [
					[az.imm_poly, bz.imm_poly, 3], [az.imm_poly, bz.far_poly, 2],
					[az.far_poly, bz.imm_poly, 2], [az.far_poly, bz.far_poly, 1],
					[az.imm_poly, bz.body_poly, 3], [az.far_poly, bz.body_poly, 2],
					[bz.imm_poly, az.body_poly, 3], [bz.far_poly, az.body_poly, 2]]:
				var lvl: int = p[2]
				for poly: PackedVector2Array in Geometry2D.intersect_polygons(p[0], p[1]):
					var tri := Geometry2D.triangulate_polygon(poly)
					if tri.is_empty():
						continue
					worst = maxi(worst, lvl)          # counted even when the colour is hidden
					if not show[lvl]:
						continue
					if not open:
						im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
						open = true
					HazardZones.add_poly(im, poly, tri, Y + 0.01 * lvl, LEVEL_COL[lvl])
			if worst >= MIN_LEVEL and (a == player or b == player) \
					and absf(a.speed) > MOVING_SPEED and absf(b.speed) > MOVING_SPEED:
				hits.append(b if a == player else a)
	if open:
		im.surface_end()
	return hits
