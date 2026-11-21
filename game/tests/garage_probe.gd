extends SceneTree
## Garage map: enclosed room and ceiling, a 2.2 m service pit that only a
## ladder or a crate can escape, the hinged gate, the shared spawn/delete,
## weld/rope/pistol paths and a reset that rebuilds the garage as it started.

var garage
var done := false

func _initialize() -> void:
	call_deferred("start")

func fail(reason: String) -> void:
	if done: return
	done = true
	printerr("garage: ", reason)
	quit(1)

func check(condition: bool, reason: String) -> bool:
	if not condition:
		fail(reason)
	return condition

func frames(n: int) -> void:
	for i in n:
		await physics_frame

func stop() -> void:
	garage.get_node("HUD").controls.move_axis = Vector2.ZERO
	garage.player.velocity = Vector3.ZERO
	garage.player.pending.clear()

func place(pos: Vector3, yaw := 0.0) -> void:
	stop()
	garage.player.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	garage.player.eyes.rotation.x = 0.0
	garage.player.velocity = Vector3.ZERO

func aim_at(point: Vector3) -> void:
	garage.player.eyes.look_at(point)

func gate_leaves() -> Array:
	var out := []
	for prop in garage.props:
		if str(prop.get_meta("kind", "")) == "gate":
			out.append(prop)
	return out

func walk_until(axis: Vector2, frames_max: int, goal: Callable) -> bool:
	garage.get_node("HUD").controls.move_axis = axis
	var reached := false
	for frame in frames_max:
		await physics_frame
		if garage.player.is_on_floor():
			garage.player.request_action("jump")
		if goal.call():
			reached = true
			break
	stop()
	return reached

