extends CharacterBody3D

const JUMP_SPEED := 6.8
const GRAVITY := 21.0
const SPEED := 4.5
const REACH := 3.4
const TOOL_REACH := 9.0
const TOOL_SPEED := 6.0
var physgun := false
var build_tool := ""
var first_id := 0
var hold_depth := 0.0
# Authoritative reticle state: -1 hand, 0 empty, 1 available, 2 busy, 3 held.
var tool_status := -1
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
			"tool":
				release()
				build_tool = ""
				first_id = 0
				physgun = not physgun
			"weld", "rope":
				release()
				physgun = false
				first_id = 0
				build_tool = action
			"pistol":
				# Fictional arcade tool: only wooden boards, no ammo or recoil.
				release()
				physgun = false
				first_id = 0
				build_tool = "pistol"
			"grab":
				if build_tool == "pistol":
					var result: Dictionary = get_parent().shoot_for(self)
					get_parent().handle_shot(self, result)
				elif build_tool != "":
					get_parent().select_endpoint(self, aimed_prop(TOOL_REACH))
				elif held:
					release()
				else:
					grab()
			"throw":
				first_id = 0
				if build_tool == "pistol":
					build_tool = ""
				elif held and not physgun:
					var crate := held
					release()
					crate.apply_central_impulse(-eyes.global_basis.z * 9.0 * crate.mass)
	pending.clear()
	move_and_slide()
	step_up(wish)
	if held and physgun:
		move_remote_prop(delta)
	elif held:
		var target := eyes.global_position - eyes.global_basis.z * 1.75
		var offset := target - held.global_position
		if offset.length() > REACH:
			release()
		else:
			# Keep world collisions active; a blocked crate cannot teleport through walls.
			held.linear_velocity = (offset * 12.0).limit_length(8.0)
			held.angular_velocity = Vector3.ZERO

	tool_status = -1
	if physgun:
		var target := aimed_prop(TOOL_REACH) if not held else null
		tool_status = 3 if held else (0 if not target else (2 if get_parent().busy(target) else 1))
	elif build_tool == "pistol":
		# 20 = no target, 21 = board, 22 = not a board, 23 = board in hands.
		tool_status = 20 + int(get_parent().shoot_aim(self)["state"])
	elif build_tool != "":
		var target := aimed_prop(TOOL_REACH)
		var unavailable: bool = target != null and (get_parent().busy(target) or get_parent().link_for(target) != null or first_id == target.get_meta("prop_id"))
		tool_status = 4 + (6 if build_tool == "rope" else 0) + (3 if first_id else 0) + (0 if not target else (2 if unavailable else 1))
	if controls.has_method("set_tool_status"):
		controls.set_tool_status(tool_status)

func move_remote_prop(delta: float) -> void:
	var origin := eyes.global_position
	if origin.distance_to(held.global_position) > TOOL_REACH:
		release()
		return
	var sight := PhysicsRayQueryParameters3D.create(origin, held.global_position)
	sight.exclude = [get_rid(), held.get_rid()]
	sight.hit_from_inside = true
	if not get_world_3d().direct_space_state.intersect_ray(sight).is_empty():
		release()
		return
	var target := origin - eyes.global_basis.z * hold_depth
	var motion := ((target - held.global_position) * 10.0).limit_length(TOOL_SPEED) * delta
	# Sweep the actual oriented body, not just the crosshair, before each step.
	var hit := KinematicCollision3D.new()
	if held.test_move(held.global_transform, motion, hit):
		motion = hit.get_travel().limit_length(motion.length())
	held.linear_velocity = motion / delta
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

func aimed_prop(reach: float) -> RigidBody3D:
	var origin := eyes.global_position
	var query := PhysicsRayQueryParameters3D.create(origin, origin - eyes.global_basis.z * reach)
	query.exclude = [get_rid()]
	query.hit_from_inside = physgun or build_tool != ""
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var crate := hit.get("collider") as RigidBody3D
	if crate == null or not crate.is_in_group("props"):
		return null
	if (physgun or build_tool != "") and origin.distance_to(crate.global_position) > reach:
		return null
	return crate

func grab() -> void:
	var crate := aimed_prop(TOOL_REACH if physgun else REACH)
	if held or not crate or get_parent().busy(crate):
		return
	hold_depth = minf(eyes.global_position.distance_to(crate.global_position), TOOL_REACH - 0.1)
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
	first_id = 0
	release()
	pending.clear()
	global_transform = spawn
	eyes.rotation.x = deg_to_rad(-12)
	velocity = Vector3.ZERO
