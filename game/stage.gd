extends "res://sandbox.gd"
## Stage 4 yard: a pit cuts the floor in two, so the far deck is reachable only
## by laying a board across the gap. Crates are still needed for the ledge.
##
## Shared sandbox behaviour (props, spawn/delete, links, pistol, reset, HUD and
## the LAN-facing roster) now lives in sandbox.gd. This script owns only the
## yard's geometry, its eight map props and its touch hints.
##
## The map is twice as wide: the east wing carries a ramp up to a concrete
## mezzanine with cover underneath and a sunken backyard behind it. The pit and
## the ledge are untouched and span the whole width, so the bridge and the crate
## climb stay exactly as hard as before.
##
## Surfaces come from materials.gd: five shared materials, eight procedural
## textures, generated once when the scene starts and shared by every box.

const SURFACES := preload("res://materials.gd")

const CRATE_SIZE := 0.85
const LEDGE_HEIGHT := 1.75
const PIT_NEAR := 6.0
const PIT_FAR := 10.4
const PIT_DEPTH := 2.5
const BOARD_LENGTH := 5.2
const BOARD_WIDTH := 0.8
const BOARD_THICK := 0.16
const BOARD_COUNT := 3
const SUPPORT_HEIGHT := 1.1
## Below the sunken backyard (-1.2) but above the pit floor: a fall into the pit
## still respawns, standing in the backyard never does.
const FALL_Y := -2.5
## West wing keeps its 14 m footprint; the east wing doubles it.
const YARD_CENTER_X := 6.7
const YARD_WIDTH := 27.4
const YARD_EAST := 20.4
const MEZZ_X0 := 11.75
const MEZZ_X1 := 16.4
const MEZZ_Z0 := -7.7
const MEZZ_Z1 := -1.4
const MEZZ_HEIGHT := 2.6
const MEZZ_THICK := 0.4
const RAMP_ANGLE := 30.0
const RAMP_LENGTH := 5.2
const RAMP_THICK := 0.3
const RAMP_WIDTH := 2.2
## Where the ramp's top surface meets the yard floor: 2.6 m of rise at 30 deg.
const RAMP_LOW_X := 7.23
const BACKYARD_TOP := -1.2
const BACKYARD_X0 := 16.4
const BACKYARD_X1 := 20.2
const BACKYARD_Z1 := 0.6

