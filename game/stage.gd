extends Node3D
## Stage 3 yard: a pit cuts the floor in two, so the far deck is reachable only
## by laying a board across the gap. Crates are still needed for the ledge.
## Every movable prop shares one grab contract: group "props" plus a "holder"
## meta written by player.gd. The host is the only peer that simulates them.

signal return_requested

const CRATE_SIZE := 0.85
const LEDGE_HEIGHT := 1.75
const PIT_NEAR := 6.0
const PIT_FAR := 10.4
const PIT_DEPTH := 2.5
const BOARD_LENGTH := 5.2
const BOARD_WIDTH := 0.8
const BOARD_THICK := 0.16
const SUPPORT_HEIGHT := 1.1
const FALL_Y := -1.0

var homes: Dictionary[RigidBody3D, Transform3D] = {}
## Exactly eight movable props (3 crates + 3 boards + 2 supports): a fixed,
## small contact budget so three or four phones stay stable on one host.
var props: Array[RigidBody3D] = []
var crates: Array[RigidBody3D] = []
var boards: Array[RigidBody3D] = []
var supports: Array[RigidBody3D] = []
## Spawn ring for the three LAN guests; the host keeps the scene's Player spot.
var guest_spawns: Array[Vector3] = [
	Vector3(-1.6, 0.05, 4.4), Vector3(1.6, 0.05, 4.4), Vector3(0, 0.05, 5.2),
]
## True while lan.gd owns this yard: hints and resets then go through the host.
var lan_controlled := false
var return_button: Button
@onready var player = $Player

func _ready() -> void:
	var concrete := Color("435766")
	static_box("Floor", Vector3(0, -0.25, -1), Vector3(14, 0.5, 14), concrete)
	static_box("FarDeck", Vector3(0, -0.25, 12.4), Vector3(14, 0.5, 4), Color("4a6b63"))
	static_box("BackWall", Vector3(0, 2.5, -8), Vector3(14, 5, 0.4), concrete)
	static_box("FarWall", Vector3(0, 2.5, 14.4), Vector3(14, 5, 0.4), concrete)
	static_box("LeftWall", Vector3(-7, 2.5, 3.2), Vector3(0.4, 5, 22.4), concrete)
	static_box("RightWall", Vector3(7, 2.5, 3.2), Vector3(0.4, 5, 22.4), concrete)
	# The open south edge (z < -8) stays the drop zone for thrown crates.
	static_box("Ledge", Vector3(0, LEDGE_HEIGHT / 2, -6), Vector3(7, LEDGE_HEIGHT, 3.6), Color("15837d"))
	# Pit interior: two vertical faces plus a bottom, so the gap reads as a hole.
	var pit_tint := Color("26333d")
	static_box("PitNearWall", Vector3(0, -0.5 - PIT_DEPTH / 2, PIT_NEAR), Vector3(14, PIT_DEPTH, 0.3), pit_tint)
	static_box("PitFarWall", Vector3(0, -0.5 - PIT_DEPTH / 2, PIT_FAR), Vector3(14, PIT_DEPTH, 0.3), pit_tint)
	static_box("PitBottom", Vector3(0, -0.5 - PIT_DEPTH - 0.25, (PIT_NEAR + PIT_FAR) * 0.5), Vector3(14, 0.5, PIT_FAR - PIT_NEAR), Color("1a242b"))
	# Thin painted strips mark both rims; visual only, so they cannot trip a walker.
	visual_box("NearRim", Vector3(0, 0.006, PIT_NEAR - 0.16), Vector3(14, 0.012, 0.32), Color("c9c04a"))
	visual_box("FarRim", Vector3(0, 0.006, PIT_FAR + 0.16), Vector3(14, 0.012, 0.32), Color("c9c04a"))
	for spot in [Vector3(0, 0, 0), Vector3(-2, 0, -1), Vector3(2.4, 0, 1)]:
		crates.append(make_prop("crate", spot + Vector3.UP * (CRATE_SIZE / 2 + 0.02),
				Vector3.ONE * CRATE_SIZE, Color("d69a42"), 2.0, true))
	# Three boards lie along the west wall, clear of every spawn point.
	for i in 3:
		boards.append(make_prop("board", Vector3(-4.8 + i * 1.2, BOARD_THICK / 2 + 0.02, 3.2),
				Vector3(BOARD_WIDTH, BOARD_THICK, BOARD_LENGTH), Color("b0803c"), 5.0, true))
	# Two movable supports (pedestals) on the east side.
	for spot in [Vector3(4.4, SUPPORT_HEIGHT / 2 + 0.02, 3.4), Vector3(4.4, SUPPORT_HEIGHT / 2 + 0.02, 1.6)]:
		supports.append(make_prop("support", spot, Vector3(0.9, SUPPORT_HEIGHT, 0.7), Color("8a6f4e"), 8.0, false))
	return_button = Button.new()
	return_button.text = "Сброс в комнату"
	return_button.anchor_left = 1.0
	return_button.anchor_right = 1.0
	return_button.offset_left = -196
	return_button.offset_right = -12
	return_button.offset_top = 6
	return_button.offset_bottom = 46
	return_button.pressed.connect(_on_return_pressed)
	$HUD.add_child(return_button)
	player.bind_controls($HUD.controls)

