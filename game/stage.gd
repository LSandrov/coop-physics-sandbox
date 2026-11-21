extends Node3D
## Stage 4 yard: a pit cuts the floor in two, so the far deck is reachable only
## by laying a board across the gap. Crates are still needed for the ledge.
## Every movable prop shares one grab contract: group "props" plus a "holder"
## meta written by player.gd. The host is the only peer that simulates them.
##
## The map is now twice as wide: the east wing carries a ramp up to a concrete
## mezzanine with cover underneath and a sunken backyard behind it. The pit and
## the ledge are untouched and span the whole width, so the bridge and the crate
## climb stay exactly as hard as before.
##
## Surfaces come from materials.gd: five shared materials, eight procedural
## textures, generated once when the scene starts and shared by every box.
##
## Sandbox step 1 adds a small catalogue of spawnable props. Spawned props are
## ordinary make_prop bodies with a stable host-assigned "prop_id", an "owner"
## slot (0 = host, 1..3 = guest, -1 = map prop) and a "spawned" flag. Placement
## is computed here on the host from a player's own pose, so no peer ever sends
## coordinates. The map is capped at MAX_PROPS dynamic bodies including the
## eight original ones.
##
## Sandbox step 4 adds a fictional arcade pistol: a host-resolved ray that only
## chips wooden map boards (BOARD_HITS taps), never players or other props. A
## broken board takes its weld/rope with it and leaves its partner untouched;
## reset rebuilds the three original boards with their original ids and homes.

const SURFACES := preload("res://materials.gd")
## HUD pictures (board/room counters, the return button) come from one cache.
const Icons := preload("res://icons.gd")

signal return_requested
signal links_changed
## Raised after the host resolves a pistol shot, so LAN can replicate a break.
signal shot_resolved(actor, result)
var links: Array = []

func link_for(body):
	for link in links:
		if body == link.a or body == link.b: return link
	return null

func busy(body) -> bool:
	if body.has_meta("holder"): return true
	var link = link_for(body)
	return link != null and (link.a.has_meta("holder") or link.b.has_meta("holder"))

func install_link(a, b, kind: String, length_limit: float, simulate: bool):
	var link = preload("res://construction_link.gd").new()
	add_child(link)
	link.configure(a,b,kind,length_limit,simulate)
	links.append(link)

func forget_link(link):
	links.erase(link)
	remove_child(link)
	link.queue_free()

func forget_endpoint(body):
	for child in get_children():
		if child is CharacterBody3D and child.first_id == body.get_meta("prop_id"): child.first_id = 0
	var link = link_for(body)
	if link:
		forget_link(link)
		links_changed.emit()

func select_endpoint(actor, body):
	if not body or busy(body) or link_for(body): return
	var id: int = body.get_meta("prop_id")
	if not actor.first_id:
		actor.first_id = id
		return
	var first := find_prop(actor.first_id)
	if first == body: return
	if not first or busy(first) or link_for(first) or actor.eyes.global_position.distance_to(first.global_position) > actor.TOOL_REACH:
		actor.first_id = 0
		return
	install_link(first, body, actor.build_tool, first.position.distance_to(body.position)+0.7, true)
	actor.first_id = 0
	links_changed.emit()
signal spawn_requested(kind: String)
signal delete_requested(prop_id: int)