func _build_map() -> void:
	map_id = "yard"
	surfaces = SURFACES.shared()
	var concrete := Color("435766")
	static_box("Floor", Vector3(0, -0.25, -1), Vector3(14, 0.5, 14), concrete)
	# East wing: same floor level, so the yard doubles in width without a step.
	# It stops at BACKYARD_X0, where the ground drops into the sunken backyard.
	static_box("EastFloor", Vector3(11.7, -0.25, -1), Vector3(BACKYARD_X0 - 7.0, 0.5, 14), concrete)
	static_box("FarDeck", Vector3(YARD_CENTER_X, -0.25, 12.4), Vector3(YARD_WIDTH, 0.5, 4), Color("4a6b63"))
	static_box("BackWall", Vector3(YARD_CENTER_X, 2.5, -8), Vector3(YARD_WIDTH, 5, 0.4), concrete)
	static_box("FarWall", Vector3(YARD_CENTER_X, 2.5, 14.4), Vector3(YARD_WIDTH, 5, 0.4), concrete)
	static_box("LeftWall", Vector3(-7, 2.5, 3.2), Vector3(0.4, 5, 22.4), concrete)
	static_box("EastWall", Vector3(YARD_EAST, 2.5, 3.2), Vector3(0.4, 5, 22.4), concrete)
	# The open south edge (z < -8) stays the drop zone for thrown crates.
	static_box("Ledge", Vector3(0, LEDGE_HEIGHT / 2, -6), Vector3(7, LEDGE_HEIGHT, 3.6), Color("15837d"))
	# Pit interior: two vertical faces plus a bottom, so the gap reads as a hole.
	# It spans the full new width, so the east wing cannot walk around it.
	var pit_tint := Color("26333d")
	static_box("PitNearWall", Vector3(YARD_CENTER_X, -0.5 - PIT_DEPTH / 2, PIT_NEAR), Vector3(YARD_WIDTH, PIT_DEPTH, 0.3), pit_tint)
	static_box("PitFarWall", Vector3(YARD_CENTER_X, -0.5 - PIT_DEPTH / 2, PIT_FAR), Vector3(YARD_WIDTH, PIT_DEPTH, 0.3), pit_tint)
	static_box("PitBottom", Vector3(YARD_CENTER_X, -0.5 - PIT_DEPTH - 0.25, (PIT_NEAR + PIT_FAR) * 0.5), Vector3(YARD_WIDTH, 0.5, PIT_FAR - PIT_NEAR), Color("1a242b"))
	# Thin painted strips mark both rims; visual only, so they cannot trip a walker.
	visual_box("NearRim", Vector3(YARD_CENTER_X, 0.006, PIT_NEAR - 0.16), Vector3(YARD_WIDTH, 0.012, 0.32), Color("c9c04a"), "metal")
	visual_box("FarRim", Vector3(YARD_CENTER_X, 0.006, PIT_FAR + 0.16), Vector3(YARD_WIDTH, 0.012, 0.32), Color("c9c04a"), "metal")
	_build_east_wing()
	for spot in [Vector3(0, 0, 0), Vector3(-2, 0, -1), Vector3(2.4, 0, 1)]:
		crates.append(make_prop("crate", spot + Vector3.UP * (CRATE_SIZE / 2 + 0.02),
				Vector3.ONE * CRATE_SIZE, Color("d69a42"), 2.0, true))
	# Three boards lie along the west wall, clear of every spawn point.
	for i in BOARD_COUNT:
		var board := make_prop("board", Vector3(-4.8 + i * 1.2, BOARD_THICK / 2 + 0.02, 3.2),
				Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH), Color("b0803c"), 5.0, true)
		board.set_meta("health", BOARD_HITS)
		boards.append(board)
		original_boards.append({
			"id": int(board.get_meta("prop_id")),
			"transform": board.global_transform,
			"size": Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH),
			"tint": Color("b0803c"),
			"mass": 5.0,
			"ccd": true,
		})
	# Two movable supports (pedestals) on the east side.
	for spot in [Vector3(4.4, SUPPORT_HEIGHT / 2 + 0.02, 3.4), Vector3(4.4, SUPPORT_HEIGHT / 2 + 0.02, 1.6)]:
		supports.append(make_prop("support", spot, Vector3(0.9, SUPPORT_HEIGHT, 0.7), Color("8a6f4e"), 8.0, false))
	# Spawn ring for the three LAN guests; the host keeps the scene's Player spot.
	# All four stand ~2 m apart in the near-west yard, clear of boards, crates and
	# the pit rim, so nobody starts inside a prop or another player.
	guest_spawns = [
		Vector3(1.0, 0.05, 4.6), Vector3(3.0, 0.05, 3.2), Vector3(1.2, 0.05, 2.2),
	]
	map_prop_count = props.size()

