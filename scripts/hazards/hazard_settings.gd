class_name HazardSettings
extends RefCounted
## Hazard display settings. Zones and overlaps are ALWAYS active (AI + rules); these only control drawing.
## hidden[who * 3 + row]: who = PLAYER / NPC / OVERLAP, row = CONE / FAR / IMMEDIATE.

enum Layer { IMMEDIATE, FAR, OVERLAP, CIRCLE, CONE }
enum Who { PLAYER, NPC, OVERLAP }
enum Row { CONE, FAR, IMMEDIATE }

const ALPHAS: Array[float] = [0.40, 0.28, 0.85, 0.22, 0.20]
const COLORS: Array[Color] = [
	Color(1.0, 0.2, 0.15), Color(1.0, 0.85, 0.1), Color.WHITE, Color(1.0, 0.2, 0.15), Color(0.2, 0.7, 1.0)]

static var hidden: Array[bool] = [false, false, false, false, false, false, false, false, false]
static var version := 0   # bumped on every change; zones re-apply visibility
static var _mats: Array[StandardMaterial3D] = [null, null, null, null, null]

static func material(i: int) -> StandardMaterial3D:
	if _mats[i] == null:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = (i == Layer.OVERLAP)   # overlap uses per-severity colours
		var c := COLORS[i]
		m.albedo_color = Color(c.r, c.g, c.b, ALPHAS[i])
		_mats[i] = m
	return _mats[i]

static func set_hidden(who: int, row: int, on: bool) -> void:
	hidden[who * 3 + row] = on
	version += 1

static func is_hidden(who: int, row: int) -> bool:
	return hidden[who * 3 + row]

## Vehicle zone layers (who = PLAYER or NPC).
static func is_shown(layer: int, who: int) -> bool:
	match layer:
		Layer.CONE:
			return not is_hidden(who, Row.CONE)
		Layer.FAR:
			return not is_hidden(who, Row.FAR)
		Layer.IMMEDIATE, Layer.CIRCLE:
			return not is_hidden(who, Row.IMMEDIATE)
	return true

## Overlap highlight by severity: 3 = red (immediate), 1-2 = yellow/orange (involve the far zone).
static func overlap_shown(level: int) -> bool:
	return not is_hidden(Who.OVERLAP, Row.IMMEDIATE if level >= 3 else Row.FAR)