const CRATE_SIZE := 0.85
const LEDGE_HEIGHT := 1.75
const PIT_NEAR := 6.0
const PIT_FAR := 10.4
const PIT_DEPTH := 2.5
const BOARD_LENGTH := 5.2
const BOARD_WIDTH := 0.8
const BOARD_THICK := 0.16
const BOARD_COUNT := 3
## Fictional arcade pistol: it only ever damages wooden boards, never players or
## other props, and it has no ammo or real-world mechanics. Two taps break one.
const PISTOL_RANGE := 12.0
const BOARD_HITS := 2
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
## A spawned prop may land this far below the player's feet; anything deeper is
## a drop (mezzanine edge, backyard, pit) and the candidate spot is refused.
const PLACE_MAX_DROP := 1.2
## Dynamic-body budget for one map, original props included (design doc: 60).
const MAX_PROPS := 60
## The eight props built here own ids 1..8 on every peer.
const MAP_PROP_COUNT := 8
const PLACE_DISTANCES := [1.8, 2.35, 1.45]
const PLACE_ANGLES := [0.0, 25.0, -25.0, 50.0, -50.0]
## Panel order and the only ids a spawn request may carry. ASCII ids go on the
## wire; Russian labels stay in the UI.
const PROP_CATALOGUE := [
	{"id": "small_crate", "label": "Ящик малый", "size": Vector3(0.55, 0.55, 0.55),
		"mass": 1.5, "tint": Color("cf9a55"), "ccd": false},
	{"id": "big_crate", "label": "Ящик большой", "size": Vector3(0.95, 0.95, 0.95),
		"mass": 4.0, "tint": Color("a8702f"), "ccd": true},
	{"id": "plank", "label": "Доска", "size": Vector3(0.8, 0.12, 2.6),
		"mass": 3.0, "tint": Color("bd8a45"), "ccd": true},
	{"id": "barrel", "label": "Бочка", "size": Vector3(0.72, 1.0, 0.72),
		"mass": 6.0, "tint": Color("4f7f96"), "ccd": false},
	{"id": "tire", "label": "Шина", "size": Vector3(0.82, 0.82, 0.34),
		"mass": 2.5, "tint": Color("2f3238"), "ccd": false},
	{"id": "ladder", "label": "Лестница", "size": Vector3(0.7, 2.3, 0.12),
		"mass": 5.0, "tint": Color("8d969c"), "ccd": true},
]

var homes: Dictionary[RigidBody3D, Transform3D] = {}
## Exactly eight movable props (3 crates + 3 boards + 2 supports): a fixed,
## small contact budget so three or four phones stay stable on one host.
var props: Array[RigidBody3D] = []
var crates: Array[RigidBody3D] = []
var boards: Array[RigidBody3D] = []
var supports: Array[RigidBody3D] = []
## Recipe for every map board, so a broken one can come back on reset with its
## original wire id, home transform and full health.
var original_boards: Array[Dictionary] = []
## Spawn ring for the three LAN guests; the host keeps the scene's Player spot.
## All four stand ~2 m apart in the near-west yard, clear of boards, crates and
## the pit rim, so nobody starts inside a prop or another player.
var guest_spawns: Array[Vector3] = [
	Vector3(1.0, 0.05, 4.6), Vector3(3.0, 0.05, 3.2), Vector3(1.2, 0.05, 2.2),
]
## Shared five-material surface library (textures built once, never per prop).
var surfaces
## True while lan.gd owns this yard: hints and resets then go through the host.
var lan_controlled := false
var return_button: Button
## Monotonic wire ids: never node instance ids, and never reused after a delete.
var next_prop_id := 1
## Bumped on every roster change so stale snapshots cannot move new props.
var prop_rev := 0
## Slot of the player using this screen (0 = host, 1..3 = guests).
var local_owner := 0
var toast: Label
var counter: Label
var board_counter: Label
var hud_controls
var _toast_stamp := 0
@onready var player = $Player

func _ready() -> void:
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
	return_button = Button.new()
	return_button.name = "ReturnRoom"
	return_button.anchor_left = 1.0
	return_button.anchor_right = 1.0
	return_button.offset_left = -196
	return_button.offset_right = -12
	return_button.offset_top = 4
	return_button.offset_bottom = 60
	Icons.paint_button(return_button, "reset-all", "Сброс", 11)
	return_button.pressed.connect(_on_return_pressed)
	$HUD.add_child(return_button)
	counter = Label.new()
	counter.name = "PropCounter"
	counter.anchor_left = 0.0
	counter.anchor_top = 0.0
	counter.offset_left = 12
	counter.offset_top = 42
	counter.offset_right = 232
	counter.offset_bottom = 74
	counter.add_theme_font_size_override("font_size", 18)
	counter.add_theme_constant_override("outline_size", 4)
	$HUD.add_child(counter)
	# The board tally leads with a board picture: a child counts pictures first.
	var board_icon := TextureRect.new()
	board_icon.name = "BoardIcon"
	board_icon.texture = Icons.get_icon("board")
	board_icon.anchor_left = 0.0
	board_icon.anchor_top = 0.0
	board_icon.offset_left = 12
	board_icon.offset_top = 73
	board_icon.offset_right = 38
	board_icon.offset_bottom = 99
	board_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	board_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	board_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$HUD.add_child(board_icon)
	board_counter = Label.new()
	board_counter.name = "BoardCounter"
	board_counter.anchor_left = 0.0
	board_counter.anchor_top = 0.0
	board_counter.offset_left = 42
	board_counter.offset_top = 72
	board_counter.offset_right = 232
	board_counter.offset_bottom = 104
	board_counter.add_theme_font_size_override("font_size", 18)
	board_counter.add_theme_constant_override("outline_size", 4)
	$HUD.add_child(board_counter)
	toast = Label.new()
	toast.name = "Toast"
	toast.anchor_left = 0.5
	toast.anchor_right = 0.5
	toast.offset_left = -300
	toast.offset_right = 300
	toast.offset_top = 76
	toast.offset_bottom = 108
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_theme_font_size_override("font_size", 20)
	toast.add_theme_constant_override("outline_size", 5)
	toast.visible = false
	$HUD.add_child(toast)
	hud_controls = $HUD.controls
	hud_controls.set_catalogue(PROP_CATALOGUE)
	hud_controls.spawn_requested.connect(_on_spawn_pressed)
	hud_controls.delete_requested.connect(_on_delete_pressed)
	hud_controls.reset_requested.connect(_on_return_pressed)
	player.bind_controls(hud_controls)
	update_hud()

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

