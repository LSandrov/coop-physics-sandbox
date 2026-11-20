extends SceneTree

var app
var role: String
var folder: String
var phase := 0
var ticks := 0
var checkpoint := Vector3.ZERO
var done := false

func _initialize():
	call_deferred("start")

func me():
	if app.local_slot >= 0:
		return app.guests[app.local_slot]
	return app.guests[0]

func start():
	var args := OS.get_cmdline_user_args()
	role = args[0]
	folder = args[1] + "/"
	app = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(app)
	if not app.has_method("host_game"):
		fail("main scene has no LAN host")
		return
	if role == "offline":
		app.get_node("Menu/Box/Offline").pressed.emit()
		await process_frame
		await process_frame
		var yard = current_scene
		if yard.scene_file_path != "res://Stage1.tscn" or not yard.multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
			fail("offline did not open Stage 1")
			return
		if yard.props.size() != 8 or yard.homes.size() != yard.props.size() or yard.crates.size() != 3 or yard.boards.size() != 3:
			fail("offline yard is missing props")
			return
		if not yard.return_button is Button:
			fail("offline yard has no return-to-room action")
			return
		yard.get_node("HUD").controls.move_axis = Vector2.UP
		var start_z: float = yard.player.position.z
		for frame in 12: await physics_frame
		if yard.player.position.z >= start_z - 0.2:
			fail("offline controls did not move player")
			return
		print("PASS offline")
		quit()
		return
	if role == "host":
		for bad in ["0.0.0.0", "8.8.8.8", "localhost", "192.168.1.999"]:
			if app.host_game(bad) == OK:
				fail("accepted invalid host")
				return
		if app.host_game("127.0.0.1", true) != OK:
			fail("loopback bind failed")
			return
		mark("port", str(app.peer.host.get_local_port()))
	else:
		var port := FileAccess.get_file_as_string(folder + "port").to_int()
		if app.join_game("127.0.0.1", port, true) != OK:
			fail("loopback join failed")
			return
	physics_frame.connect(step)

func mark(key, value = "1"):
	var f := FileAccess.open(folder + key + ".tmp", FileAccess.WRITE)
	f.store_string(value)
	f.close()
	DirAccess.rename_absolute(folder + key + ".tmp", folder + key)

func marked(key):
	return FileAccess.file_exists(folder + key)

func fail(reason):
	done = true
	printerr(role, " phase ", phase, ": ", reason)
	quit(1)

# Only arrange poses on the host. Interactions go through actual HUD callbacks,
# RPCs, raycasts and physics; the second process inspects its own replicas.
func arrange():
	var c = app.crates[0]
	c.global_transform = app.room.homes[c]
	c.linear_velocity = Vector3.ZERO
	c.angular_velocity = Vector3.ZERO
	for pair in [[app.room.player, -0.7], [app.guests[0], 0.7]]:
		var actor = pair[0]
		actor.position = Vector3(pair[1], 0, 2)
		actor.look_at(Vector3(0, 0, 0))
		actor.eyes.rotation.x = -0.48

func step():
	if done: return
	ticks += 1
	if ticks > 850:
		fail("timed out")
		return
	if app.guests.is_empty() or not app.guests[0].visible: return
	var c = app.crates[0]
	if role == "host":
		match phase:
			0:
				arrange()
				mark("aim")
				phase = 1
			1:
				if "grab" in app.guests[0].pending:
					app.room.get_node("HUD").controls.action_requested.emit("grab")
					phase = 2
			2:
				if app.room.player.held != c or app.guests[0].held != null:
					fail("expected one winner on competing grabs")
				elif marked("saw_host"):
					app.room.get_node("HUD").controls.action_requested.emit("grab")
					phase = 3
			3:
				if app.room.player.held == null:
					arrange()
					mark("handoff")
					phase = 4
			4:
				if app.guests[0].held == c: phase = 5
			5:
				if app.guests[0].held == null:
					if c.linear_velocity.length() < 4: fail("throw lacked impulse")
					else: phase = 6
			6:
				if marked("saw_throw"):
					arrange()
					mark("again")
					phase = 7
			7:
				if app.guests[0].held == c:
					phase = 8
					app.multiplayer.peer_disconnected.connect(func(_id): call_deferred("check_disconnect", c))
	else:
		var hud = app.room.get_node("HUD").controls
		var mine = me()
		match phase:
			0:
				if marked("aim") and mine.position.distance_to(Vector3(.7, 0, 2)) < .1 and app.room.player.position.x < -.6 and mine.eyes.current:
					hud.action_requested.emit("grab")
					phase = 1
			1:
				if app.room.player.held == c and mine.held == null:
					mark("saw_host")
					phase = 2
			2:
				if marked("handoff") and not app.room.player.held:
					hud.action_requested.emit("grab")
					phase = 3
			3:
				if mine.held == c:
					checkpoint = c.position
					hud.action_requested.emit("throw")
					phase = 4
			4:
				if not mine.held and checkpoint.distance_to(c.position) > .55:
					mark("saw_throw")
					phase = 5
			5:
				if marked("again") and c.position.distance_to(app.room.homes[c].origin) < .2:
					hud.action_requested.emit("grab")
					phase = 6
			6:
				if mine.held == c:
					app.leave_game()
					done = true
					print("PASS client")
					quit()

func check_disconnect(c):
	if app.guests[0].visible or app.guests[0].held or c.gravity_scale != 1 or c.has_meta("holder") or app.guests[0] in c.get_collision_exceptions():
		fail("disconnect left stale ownership or avatar")
	else:
		done = true
		print("PASS host")
		quit()