func start() -> void:
	garage = load("res://Garage.tscn").instantiate()
	root.add_child(garage)
	await frames(90)

	# 1) Enclosure and map identity.
	if not check(str(garage.map_id) == "garage", "map id " + str(garage.map_id)):
		return
	if not check(garage.ROOM_WIDTH == 12.0 and garage.ROOM_DEPTH == 10.0, "room is not 12x10"):
		return
	if not check(garage.CEILING == 2.4, "ceiling is not 2.4"):
		return
	if not check(garage.PIT_DEPTH == 2.2, "pit is not 2.2 deep"):
		return
	var ceiling: StaticBody3D = garage.get_node_or_null("Ceiling")
	var pit_bottom: StaticBody3D = garage.get_node_or_null("PitBottom")
	var floor_west: StaticBody3D = garage.get_node_or_null("FloorWest")
	if not check(ceiling != null and pit_bottom != null and floor_west != null, "missing enclosure bodies"):
		return
	var ceiling_box: BoxShape3D = ceiling.get_child(0).shape
	var pit_box: BoxShape3D = pit_bottom.get_child(0).shape
	var floor_box: BoxShape3D = floor_west.get_child(0).shape
	var headroom: float = ceiling.global_position.y - ceiling_box.size.y * 0.5
	var pit_top: float = pit_bottom.global_position.y + pit_box.size.y * 0.5
	var floor_top: float = floor_west.global_position.y + floor_box.size.y * 0.5
	if not check(absf(headroom - 2.4) < 0.02, "headroom %.2f" % headroom):
		return
	if not check(absf(pit_top - (floor_top - 2.2)) < 0.02, "pit depth %.2f" % (floor_top - pit_top)):
		return
	var ladder_steps := 0
	for child in garage.get_children():
		if str(child.name).begins_with("LadderStep"):
			ladder_steps += 1
	if not check(ladder_steps >= 8, "ladder has %d steps" % ladder_steps):
		return
	print("PASS garage-room ceiling=%.2f pit=%.2f ladder_steps=%d" % [headroom, floor_top - pit_top, ladder_steps])

	# 2) Spawn catalogue, props and homes are the shared garage set.
	if not check(garage.props.size() == garage.map_prop_count, "map props %d != %d" % [garage.props.size(), garage.map_prop_count]):
		return
	if not check(garage.boards.size() == 3, "garage boards %d" % garage.boards.size()):
		return
	if not check(gate_leaves().size() == 2, "garage gate has %d leaves" % gate_leaves().size()):
		return
	if not check(garage.homes.size() == garage.props.size(), "some garage props have no home"):
		return
	var car = null
	for prop in garage.props:
		if str(prop.get_meta("kind", "")) == "car":
			car = prop
	if not check(car != null, "no car-sized box"):
		return
	var car_size: Vector3 = car.get_meta("size")
	if not check(car_size.x >= 1.8 and car_size.z >= 4.0, "car box is not car-sized"):
		return
	print("PASS garage-props props=%d boards=%d gate=%d" % [garage.props.size(), garage.boards.size(), gate_leaves().size()])

	# 3) Standing on the pit floor away from the ladder, a running jump cannot
	#    get out: the 2.2 m wall is taller than the jump arc.
	place(Vector3(1.7, -2.15, 0.45))
	garage.get_node("HUD").controls.move_axis = Vector2(0, 1)
	var escaped := false
	var highest := -99.0
	for frame in 260:
		await physics_frame
		var p: Vector3 = garage.player.global_position
		highest = maxf(highest, p.y)
		if garage.player.is_on_floor():
			garage.player.request_action("jump")
		if p.y > -0.1 and p.z > 1.8:
			escaped = true
			break
	stop()
	if not check(not escaped and highest < -0.75, "pit escaped without aid (y=%.2f)" % highest):
		return
	print("PASS garage-pit-blocked highest=%.2f" % highest)

	# 4) The ladder raises the same player over the north rim.
	place(Vector3(1.7, -2.15, 0.6))
	garage.get_node("HUD").controls.move_axis = Vector2(0, -1)
	var out := false
	for frame in 500:
		await physics_frame
		var p: Vector3 = garage.player.global_position
		if p.y > -0.06 and p.z < -2.4 and garage.player.is_on_floor():
			out = true
			break
	stop()
	if not check(out, "ladder did not lift the player (y=%.2f z=%.2f)" % [garage.player.global_position.y, garage.player.global_position.z]):
		return
	print("PASS garage-pit-ladder z=%.2f y=%.2f" % [garage.player.global_position.z, garage.player.global_position.y])

	# 5) A crate parked against the pit wall (under the shelf) makes the same
	#    climb possible, then a reset takes it home again.
	garage.reset_world()
	await frames(20)
	var crate = garage.crates[0]
	crate.global_transform = Transform3D(Basis(), Vector3(1.7, -2.2 + 0.475, 0.75))
	crate.linear_velocity = Vector3.ZERO
	crate.angular_velocity = Vector3.ZERO
	crate.sleeping = false
	place(Vector3(1.7, -2.15, -0.5))
	await frames(30)
	garage.get_node("HUD").controls.move_axis = Vector2(0, 1)
	var crate_out := false
	for frame in 700:
		await physics_frame
		var p: Vector3 = garage.player.global_position
		if garage.player.is_on_floor():
			garage.player.request_action("jump")
		if p.y > -0.06 and p.z > 1.8 and garage.player.is_on_floor():
			crate_out = true
			break
	stop()
	if not check(crate_out, "crate did not help the player out (y=%.2f z=%.2f)" % [garage.player.global_position.y, garage.player.global_position.z]):
		return
	print("PASS garage-pit-crate y=%.2f z=%.2f" % [garage.player.global_position.y, garage.player.global_position.z])

	# 6) The hinged gate answers the physgun, stays hinged, and reset restores it.
	garage.reset_world()
	await frames(20)
	var leaf = gate_leaves()[0]
	var home: Transform3D = garage.homes[leaf]
	place(Vector3(0.0, 0.05, 3.1), PI)
	aim_at(leaf.global_position)
	await frames(4)
	garage.player.request_action("tool")
	await frames(2)
	garage.player.request_action("grab")
	await frames(6)
	if not check(garage.player.held == leaf, "physgun did not take the gate leaf"):
		return
	var before: Basis = leaf.global_basis
	garage.get_node("HUD").controls.move_axis = Vector2(0, 1)
	await frames(60)
	stop()
	var swing := before.get_rotation_quaternion().angle_to(leaf.global_basis.get_rotation_quaternion())
	if not check(swing > 0.12, "gate did not swing under the physgun (%.2f rad)" % swing):
		return
	var hinge: Vector3 = leaf.get_meta("hinge", Vector3.ZERO)
	var hinge_distance: float = leaf.global_position.distance_to(hinge)
	if not check(hinge_distance > 0.7 and hinge_distance < 1.3, "gate came off its hinge (%.2f)" % hinge_distance):
		return
	garage.player.request_action("grab")
	await frames(4)
	garage.reset_world()
	await frames(12)
	if not check(leaf.global_position.distance_to(home.origin) < 0.1, "reset did not return the gate home"):
		return
	print("PASS garage-gate swing=%.2f" % swing)

	# 7) Weld and rope live in the shared base and reset clears them.
	var a = garage.crates[0]
	var b = garage.crates[1]
	garage.install_link(a, b, "weld", a.global_position.distance_to(b.global_position) + 0.7, true)
	garage.install_link(a, b, "rope", a.global_position.distance_to(b.global_position) + 1.2, true)
	if not check(garage.links.size() == 2, "garage links missing"):
		return
	garage.reset_world()
	await frames(8)
	if not check(garage.links.is_empty(), "reset kept a link"):
		return
	print("PASS garage-links")

	# 8) Pistol: only the map boards take damage; the car refuses and reset
	#    rebuilds the three boards with their original ids and homes.
	place(Vector3(0.0, 0.05, 4.2), PI)
	aim_at(car.global_position)
	await frames(4)
	garage.player.request_action("pistol")
	await frames(3)
	if not check(garage.hud_controls.tool_status == 22, "car aim status %d" % garage.hud_controls.tool_status):
		return
	garage.player.request_action("grab")
	await frames(4)
	if not check(garage.find_prop(int(car.get_meta("prop_id"))) == car, "the pistol damaged the car"):
		return
	if not check("Только доски" in garage.toast.text, "car refusal toast: " + garage.toast.text):
		return
	var board = garage.boards[0]
	var board_id := int(board.get_meta("prop_id"))
	place(Vector3(-1.0, 0.05, 4.7), PI)
	aim_at(board.global_position)
	await frames(4)
	if not check(garage.hud_controls.tool_status == 21, "board aim status %d" % garage.hud_controls.tool_status):
		return
	garage.player.request_action("grab")
	await frames(4)
	if not check(garage.find_prop(board_id) == board, "board broke on the first hit"):
		return
	garage.player.request_action("grab")
	await frames(4)
	if not check(garage.find_prop(board_id) == null, "board survived two hits"):
		return
	if not check(garage.boards.size() == 2 and garage.board_counter.text == "Доски 2/3", "board count " + garage.board_counter.text):
		return
	garage.reset_world()
	await frames(10)
	if not check(garage.boards.size() == 3 and garage.props.size() == garage.map_prop_count, "reset did not restore the boards"):
		return
	for i in 3:
		var spec: Dictionary = garage.original_boards[i]
		if not check(int(garage.boards[i].get_meta("prop_id")) == int(spec["id"]), "restored board id"):
			return
		if not check(garage.boards[i].global_position.distance_to(spec["transform"].origin) < 0.35, "restored board not home"):
			return
	print("PASS garage-pistol boards=3")

	# 9) The 60-prop budget is the same shared cap, and reset clears spawned props.
	garage.reset_world()
	await frames(10)
	var attempts := 0
	var row := 0
	while garage.props.size() < 60 and row < 9 and attempts < 400:
		var z := 4.2 - row * 1.1
		var col := 0
		while col < 10 and garage.props.size() < 60:
			var x := -5.2 + col * 1.15
			var in_pit: bool = x > garage.PIT_X0 - 0.7 and x < garage.PIT_X1 + 0.7 \
					and z > garage.PIT_Z0 - 0.7 and z < garage.PIT_Z1 + 0.7
			if not in_pit and z < 4.4:
				garage.player.global_position = Vector3(x, 0.05, z)
				garage.player.velocity = Vector3.ZERO
				garage.spawn_for("tire", 0, garage.player)
			attempts += 1
			col += 1
			await physics_frame
		row += 1
	if not check(garage.props.size() == 60, "garage could not reach 60 props (%d, %d attempts)" % [garage.props.size(), attempts]):
		return
	if not check(garage.counter.text == "Предметы 60/60", "limit counter " + garage.counter.text):
		return
	garage.reset_world()
	await frames(10)
	if not check(garage.props.size() == garage.map_prop_count, "garage reset left spawned props"):
		return
	if not check(garage.player.global_position.distance_to(garage.player.spawn.origin) < 0.3, "garage reset did not respawn the player"):
		return
	print("PASS garage-limit props=%d reset=%d" % [60, garage.props.size()])

	done = true
	print("PASS garage")
	quit()