func _on_return_pressed() -> void:
	if lan_controlled:
		return_requested.emit()
	else:
		reset_world()

func _on_spawn_pressed(kind: String) -> void:
	if lan_controlled:
		spawn_requested.emit(kind)
		return
	var result := spawn_for(kind, 0, player)
	if not result["ok"]:
		notify(str(result["message"]))

func _on_delete_pressed() -> void:
	var prop_id := last_owned_id(local_owner)
	if lan_controlled:
		delete_requested.emit(prop_id)
		return
	var result := delete_for(prop_id, local_owner)
	if not result["ok"]:
		notify(str(result["message"]))

## Host-only (or offline) placement. `actor` is the host-side avatar of the
## requesting player; the guest never sends coordinates. The body lands in
## front of that avatar, on the surface below it, in the first free spot that
## does not overlap a wall, prop or player.
func spawn_for(kind: String, owner: int, actor) -> Dictionary:
	var spec := catalogue_entry(kind)
	if spec.is_empty():
		return refuse("Неизвестный предмет")
	if props.size() >= MAX_PROPS:
		return refuse("Лимит предметов")
	if actor == null or not is_instance_valid(actor):
		return refuse("Некорректный запрос")
	var origin: Vector3 = actor.global_position
	var basis: Basis = actor.global_basis
	if not finite_vector(origin) or not finite_vector(basis.x) \
			or not finite_vector(basis.y) or not finite_vector(basis.z):
		return refuse("Некорректный запрос")
	var size: Vector3 = spec["size"]
	var space := get_world_3d().direct_space_state
	var ground := origin.y
	var ray := PhysicsRayQueryParameters3D.create(origin + Vector3.UP * 1.25, origin - Vector3.UP * 3.0)
	ray.collide_with_areas = false
	if actor is CollisionObject3D:
		ray.exclude = [actor.get_rid()]
	var floor_hit := space.intersect_ray(ray)
	if not floor_hit.is_empty():
		ground = floor_hit.position.y
	var forward := Vector3(basis.z.x, 0.0, basis.z.z)
	forward = -forward
	if forward.length() < 0.01:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var chosen := Vector3.ZERO
	var found := false
	for distance in PLACE_DISTANCES:
		for degrees in PLACE_ANGLES:
			var direction := forward.rotated(Vector3.UP, deg_to_rad(degrees))
			var flat := origin + direction * float(distance)
			# Find the floor under the *spot*, not under the player: on the
			# mezzanine those differ by a whole storey, and a prop must never be
			# dropped into the yard or the backyard through the edge.
			var below := PhysicsRayQueryParameters3D.create(
				Vector3(flat.x, origin.y + 1.4, flat.z), Vector3(flat.x, origin.y - 3.6, flat.z))
			below.collide_with_areas = false
			if actor is CollisionObject3D:
				below.exclude = [actor.get_rid()]
			var below_hit := space.intersect_ray(below)
			if below_hit.is_empty():
				continue
			if below_hit.get("collider") is CharacterBody3D:
				continue
			var surface_y: float = below_hit.position.y
			if absf(surface_y - ground) > PLACE_MAX_DROP:
				continue
			var spot := Vector3(flat.x, surface_y + size.y * 0.5 + 0.02, flat.z)
			if spot.is_finite() and spot_free(space, size, spot):
				chosen = spot
				found = true
				break
		if found:
			break
	if not found:
		return refuse("Нет места для предмета")
	var body := make_prop(kind, chosen, size, spec["tint"], float(spec["mass"]), bool(spec["ccd"]))
	var prop_id: int = int(body.get_meta("prop_id"))
	body.set_meta("owner", owner)
	body.set_meta("spawned", true)
	body.name = "Prop%d" % prop_id
	prop_rev += 1
	update_hud()
	return {"ok": true, "id": prop_id, "message": ""}

