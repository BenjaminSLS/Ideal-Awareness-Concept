class_name HazardOverlay
extends MeshInstance3D
## Highlights where ANY two vehicles' zones (immediate / far / cone) or bodies overlap.
## Colour = average of the two zone colours, inverted (see HazardSettings.overlap_color).
## Overlaps are always detected; HazardSettings only decides which are drawn (by outermost zone row).
## Violations: cone overlaps never count. Immediate/immediate and immediate/body = 3,
## immediate/far and far/body = 2, far/far = 1.
## Drawn lowest to highest priority (row sum), so the most severe overlap is on top.
## update() returns the NPCs that count as player violations (player and NPC both moving).

const MOVING_SPEED := 0.5   # m/s: slower than this = "still" (never a violation)
const MIN_LEVEL := 1        # lowest overlap severity that counts (2 = ignore far/far)
const Y := 0.17
const BODY := HazardSettings.BODY
const BUCKETS := 7          # row sum 0..5 (cone 0, far 1, immediate 2, body 3)

var _buckets: Array = []
var _show: Array[bool] = [true, true, true]

func _ready() -> void:
	top_level = true
	mesh = ImmediateMesh.new()
	material_override = HazardSettings.material(HazardSettings.Layer.OVERLAP)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	for i in BUCKETS:
		_buckets.append([])

## Rows: 0 cone, 1 far, 2 immediate, 3 body.
static func _level(ra: int, rb: int) -> int:
	if ra == 0 or rb == 0:
		return 0
	if ra == BODY or rb == BODY:
		return 3 if (ra if rb == BODY else rb) == 2 else 2
	return ra + rb - 1

func _pair(az: HazardZones, ra: int, bz: HazardZones, rb: int) -> int:
	if not az.bounds[ra].intersects(bz.bounds[rb]):
		return -1
	var lvl := _level(ra, rb)
	var row := HazardSettings.overlap_row(ra, rb)
	var col := HazardSettings.overlap_color(ra, rb)
	var found := -1
	for poly: PackedVector2Array in Geometry2D.intersect_polygons(az.polys[ra], bz.polys[rb]):
		var tri := Geometry2D.triangulate_polygon(poly)
		if tri.is_empty():
			continue
		found = lvl                    # counted even when the colour is hidden
		if _show[row]:
			(_buckets[ra + rb] as Array).append([poly, tri, col])
	return found

func update(player: Vehicle, vehicles: Array) -> Array:
	var im := mesh as ImmediateMesh
	im.clear_surfaces()
	for b: Array in _buckets:
		b.clear()
	for r in 3:
		_show[r] = HazardSettings.overlap_shown(r)
	var hits: Array = []
	var count := vehicles.size()
	for i in count:
		var a: Vehicle = vehicles[i]
		var az := a.hazard
		for j in range(i + 1, count):
			var b: Vehicle = vehicles[j]
			var bz := b.hazard
			var dp := b.global_position - a.global_position
			var r := az.reach + bz.reach
			if dp.x * dp.x + dp.z * dp.z > r * r:
				continue
			var worst := -1
			for ra in 3:                       # A's zones vs B's zones and body
				if az.polys[ra].size() < 3:
					continue
				for rb in 4:
					if bz.polys[rb].size() >= 3:
						worst = maxi(worst, _pair(az, ra, bz, rb))
			for rb in 3:                       # B's zones vs A's body
				if bz.polys[rb].size() >= 3:
					worst = maxi(worst, _pair(az, BODY, bz, rb))
			if worst >= MIN_LEVEL and (a == player or b == player) \
					and absf(a.speed) > MOVING_SPEED and absf(b.speed) > MOVING_SPEED:
				hits.append(b if a == player else a)
	var open := false
	for w in BUCKETS:
		for it in _buckets[w]:
			if not open:
				im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
				open = true
			HazardZones.add_poly(im, it[0], it[1], Y + 0.002 * w, it[2])
	if open:
		im.surface_end()
	return hits
