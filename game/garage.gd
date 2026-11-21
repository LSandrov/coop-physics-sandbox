extends "res://sandbox.gd"
## Garage: an enclosed 12 x 10 m room under a 2.4 m ceiling.
##
## A 2.2 m service pit cuts the floor. It is walkable inside, and the only ways
## out are the steel ladder at the north rim or a crate parked under the south
## shelf. The double gate is two hinged leaves: the physgun can pull them and
## they swing on their hinges, and a reset hangs them closed again.
##
## Geometry and props live here; spawn/delete, links, pistol, reset, HUD and the
## LAN roster all come from sandbox.gd.

const ROOM_WIDTH := 12.0
const ROOM_DEPTH := 10.0
const WALL := 0.4
const CEILING := 2.4
const FLOOR_THICK := 0.5

const PIT_X0 := 0.6
const PIT_X1 := 2.8
const PIT_Z0 := -2.4
const PIT_Z1 := 1.8
const PIT_DEPTH := 2.2
const PIT_FLOOR_Y := -2.2
## Ladder: eight solid rungs rising from the pit floor to the north rim. Each
## rise stays under the player's 0.34 m step-up, so walking climbs it.
const LADDER_STEPS := 8
const LADDER_RISE := 0.275
const LADDER_RUN := 0.32
## The south shelf is 1.35 m above the pit floor: too high to jump from the
## floor, but reachable from a crate top and then a short climb out.
const SHELF_TOP := -0.85
const SHELF_DEPTH := 0.45

const GATE_WIDTH := 4.0
const GATE_HEIGHT := 2.15
const GATE_LEAF_WIDTH := 1.98
const GATE_CENTER_Y := 1.08
const GATE_Z := 5.05
const GATE_THICK := 0.12
const GATE_MASS := 14.0

const BOARD_LENGTH := 2.4
const BOARD_WIDTH := 0.8
const BOARD_THICK := 0.16
const BOARD_COUNT := 3
const CRATE_SIZE := 0.85

const FALL_Y := -4.0

const SURFACES := preload("res://materials.gd")