## A player may remove only their own most recent spawned prop, while nobody
## holds it. Everything is checked against host state, never against a guest's
## claim about what exists or who owns it.
func delete_for(prop_id: int, owner: int) -> Dictionary:
	if prop_id <= 0:
		return refuse("Нет своего предмета")
	var target := find_prop(prop_id)
	if target == null:
		return refuse("Предмет уже удалён")
	if int(target.get_meta("owner", -1)) != owner:
		return refuse("Это чужой предмет")
	if not bool(target.get_meta("spawned", false)):
		return refuse("Этот предмет нельзя удалить")
	if busy(target):
		return refuse("Нельзя удалить: предмет в руках")
	if prop_id != last_owned_id(owner):
		return refuse("Удалить можно только последний предмет")
	remove_prop(target)
	prop_rev += 1
	update_hud()
	return {"ok": true, "id": prop_id, "message": ""}

func last_owned_id(owner: int) -> int:
	for i in range(props.size() - 1, -1, -1):
		var prop := props[i]
		if int(prop.get_meta("owner", -1)) != owner:
			continue
		if bool(prop.get_meta("spawned", false)):
			return int(prop.get_meta("prop_id", 0))
	return 0

func find_prop(prop_id: int) -> RigidBody3D:
	if prop_id <= 0:
		return null
	for prop in props:
		if int(prop.get_meta("prop_id", 0)) == prop_id:
			return prop
	return null

func remove_prop(prop: RigidBody3D) -> void:
	forget_endpoint(prop)
	props.erase(prop)
	crates.erase(prop)
	boards.erase(prop)
	supports.erase(prop)
	homes.erase(prop)
	prop.remove_from_group("props")
	prop.queue_free()

