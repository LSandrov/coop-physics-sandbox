extends SceneTree
## Real physics check for the pit: a maximal running jump must fail, while a
## board laid across the gap must carry a player over and back, and be removable.

var yard
var done := false
var ticks := 0

func _initialize():
	call_deferred("start")

func fail(reason):
	done = true
	printerr("pit ", reason)
	quit(1)

func stop():
	yard.get_node("HUD").controls.move_axis = Vector2.ZERO
	yard.player.velocity = Vector3.ZERO
	yard.player.pending.clear()

func place(z: float):
	stop()
	yard.player.global_position = Vector3(0, 0.05, z)
	yard.player.rotation = Vector3.ZERO
	yard.player.eyes.rotation.x = 0.0
	yard.player.velocity = Vector3.ZERO

func start():
	yard = load("res://Stage1.tscn").instantiate()
	root.add_child(yard)
	await physics_frame
	if yard.props.size() != 8 or yard.boards.size() != 3:
		fail("yard props")
		return
	for frame in 90: await physics_frame

	# 1) Run at the pit and jump at the rim: the gap must be too wide to land on.
	place(yard.PIT_NEAR - 1.2)
	var max_z := -1000.0
	var entered_gap := false
	var fell := false
	var landed_far := false
	yard.get_node("HUD").controls.move_axis = Vector2(0, 1)
	for frame in 180:
		await physics_frame
		var p: Vector3 = yard.player.global_position
		max_z = maxf(max_z, p.z)
		if p.z > yard.PIT_NEAR + 0.6: entered_gap = true
		if p.y < -0.8: fell = true
		if p.y > -0.2 and p.z > yard.PIT_FAR + 0.2 and yard.player.is_on_floor(): landed_far = true
		if yard.player.is_on_floor() and p.z > yard.PIT_NEAR - 0.55:
			yard.player.request_action("jump")
	stop()
	await physics_frame
	if not entered_gap or not fell:
		fail("jump test never crossed the rim (max_z=%.2f)" % max_z)
		return
	if landed_far:
		fail("pit crossed on foot (max_z=%.2f)" % max_z)
		return
	print("PASS pit-blocked max_z=%.2f" % max_z)

	# 2) Lay a board across the gap; it must settle, then carry the player over.
	var board = yard.boards[0]
	board.global_transform = Transform3D(Basis(), Vector3(0, yard.BOARD_THICK / 2 + 0.01, (yard.PIT_NEAR + yard.PIT_FAR) * 0.5))
	board.linear_velocity = Vector3.ZERO
	board.angular_velocity = Vector3.ZERO
	board.sleeping = false
	for frame in 90: await physics_frame
	if board.global_position.y < -0.2:
		fail("board fell into the pit")
		return
	place(yard.PIT_NEAR - 1.2)
	yard.get_node("HUD").controls.move_axis = Vector2(0, 1)
	var lowest := 10.0
	var crossed := false
	for frame in 240:
		await physics_frame
		var p: Vector3 = yard.player.global_position
		lowest = minf(lowest, p.y)
		if p.z > yard.PIT_FAR + 0.5 and p.y > -0.2:
			crossed = true
			break
	if not crossed:
		fail("board bridge did not carry the player (z=%.2f y=%.2f)" % [yard.player.global_position.z, yard.player.global_position.y])
		return
	stop()
	print("PASS pit-bridged z=%.2f lowest=%.2f" % [yard.player.global_position.z, lowest])

	# 3) Walk back over the same board: the bridge must carry traffic both ways.
	yard.get_node("HUD").controls.move_axis = Vector2(0, -1)
	var back := false
	for frame in 240:
		await physics_frame
		if yard.player.global_position.z < yard.PIT_NEAR - 0.9 and yard.player.global_position.y > -0.2:
			back = true
			break
	stop()
	if not back:
		fail("return crossing failed (z=%.2f)" % yard.player.global_position.z)
		return
	print("PASS pit-return z=%.2f" % yard.player.global_position.z)

	# 4) Dismantle: grab the board from the near rim and drag it out of place.
	for frame in 30: await physics_frame
	stop()
	yard.player.global_position = Vector3(0, 0.05, 5.1)
	yard.player.rotation = Vector3(0, PI, 0)
	yard.player.eyes.rotation.x = -1.15
	yard.player.velocity = Vector3.ZERO
	for frame in 4: await physics_frame
	yard.player.request_action("grab")
	for frame in 6: await physics_frame
	if yard.player.held != board:
		fail("could not grab the laid board")
		return
	var start_z: float = board.global_position.z
	yard.get_node("HUD").controls.move_axis = Vector2(0, 1)
	for frame in 40: await physics_frame
	stop()
	if absf(board.global_position.z - start_z) < 0.35:
		fail("grabbed board did not move (z=%.2f)" % board.global_position.z)
		return
	yard.player.request_action("grab")
	for frame in 4: await physics_frame
	if yard.player.held != null or board.gravity_scale != 1.0:
		fail("release did not restore the board")
		return
	print("PASS pit-dismantle z=%.2f" % board.global_position.z)

	# 5) Supports use the same grab/release contract as crates and boards.
	stop()
	yard.player.global_position = Vector3(4.4, 0.05, 2.3)
	yard.player.rotation = Vector3(0, PI, 0)
	yard.player.eyes.rotation.x = -0.7
	yard.player.velocity = Vector3.ZERO
	for frame in 4: await physics_frame
	yard.player.request_action("grab")
	for frame in 6: await physics_frame
	if yard.player.held == null or yard.player.held.get_meta("kind") != "support":
		fail("supports are not grabbable")
		return
	yard.player.request_action("grab")
	for frame in 4: await physics_frame
	if yard.player.held != null or yard.supports[0].gravity_scale != 1.0:
		fail("support release did not restore physics")
		return
	print("PASS support-grab")
	done = true
	quit()
