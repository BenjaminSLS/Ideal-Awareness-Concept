class_name HazardSettings
extends RefCounted
## Hazard display settings. Zones and overlaps are ALWAYS active (AI + rules); these only control drawing.
## hidden[who * 3 + row]: who = PLAYER / NPC / OVERLAP, row = CONE / FAR / IMMEDIATE.
## An overlap belongs to the outermost zone involved: CONE > FAR > IMMEDIATE.

enum Layer { IMMEDIATE, FAR, OVERLAP, CIRCLE, CONE }
enum Who { PLAYER, NPC, OVERLAP }
enum Row { CONE, FAR, IMMEDIATE }
const BODY := 3   # extra "row" index used for a vehicle's body in overlap tests

const COL_CONE := Color(0.45, 0.30, 1.00)
const COL_FAR := Color(1.00, 0.90, 0.10)
const COL_IMM := Color(1.00, 0.15, 0.15)
const COL_BODY := Color(1.0, 1.0, 1.0)
const ZONE_COLORS: Array[Color] = [COL_CONE, COL_FAR, COL_IMM, COL_BODY]          # by Row (+ BODY)
const LAYER_COLORS: Array[Color] = [COL_IMM, COL_FAR, COL_BODY, COL_IMM, COL_CONE]  # by Layer
const ALPHAS: Array[float] = [0.42, 0.30, 0.90, 0.22, 0.30]                        # by Layer
const PRIORITY: Array[int] = [2, 1, 3, 1, 0]                                       # draw order by Layer

static var hidden: Array[bool] = [false, false, false, false, false, false, false, false, false]
static var version := 0   # bumped on every change; zones re-apply visibility
static var _mats: Array[StandardMaterial3D] = [null, null, null, null, null]

static func material(i: int) -> StandardMaterial3D:
	if _mats[i] == null:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.render_priority = PRIORITY[i]
		m.vertex_color_use_as_albedo = (i == Layer.OVERLAP)   # overlap uses per-pair colours
		var c := LAYER_COLORS[i]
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

## Row (CONE / FAR / IMMEDIATE) an overlap of zone rows a and b is filed under.
static func overlap_row(a: int, b: int) -> int:
	if a == BODY:
		return b
	if b == BODY:
		return a
	return mini(a, b)

static func overlap_shown(row: int) -> bool:
	return not is_hidden(Who.OVERLAP, row)

## Average of both colours, inverted.
static func overlap_color(a: int, b: int) -> Color:
	var c := (ZONE_COLORS[a] + ZONE_COLORS[b]) * 0.5
	return Color(1.0 - c.r, 1.0 - c.g, 1.0 - c.b, 1.0)