## Host-only pistol resolution. The guest never names a victim: the host casts
## the ray from its own replica of the shooter and decides what, if anything,
## takes damage. Only wooden boards have health; players, walls and every other
## prop are refused without side effects.
func shoot_aim(actor) -> Dictionary:
	if actor == null or not is_instance_valid(actor):
		return {"state": 0, "body": null}
	var origin: Vector3 = actor.eyes.global_position
	var forward: Vector3 = -actor.eyes.global_basis.z
	if not origin.is_finite() or not forward.is_finite():
		return {"state": 0, "body": null}
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * PISTOL_RANGE)
	if actor is CollisionObject3D:
		query.exclude = [actor.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {"state": 0, "body": null}
	var body = hit.get("collider")
	if not (body is RigidBody3D) or not body.is_in_group("props"):
		return {"state": 2, "body": null}
	if str(body.get_meta("kind", "")) != "board":
		return {"state": 2, "body": body}
	# A board welded to a held prop is still a target; only a board that is
	# itself in someone's hands is unavailable.
	if body.has_meta("holder"):
		return {"state": 3, "body": body}
	if origin.distance_to(body.global_position) > PISTOL_RANGE:
		return {"state": 0, "body": null}
	return {"state": 1, "body": body}

func shoot_for(actor) -> Dictionary:
	var aim := shoot_aim(actor)
	var state: int = int(aim["state"])
	if state == 3:
		return shot_refuse("Доска в руках — отпустите")
	if state == 2:
		return shot_refuse("Только доски")
	if state != 1:
		return shot_refuse("Нет цели")
	var board: RigidBody3D = aim["body"]
	var prop_id := int(board.get_meta("prop_id"))
	var health: int = int(board.get_meta("health", BOARD_HITS)) - 1
	if health > 0:
		board.set_meta("health", health)
		return {"ok": true, "hit": true, "broke": false, "id": prop_id,
			"message": "Попадание: доска треснула"}
	break_board(board)
	return {"ok": true, "hit": true, "broke": true, "id": prop_id, "message": "Доска сломана"}

## A broken board takes its link (weld or rope) with it and never touches the
## other endpoint. Selection and holder references are cleared first.
func break_board(board: RigidBody3D) -> void:
	if board.has_meta("holder"):
		var holder = board.get_meta("holder")
		if is_instance_valid(holder):
			holder.release()
	remove_prop(board)
	prop_rev += 1
	update_hud()

func shot_refuse(text: String) -> Dictionary:
	return {"ok": false, "hit": false, "broke": false, "id": 0, "message": text}

## Called by the shooter's avatar. The local player gets the touch feedback;
## LAN forwards the result through shot_resolved.
func handle_shot(actor, result: Dictionary) -> void:
	if actor == player:
		if hud_controls and bool(result.get("ok", false)):
			hud_controls.flash_hit(bool(result.get("broke", false)))
		notify(str(result.get("message", "")))
	shot_resolved.emit(actor, result)

## Host-driven: spawned props disappear, every original prop goes home, every
## holder lets go, players respawn.
func reset_world() -> void:
	for link in links.duplicate(): forget_link(link)
	links_changed.emit()
	var removed := false
	for prop in props.duplicate():
		if bool(prop.get_meta("spawned", false)):
			# A spawned prop can be held when the host resets; let go before
			# freeing so no avatar keeps a dangling "held" reference.
			if prop.has_meta("holder"):
				var held_by = prop.get_meta("holder")
				if is_instance_valid(held_by):
					held_by.release()
			remove_prop(prop)
			removed = true
	for prop in props:
		if prop.has_meta("holder"):
			var holder = prop.get_meta("holder")
			if is_instance_valid(holder):
				holder.release()
		prop.global_transform = homes[prop]
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		prop.sleeping = false
		if str(prop.get_meta("kind", "")) == "board":
			prop.set_meta("health", BOARD_HITS)
	if restore_original_boards():
		removed = true
	if removed:
		prop_rev += 1
	player.respawn()
	update_hud()

## Puts every broken map board back with its original id, home transform and
## full health, so reset means "the yard as it started" for the pistol too.
func restore_original_boards() -> bool:
	var restored := false
	for spec in original_boards:
		var prop_id: int = int(spec["id"])
		if find_prop(prop_id) != null:
			continue
		var t: Transform3D = spec["transform"]
		var board := build_body("board", t.origin, spec["size"], spec["tint"],
				float(spec["mass"]), bool(spec["ccd"]))
		board.set_meta("prop_id", prop_id)
		board.set_meta("owner", -1)
		board.set_meta("spawned", false)
		board.set_meta("health", BOARD_HITS)
		board.name = "Prop%d" % prop_id
		board.global_transform = t
		props.append(board)
		homes[board] = t
		boards.append(board)
		restored = true
	if restored:
		boards.sort_custom(func(x, y): return int(x.get_meta("prop_id")) < int(y.get_meta("prop_id")))
	return restored

func make_prop(kind: String, spot: Vector3, size: Vector3, tint: Color, mass: float, ccd: bool) -> RigidBody3D:
	var body := build_body(kind, spot, size, tint, mass, ccd)
	body.set_meta("prop_id", next_prop_id)
	body.set_meta("owner", -1)
	body.set_meta("spawned", false)
	next_prop_id += 1
	props.append(body)
	homes[body] = body.global_transform
	return body

## Shared construction contract: props group, friction, mass, CCD only when a
## thin body could tunnel. Ids and ownership are assigned by the callers. The
## surface family is derived from the kind, so every peer cubes the same look.
func build_body(kind: String, spot: Vector3, size: Vector3, tint: Color, mass: float, ccd: bool) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = kind.capitalize()
	body.position = spot
	body.mass = mass
	# CCD only where a thin, fast prop could tunnel: crates and boards.
	body.continuous_cd = ccd
	body.add_to_group("props")
	body.set_meta("kind", kind)
	body.set_meta("size", size)
	var material := PhysicsMaterial.new()
	material.friction = 1.0
	material.bounce = 0.0
	body.physics_material_override = material
	body.linear_damp = 0.2
	body.angular_damp = 0.8
	body.contact_monitor = false
	body.max_contacts_reported = 0
	add_child(body)
	box_geometry(body, size, tint, family_for(kind))
	return body

## Yard families: crates and boards are wood, barrels painted steel, the tyre
## rubber, the supports and ladders bare metal. Everything static is concrete.
func family_for(kind: String) -> String:
	match kind:
		"barrel":
			return "paint"
		"tire":
			return "rubber"
		"support", "ladder":
			return "metal"
		_:
			return "wood"

func static_box(id: String, center: Vector3, size: Vector3, tint: Color,
		family := "concrete", basis := Basis()) -> void:
	var body := StaticBody3D.new()
	body.name = id
	body.transform = Transform3D(basis, center)
	add_child(body)
	box_geometry(body, size, tint, family)

func visual_box(id: String, center: Vector3, size: Vector3, tint: Color, family := "concrete") -> void:
	var visual := MeshInstance3D.new()
	visual.name = id
	visual.position = center
	visual.mesh = surfaces.box_mesh(size, tint)
	visual.material_override = surfaces.material_for(family)
	add_child(visual)

## One collider plus one tinted box mesh. The mesh carries the tint in vertex
## colours and the material is the shared family material: boxes never allocate
## a material, and the texture is never regenerated.
func box_geometry(body: PhysicsBody3D, size: Vector3, tint: Color, family: String) -> void:
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	var visual := MeshInstance3D.new()
	visual.mesh = surfaces.box_mesh(size, tint)
	visual.material_override = surfaces.material_for(family)
	body.add_child(visual)

func outside(pos: Vector3) -> bool:
	return pos.y < FALL_Y or pos.x < -15 or pos.x > 26 or pos.z < -14 or pos.z > 22

# ------------------------------------------------------------- sandbox sync --

## Wire roster: one entry per live dynamic body, in props order. Only these ids
## ever travel; node instance ids stay local.
func prop_roster() -> Dictionary:
	var ids := PackedInt32Array()
	var kinds := PackedStringArray()
	var owners := PackedInt32Array()
	for prop in props:
		ids.append(int(prop.get_meta("prop_id", 0)))
		kinds.append(str(prop.get_meta("kind", "")))
		owners.append(int(prop.get_meta("owner", -1)))
	return {"ids": ids, "kinds": kinds, "owners": owners}

## Client side: rebuild the local prop set from the host roster, keeping bodies
## whose ids already exist and freezing everything (guests never simulate).
func apply_prop_roster(ids: PackedInt32Array, kinds: PackedStringArray, owners: PackedInt32Array, rev: int) -> void:
	var by_id := {}
	for prop in props:
		by_id[int(prop.get_meta("prop_id", 0))] = prop
	var next: Array[RigidBody3D] = []
	var count := mini(mini(ids.size(), kinds.size()), owners.size())
	for i in count:
		var prop_id := ids[i]
		var kind := kinds[i]
		var prop = by_id.get(prop_id)
		if prop == null:
			var spec := catalogue_entry(kind)
			if spec.is_empty():
				# A restored map board is not in the spawn catalogue, yet every
				# peer must be able to rebuild it from the same recipe.
				spec = map_prop_spec(kind)
			if spec.is_empty():
				continue
			prop = build_body(kind, Vector3.ZERO, spec["size"], spec["tint"],
					float(spec["mass"]), bool(spec["ccd"]))
			prop.set_meta("prop_id", prop_id)
			prop.name = "Prop%d" % prop_id
			prop.freeze = true
			if kind == "board":
				prop.set_meta("health", BOARD_HITS)
			by_id[prop_id] = prop
		prop.set_meta("owner", owners[i])
		prop.set_meta("spawned", prop_id > MAP_PROP_COUNT)
		if not homes.has(prop):
			homes[prop] = prop.global_transform
		next.append(prop)
	for prop in props.duplicate():
		if not next.has(prop):
			homes.erase(prop)
			prop.queue_free()
	props.clear()
	props.append_array(next)
	prop_rev = rev
	refresh_kind_arrays()
	update_hud()

## Derived lists are rebuilt from the authoritative prop set, so a client never
## keeps a freed body from a board that was broken on the host.
func refresh_kind_arrays() -> void:
	crates.clear()
	boards.clear()
	supports.clear()
	for prop in props:
		match str(prop.get_meta("kind", "")):
			"crate":
				crates.append(prop)
			"board":
				boards.append(prop)
			"support":
				supports.append(prop)

func update_hud() -> void:
	var text := "Предметы %d/%d" % [props.size(), MAX_PROPS]
	if counter:
		counter.text = text
	var live := 0
	for prop in props:
		if str(prop.get_meta("kind", "")) == "board":
			live += 1
	if board_counter:
		board_counter.text = "Доски %d/%d" % [live, maxi(original_boards.size(), BOARD_COUNT)]
	if hud_controls:
		hud_controls.set_counts(props.size(), MAX_PROPS)

func notify(text: String) -> void:
	if text == "":
		return
	_toast_stamp += 1
	var stamp := _toast_stamp
	if toast:
		toast.text = text
		toast.visible = true
	if hud_controls:
		hud_controls.show_note(text)
	var tree := get_tree()
	if tree:
		tree.create_timer(2.6).timeout.connect(func():
			if is_instance_valid(self) and stamp == _toast_stamp and toast:
				toast.visible = false)

func refuse(text: String) -> Dictionary:
	return {"ok": false, "id": 0, "message": text}

func catalogue_entry(kind: String) -> Dictionary:
	for entry in PROP_CATALOGUE:
		if entry["id"] == kind:
			return entry
	return {}

## Recipes for the eight map props, used only to rebuild a peer replica that the
## roster names but this peer does not have (a board restored by a host reset).
func map_prop_spec(kind: String) -> Dictionary:
	match kind:
		"crate":
			return {"size": Vector3.ONE * CRATE_SIZE, "tint": Color("d69a42"), "mass": 2.0, "ccd": true}
		"board":
			return {"size": Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH),
				"tint": Color("b0803c"), "mass": 5.0, "ccd": true}
		"support":
			return {"size": Vector3(0.9, SUPPORT_HEIGHT, 0.7), "tint": Color("8a6f4e"),
				"mass": 8.0, "ccd": false}
	return {}

