extends CharacterBody3D

const JUMP_SPEED := 6.8
const GRAVITY := 21.0
const SPEED := 4.5
const REACH := 3.4
## A plank lying on the floor is a low lip; a person steps over it. The ledge
## and the crates are far taller, so this only smooths boards and kerbs.
const STEP_HEIGHT := 0.34
var controls
var pending: Array[String] = []
var held: RigidBody3D
@onready var eyes: Camera3D = $Eyes
@onready var spawn := global_transform

func bind_controls(source) -> void:
	controls = source
	controls.action_requested.connect(request_action)

func request_action(action: String) -> void:
	pending.append(action)

func _physics_process(delta: float) -> void:
	if controls == null:
		return
	var look: Vector2 = controls.look_delta
	controls.look_delta = Vector2.ZERO
	rotate_y(-look.x)
	eyes.rotation.x = clampf(eyes.rotation.x - look.y, -1.45, 1.45)
	var axis: Vector2 = controls.move_axis.limit_length(1.0)
	var wish := transform.basis * Vector3(axis.x, 0, axis.y) * SPEED
	velocity.x = wish.x
	velocity.z = wish.z
	velocity.y -= GRAVITY * delta
	for action in pending:
		match action:
			"jump":
				if is_on_floor():
					velocity.y = JUMP_SPEED
			"grab":
				if held:
					release()
				else:
					grab()
			"throw":
				if held:
					var crate := held
					release()
					crate.apply_central_impulse(-eyes.global_basis.z * 9.0 * crate.mass)
	pending.clear()
	move_and_slide()
	step_up(wish)
	if held:
		var target := eyes.global_position - eyes.global_basis.z * 1.75
		var offset := target - held.global_position
		if offset.length() > REACH:
			release()
		else:
			# Keep world collisions active; a blocked crate cannot teleport through walls.
			held.linear_velocity = (offset * 12.0).limit_length(8.0)
			held.angular_velocity = Vector3.ZERO

func step_up(wish: Vector3) -> void:
	if not is_on_wall() or not is_on_floor():
		return
	var flat := Vector3(wish.x, 0, wish.z)
	if flat.length() < 0.5:
		return
	var lift := Vector3.UP * (STEP_HEIGHT + 0.02)
	if test_move(global_transform, lift):
		return
	var probe := global_transform.translated(lift)
	var ahead := flat.normalized() * 0.2
	if test_move(probe, ahead):
		return
	var target := probe.translated(ahead)
	var query := PhysicsRayQueryParameters3D.create(target.origin + Vector3.UP * 0.06, target.origin - Vector3.UP * 0.5)
	query.exclude = [get_rid()]
	if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return
	global_position = target.origin

func grab() -> void:
	var origin := eyes.global_position
	var query := PhysicsRayQueryParameters3D.create(origin, origin - eyes.global_basis.z * REACH)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var crate := hit.get("collider") as RigidBody3D
	if crate == null or not crate.is_in_group("props") or crate.has_meta("holder"):
		return
	held = crate
	held.set_meta("holder", self)
	held.add_collision_exception_with(self)
	add_collision_exception_with(held)
	held.gravity_scale = 0.0
	held.sleeping = false

func release() -> void:
	if not held:
		return
	held.remove_meta("holder")
	remove_collision_exception_with(held)
	held.remove_collision_exception_with(self)
	held.gravity_scale = 1.0
	held.linear_velocity = Vector3.ZERO
	held = null

func respawn() -> void:
	release()
	pending.clear()
	global_transform = spawn
	eyes.rotation.x = deg_to_rad(-12)
	velocity = Vector3.ZERO