func _build_map() -> void:
	map_id = "garage"
	surfaces = SURFACES.shared()
	var floor := Color("4a525a")
	var concrete := Color("3c474f")
	var pit_tint := Color("242d33")
	# Floor is four slabs around the pit hole, so the hole is a real gap.
	static_box("FloorWest", Vector3(-2.7, -FLOOR_THICK * 0.5, 0), Vector3(6.6, FLOOR_THICK, 10), floor)
	static_box("FloorEast", Vector3(4.4, -FLOOR_THICK * 0.5, 0), Vector3(3.2, FLOOR_THICK, 10), floor)
	static_box("FloorNorth", Vector3(1.7, -FLOOR_THICK * 0.5, -3.7), Vector3(2.2, FLOOR_THICK, 2.6), floor)
	static_box("FloorSouth", Vector3(1.7, -FLOOR_THICK * 0.5, 3.4), Vector3(2.2, FLOOR_THICK, 3.2), floor)
	# Enclosure: four walls and a ceiling whose underside is exactly 2.4 m.
	static_box("NorthWall", Vector3(0, CEILING * 0.5, -5.2), Vector3(ROOM_WIDTH + 0.8, CEILING, WALL), concrete)
	static_box("WestWall", Vector3(-6.2, CEILING * 0.5, 0), Vector3(WALL, CEILING, ROOM_DEPTH + 0.8), concrete)
	static_box("EastWall", Vector3(6.2, CEILING * 0.5, 0), Vector3(WALL, CEILING, ROOM_DEPTH + 0.8), concrete)
	static_box("GateWallWest", Vector3(-4.1, CEILING * 0.5, 5.2), Vector3(4.2, CEILING, WALL), concrete)
	static_box("GateWallEast", Vector3(4.1, CEILING * 0.5, 5.2), Vector3(4.2, CEILING, WALL), concrete)
	static_box("GateHeader", Vector3(0, CEILING - 0.1, 5.2), Vector3(GATE_WIDTH, 0.2, WALL), concrete)
	static_box("Ceiling", Vector3(0, CEILING + WALL * 0.5, 0), Vector3(ROOM_WIDTH + 0.8, WALL, ROOM_DEPTH + 0.8), Color("2f373d"))
	# Gate posts carry the hinges.
	static_box("GatePostWest", Vector3(-2.16, CEILING * 0.5, 5.15), Vector3(0.3, CEILING, 0.5), Color("31393f"))
	static_box("GatePostEast", Vector3(2.16, CEILING * 0.5, 5.15), Vector3(0.3, CEILING, 0.5), Color("31393f"))
	# Pit: four faces and a bottom. The faces stop flush with the floor.
	static_box("PitWestWall", Vector3(PIT_X0 - 0.15, -PIT_DEPTH * 0.5, (PIT_Z0 + PIT_Z1) * 0.5),
			Vector3(0.3, PIT_DEPTH, PIT_Z1 - PIT_Z0 + 0.6), pit_tint)
	static_box("PitEastWall", Vector3(PIT_X1 + 0.15, -PIT_DEPTH * 0.5, (PIT_Z0 + PIT_Z1) * 0.5),
			Vector3(0.3, PIT_DEPTH, PIT_Z1 - PIT_Z0 + 0.6), pit_tint)
	static_box("PitNorthWall", Vector3((PIT_X0 + PIT_X1) * 0.5, -PIT_DEPTH * 0.5, PIT_Z0 - 0.15),
			Vector3(PIT_X1 - PIT_X0 + 0.6, PIT_DEPTH, 0.3), pit_tint)
	static_box("PitSouthWall", Vector3((PIT_X0 + PIT_X1) * 0.5, -PIT_DEPTH * 0.5, PIT_Z1 + 0.15),
			Vector3(PIT_X1 - PIT_X0 + 0.6, PIT_DEPTH, 0.3), pit_tint)
	static_box("PitBottom", Vector3((PIT_X0 + PIT_X1) * 0.5, PIT_FLOOR_Y - 0.25, (PIT_Z0 + PIT_Z1) * 0.5),
			Vector3(PIT_X1 - PIT_X0 + 0.6, 0.5, PIT_Z1 - PIT_Z0 + 0.6), Color("171d21"))
	_build_ladder()
	# South shelf: 1.35 m above the pit floor, a crate turns it into a staircase.
	static_box("PitShelf", Vector3((PIT_X0 + PIT_X1) * 0.5, (PIT_FLOOR_Y + SHELF_TOP) * 0.5, PIT_Z1 - SHELF_DEPTH * 0.5),
			Vector3(1.6, SHELF_TOP - PIT_FLOOR_Y, SHELF_DEPTH), Color("5c6871"))
	# Open shelf unit against the east wall: a back panel, posts and four boards.
	static_box("ShelfBack", Vector3(5.85, 1.1, 1.0), Vector3(0.15, 2.2, 2.8), Color("38434b"))
	for i in 4:
		static_box("ShelfBoard%d" % i, Vector3(5.55, 0.35 + i * 0.5, 1.0), Vector3(0.6, 0.08, 2.8), Color("6e5c43"), "wood")
	static_box("ShelfPostA", Vector3(5.55, 1.1, -0.35), Vector3(0.12, 2.2, 0.12), Color("38434b"))
	static_box("ShelfPostB", Vector3(5.55, 1.1, 2.35), Vector3(0.12, 2.2, 0.12), Color("38434b"))

	# Map props (ids 1..10): car box, workbench, three crates, three boards and
	# the two gate leaves.
	make_prop("car", Vector3(-4.3, 0.67, -2.9), Vector3(1.9, 1.3, 4.2), Color("4f6472"), 45.0, false)
	make_prop("bench", Vector3(4.3, 0.47, -3.4), Vector3(2.0, 0.9, 0.9), Color("8a6f4e"), 18.0, false)
	for spot in [Vector3(-4.6, 0.445, 1.2), Vector3(-3.5, 0.445, 1.2), Vector3(-2.4, 0.445, 1.2)]:
		crates.append(make_prop("crate", spot, Vector3.ONE * CRATE_SIZE, Color("d69a42"), 2.0, true))
	for i in BOARD_COUNT:
		var board := make_prop("board", Vector3(-3.2 + i * 1.2, BOARD_THICK * 0.5 + 0.02, 3.1),
				Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH), Color("b0803c"), 4.0, true)
		board.set_meta("health", BOARD_HITS)
		boards.append(board)
		original_boards.append({
			"id": int(board.get_meta("prop_id")),
			"transform": board.global_transform,
			"size": Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH),
			"tint": Color("b0803c"),
			"mass": 4.0,
			"ccd": true,
		})
	_build_gate()
	guest_spawns = [
		Vector3(3.9, 0.05, 3.6), Vector3(2.2, 0.05, 4.0), Vector3(4.9, 0.05, -1.6),
	]
	map_prop_count = props.size()