func finite_vector(value: Vector3) -> bool:
	return value.is_finite()

func spot_free(space: PhysicsDirectSpaceState3D, size: Vector3, spot: Vector3) -> bool:
	# Physics sees every wall and player. Props added earlier in the same
	# physics frame may not be registered yet, so compare their boxes too.
	for prop in props:
		var other: Vector3 = prop.get_meta("size", Vector3.ZERO)
		if other == Vector3.ZERO:
			continue
		var delta: Vector3 = prop.global_position - spot
		if absf(delta.x) < (size.x + other.x) * 0.5 \
				and absf(delta.y) < (size.y + other.y) * 0.5 \
				and absf(delta.z) < (size.z + other.z) * 0.5:
			return false
	var shape := BoxShape3D.new()
	shape.size = size
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.transform = Transform3D(Basis(), spot)
	params.collision_mask = 0xFFFFFFFF
	return space.intersect_shape(params, 1).is_empty()

func _physics_process(_delta: float) -> void:
	if outside(player.global_position):
		player.respawn()
	for prop in props:
		if outside(prop.global_position):
			forget_endpoint(prop)
			if prop.has_meta("holder"):
				var holder = prop.get_meta("holder")
				if is_instance_valid(holder):
					holder.release()
			prop.global_transform = homes[prop]
			prop.linear_velocity = Vector3.ZERO
			prop.angular_velocity = Vector3.ZERO
			prop.sleeping = false
	if lan_controlled:
		return
	if player.is_on_floor() and player.get_floor_angle() < 0.1:
		var p: Vector3 = player.global_position
		if absf(p.x) < 3.5 and p.z < -4.2 and absf(p.y - LEDGE_HEIGHT) < 0.05:
			$HUD/Hint.text = "Вы на уступе! Теперь сбросьте ящик за край."
		elif p.x > MEZZ_X0 - 0.4 and p.x < MEZZ_X1 and p.z > MEZZ_Z0 and p.z < MEZZ_Z1 \
				and absf(p.y - MEZZ_HEIGHT) < 0.08:
			$HUD/Hint.text = "Второй этаж: отсюда видно всю площадку — не свалитесь за край"
		elif absf(p.x) < 3.5 and p.z > PIT_NEAR - 1.4 and p.z < PIT_NEAR:
			$HUD/Hint.text = "03   /   Положите доску через яму: «Взять», затем идите по ней"