## East wing: ramp, mezzanine with cover underneath, sunken backyard behind it.
## Every piece goes through static_box()/visual_box(), so there is one geometry
## path for walls, platforms and stairs.
func _build_east_wing() -> void:
	var concrete := Color("435766")
	var mezz_tint := Color("4a6273")
	var mezz_center_x := (MEZZ_X0 + MEZZ_X1) * 0.5
	var mezz_center_z := (MEZZ_Z0 + MEZZ_Z1) * 0.5
	# Second floor: 2.6 m up, 2.2 m of headroom underneath for the cover below.
	static_box("Mezzanine", Vector3(mezz_center_x, MEZZ_HEIGHT - MEZZ_THICK * 0.5, mezz_center_z),
			Vector3(MEZZ_X1 - MEZZ_X0, MEZZ_THICK, MEZZ_Z1 - MEZZ_Z0), mezz_tint)
	# Ramp: one rotated box. Its top surface runs from the yard floor at
	# RAMP_LOW_X up to the mezzanine lip, 30 deg, well inside the walk limit.
	var angle := deg_to_rad(RAMP_ANGLE)
	var along := Vector3(cos(angle), sin(angle), 0.0)
	var normal := Vector3(-sin(angle), cos(angle), 0.0)
	var ramp_base := Vector3(RAMP_LOW_X, 0.01, mezz_center_z)
	var ramp_center: Vector3 = ramp_base + along * (RAMP_LENGTH * 0.5) - normal * (RAMP_THICK * 0.5)
	static_box("Ramp", ramp_center, Vector3(RAMP_LENGTH, RAMP_THICK, RAMP_WIDTH),
			Color("5a6c58"), "concrete", Basis(Vector3.BACK, angle))
	# Cover under the mezzanine: a low wall and two columns, all above head height
	# of a crouching lane and clear of the ramp landing.
	static_box("CoverWall", Vector3(13.2, 0.45, -2.1), Vector3(3.4, 0.9, 0.35), Color("4c6270"))
	static_box("ColumnA", Vector3(12.0, 1.1, -7.25), Vector3(0.45, 2.2, 0.45), Color("3d5361"))
	static_box("ColumnB", Vector3(16.15, 1.1, -7.25), Vector3(0.45, 2.2, 0.45), Color("3d5361"))
	# Backyard: a sunken courtyard east of the mezzanine, 1.2 m down, with a
	# three-step exit onto the yard walkway.
	static_box("BackyardFloor", Vector3(18.3, BACKYARD_TOP - 0.25, -3.7),
			Vector3(BACKYARD_X1 - BACKYARD_X0, 0.5, 8.6), Color("3d4f5c"))
	static_box("BackyardWalk", Vector3(18.3, -0.725, 3.3), Vector3(3.8, 1.45, 5.4), concrete)
	static_box("RetainWest", Vector3(BACKYARD_X0, -0.775, -3.7), Vector3(0.3, 0.95, 8.6), concrete)
	for step in 3:
		var top := BACKYARD_TOP + 0.3 * float(3 - step)
		var bottom := BACKYARD_TOP - 0.05
		static_box("Step%d" % step, Vector3(18.3, (top + bottom) * 0.5, 0.375 - 0.45 * float(step)),
				Vector3(1.5, top - bottom, 0.45), Color("4c5f6b"))
	# Painted lip along the mezzanine edges so the drop reads from the yard.
	visual_box("MezzEdgeSouth", Vector3(mezz_center_x, MEZZ_HEIGHT + 0.006, MEZZ_Z1 - 0.14),
			Vector3(MEZZ_X1 - MEZZ_X0, 0.012, 0.28), Color("c9c04a"), "metal")
	visual_box("MezzEdgeEast", Vector3(MEZZ_X1 - 0.14, MEZZ_HEIGHT + 0.006, mezz_center_z),
			Vector3(0.28, 0.012, MEZZ_Z1 - MEZZ_Z0), Color("c9c04a"), "metal")

func outside(pos: Vector3) -> bool:
	return pos.y < FALL_Y or pos.x < -15 or pos.x > 26 or pos.z < -14 or pos.z > 22

func hint_for(pos: Vector3) -> String:
	if absf(pos.x) < 3.5 and pos.z < -4.2 and absf(pos.y - LEDGE_HEIGHT) < 0.05:
		return "Вы на уступе! Теперь сбросьте ящик за край."
	if pos.x > MEZZ_X0 - 0.4 and pos.x < MEZZ_X1 and pos.z > MEZZ_Z0 and pos.z < MEZZ_Z1 \
			and absf(pos.y - MEZZ_HEIGHT) < 0.08:
		return "Второй этаж: отсюда видно всю площадку — не свалитесь за край"
	if absf(pos.x) < 3.5 and pos.z > PIT_NEAR - 1.4 and pos.z < PIT_NEAR:
		return "03   /   Положите доску через яму: «Взять», затем идите по ней"
	return ""

func board_recipe() -> Dictionary:
	return {"size": Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH),
		"tint": Color("b0803c"), "mass": 5.0, "ccd": true}

## Recipes for yard map props, used only to rebuild a peer replica that the
## roster names but this peer does not have (a board restored by a host reset).
func map_prop_spec(kind: String) -> Dictionary:
	match kind:
		"crate":
			return {"size": Vector3.ONE * CRATE_SIZE, "tint": Color("d69a42"), "mass": 2.0, "ccd": true}
		"support":
			return {"size": Vector3(0.9, SUPPORT_HEIGHT, 0.7), "tint": Color("8a6f4e"),
				"mass": 8.0, "ccd": false}
	return super(kind)
