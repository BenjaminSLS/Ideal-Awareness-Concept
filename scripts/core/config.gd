class_name Config
extends RefCounted
## Shared constants. Grid node (i, j) sits at world (i * BLOCK, 0, j * BLOCK).

const GRID := 7
const BLOCK := 52.0
const ROAD_W := 12.75              # 1.5 x the old 8.5 m. Everything below derives from this.
const LANE := ROAD_W * 0.25        # centre line -> lane centre
const TURN_R := 7.0                # NPC turn radius (must be > LANE)
const STOP_LINE := ROAD_W * 0.5 + 1.5   # stop line distance before junction centre
const WORLD_MARGIN := 100.0

const LENGTH := 4.4
const WIDTH := 1.9
const WHEELBASE := 2.6

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]

static var skip_start_menu := false   # set by Restart so the start screen isn't shown again

static func node_pos(n: Vector2i) -> Vector2:
	return Vector2(n) * BLOCK

static func in_grid(n: Vector2i) -> bool:
	return n.x >= 0 and n.y >= 0 and n.x < GRID and n.y < GRID

## Right-hand side of a travel direction (x, z).
static func right_of(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)

## Basis whose local -Z points along d (local +Z faces oncoming drivers).
static func facing(d: Vector2) -> Basis:
	return Basis(Vector3.UP, atan2(-d.x, -d.y))