func _build_ladder() -> void:
	var x := (PIT_X0 + PIT_X1) * 0.5
	for i in LADDER_STEPS:
		var top_y: float = PIT_FLOOR_Y + float(i + 1) * LADDER_RISE
		var z0: float = PIT_Z0 + float(LADDER_STEPS - 1 - i) * LADDER_RUN
		var z1 := z0 + LADDER_RUN
		var height := top_y - PIT_FLOOR_Y
		static_box("LadderStep%d" % i, Vector3(x, (top_y + PIT_FLOOR_Y) * 0.5, (z0 + z1) * 0.5),
				Vector3(1.3, height, LADDER_RUN), Color("77828b"), "metal")
	# Side rails are visual only, so they never catch a climbing player.
	for side in [-0.72, 0.72]:
		visual_box("LadderRail%d" % int(side * 100), Vector3(x + side, -1.0, PIT_Z0 + 1.28),
				Vector3(0.06, 2.6, 2.56), Color("9aa5ad"), "metal")

## Two leaves, each on a vertical hinge at its outer post. The hinge joint's
## local Z axis is rotated to point up, so a physgun pull swings the leaf.
func _build_gate() -> void:
	var west_post := get_node("GatePostWest")
	var east_post := get_node("GatePostEast")
	for spec in [[-1.0, -2.0, west_post, "West"], [1.0, 2.0, east_post, "East"]]:
		var leaf := make_prop("gate", Vector3(spec[0], GATE_CENTER_Y, GATE_Z),
				Vector3(GATE_LEAF_WIDTH, GATE_HEIGHT, GATE_THICK), Color("55636d"), GATE_MASS, false)
		var hinge := Vector3(spec[1], GATE_CENTER_Y, GATE_Z)
		leaf.set_meta("hinge", hinge)
		var joint := HingeJoint3D.new()
		joint.name = "GateHinge" + str(spec[3])
		joint.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), hinge)
		add_child(joint)
		joint.node_a = joint.get_path_to(spec[2])
		joint.node_b = joint.get_path_to(leaf)

func outside(pos: Vector3) -> bool:
	# The gate leaves swing a little past the wall plane; keep them alive there.
	return pos.y < FALL_Y or pos.x < -6.6 or pos.x > 6.6 or pos.z < -5.6 or pos.z > 6.6

func hint_for(pos: Vector3) -> String:
	if pos.y < -0.1 and pos.x > PIT_X0 - 0.4 and pos.x < PIT_X1 + 0.4 \
			and pos.z > PIT_Z0 - 0.4 and pos.z < PIT_Z1 + 0.4:
		return "Смотровая яма: выберитесь по лестнице или поставьте ящик у полки"
	if pos.z > 3.6:
		return "Ворота на петлях: возьмите створку физпушкой и потяните"
	return ""

func board_recipe() -> Dictionary:
	return {"size": Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH),
		"tint": Color("b0803c"), "mass": 4.0, "ccd": true}

func map_prop_spec(kind: String) -> Dictionary:
	match kind:
		"car":
			return {"size": Vector3(1.9, 1.3, 4.2), "tint": Color("4f6472"), "mass": 45.0, "ccd": false}
		"bench":
			return {"size": Vector3(2.0, 0.9, 0.9), "tint": Color("8a6f4e"), "mass": 18.0, "ccd": false}
		"crate":
			return {"size": Vector3.ONE * CRATE_SIZE, "tint": Color("d69a42"), "mass": 2.0, "ccd": true}
		"gate":
			return {"size": Vector3(GATE_LEAF_WIDTH, GATE_HEIGHT, GATE_THICK),
				"tint": Color("55636d"), "mass": GATE_MASS, "ccd": false}
	return super(kind)