func _on_return_pressed() -> void:
	if lan_controlled:
		return_requested.emit()
	else:
		reset_world()

## Host-driven: every prop goes home, every holder lets go, players respawn.
func reset_world() -> void:
	for prop in props:
		if prop.has_meta("holder"):
			var holder = prop.get_meta("holder")
			if is_instance_valid(holder):
				holder.release()
		prop.global_transform = homes[prop]
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		prop.sleeping = false
	player.respawn()

func make_prop(kind: String, spot: Vector3, size: Vector3, tint: Color, mass: float, ccd: bool) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = kind.capitalize()
	body.position = spot
	body.mass = mass
	# CCD only where a thin, fast prop could tunnel: crates and boards.
	body.continuous_cd = ccd
	body.add_to_group("props")
	body.set_meta("kind", kind)
	var material := PhysicsMaterial.new()
	material.friction = 1.0
	material.bounce = 0.0
	body.physics_material_override = material
	body.linear_damp = 0.2
	body.angular_damp = 0.8
	body.contact_monitor = false
	body.max_contacts_reported = 0
	add_child(body)
	box_geometry(body, size, tint)
	props.append(body)
	homes[body] = body.global_transform
	return body

func static_box(id: String, center: Vector3, size: Vector3, tint: Color) -> void:
	var body := StaticBody3D.new()
	body.name = id
	body.position = center
	add_child(body)
	box_geometry(body, size, tint)

func visual_box(id: String, center: Vector3, size: Vector3, tint: Color) -> void:
	var visual := MeshInstance3D.new()
	visual.name = id
	visual.position = center
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	var surface := StandardMaterial3D.new()
	surface.albedo_color = tint
	visual.material_override = surface
	add_child(visual)

func box_geometry(body: PhysicsBody3D, size: Vector3, tint: Color) -> void:
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	var surface := StandardMaterial3D.new()
	surface.albedo_color = tint
	visual.material_override = surface
	body.add_child(visual)

func outside(pos: Vector3) -> bool:
	return pos.y < FALL_Y or absf(pos.x) > 15 or pos.z < -14 or pos.z > 22

func _physics_process(_delta: float) -> void:
	if outside(player.global_position):
		player.respawn()
	for prop in props:
		if outside(prop.global_position):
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
		elif absf(p.x) < 3.5 and p.z > PIT_NEAR - 1.4 and p.z < PIT_NEAR:
			$HUD/Hint.text = "03   /   Положите доску через яму: «Взять», затем идите по ней"
