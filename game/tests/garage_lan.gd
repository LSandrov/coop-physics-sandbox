extends SceneTree
## Four processes for the garage: host picks the garage card, g1 and g2 join,
## the host pulls a hinged gate with the physgun and g1 must see it move, then
## a late g3 joins and lands in the same garage with the same gate state.
## Guests also prove they cannot override the host map choice.

const ROLES := ["host", "g1", "g2", "g3"]

var app
var role: String
var folder: String
var done := false
var start_ms := 0
var phase := 0
var timer := 0
var deadline_ms := 0
var leaf
var leaf_id := 0
var gate_before: Basis
var before_basis: Basis
var after_basis: Basis
var gate_position := Vector3.ZERO

func _initialize() -> void:
	call_deferred("start")

func mark(key, value = "1") -> void:
	var f := FileAccess.open(folder + key + ".tmp", FileAccess.WRITE)
	f.store_string(value)
	f.close()
	DirAccess.rename_absolute(folder + key + ".tmp", folder + key)

func marked(key) -> bool:
	return FileAccess.file_exists(folder + key)

func read(key, default := "") -> String:
	if not marked(key): return default
	return FileAccess.get_file_as_string(folder + key)

func readi(key: String, default := 0) -> int:
	return read(key, str(default)).to_int()

func fail(reason: String) -> void:
	if done: return
	done = true
	printerr(role, " failed (phase ", phase, "): ", reason)
	quit(1)

func expired(what: String) -> bool:
	if Time.get_ticks_msec() > deadline_ms:
		fail("timeout: " + what)
		return true
	return false

func start() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	folder = args[1] + "/"
	start_ms = Time.get_ticks_msec()
	if role == "g3":
		var until := Time.get_ticks_msec() + 60000
		while not marked("late"):
			if Time.get_ticks_msec() > until:
				fail("late gate")
				return
			await process_frame
	app = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(app)
	if role == "host":
		# An unknown map is refused loudly before any room exists.
		if app.select_map("hangar"):
			fail("unknown map id accepted")
			return
		if "Неизвестная карта" not in app.status.text:
			fail("unknown map refusal silent: " + app.status.text)
			return
		if app.map_id != "yard":
			fail("unknown id changed the selection to " + app.map_id)
			return
		print("host: unknown map refused")
		app.get_node("Menu/Box/Maps/MapGarage").pressed.emit()
		if app.map_id != "garage":
			fail("garage card did not select the garage")
			return
		if app.host_game("127.0.0.1", true) != OK:
			fail("loopback bind")
			return
		mark("port", str(app.peer.host.get_local_port()))
		deadline_ms = Time.get_ticks_msec() + 25000
	else:
		var until := Time.get_ticks_msec() + 12000
		while not marked("port") and Time.get_ticks_msec() < until:
			await process_frame
		if not marked("port"):
			fail("host never opened a port")
			return
		if app.join_game("127.0.0.1", FileAccess.get_file_as_string(folder + "port").to_int(), true) != OK:
			fail("loopback join")
			return
	physics_frame.connect(tick)

func tick() -> void:
	if done: return
	if Time.get_ticks_msec() - start_ms > 120000:
		fail("global timeout")
		return
	if role == "host":
		host_tick()
	else:
		guest_tick()

func actor_at(i: int):
	return app.room.player if i == 0 else app.guests[i - 1]

func host_leaf():
	for prop in app.room.props:
		if str(prop.get_meta("kind", "")) == "gate":
			return prop
	return null

func host_tick() -> void:
	if app.room == null: return
	match phase:
		0:
			if app.connected_guests() < 2 or not marked("slot_g1") or not marked("slot_g2"):
				return
			if app.room.scene_file_path != "res://Garage.tscn" or app.room.map_id != "garage":
				fail("host room is " + app.room.scene_file_path + " / " + str(app.room.map_id))
				return
			if not marked("map_g1") or not marked("map_g2") or not marked("lock_g1"):
				expired("guest map checks")
				return
			leaf = host_leaf()
			if leaf == null:
				fail("no gate leaf")
				return
			leaf_id = int(leaf.get_meta("prop_id"))
			before_basis = leaf.global_basis
			# Stand inside the closed gate and take the left leaf with the physgun.
			app.room.player.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.05, 3.0))
			app.room.player.velocity = Vector3.ZERO
			app.room.player.eyes.look_at(leaf.global_position)
			mark("gate_aim")
			print("host: garage room, aiming at gate leaf %d" % leaf_id)
			phase = 1
			deadline_ms = Time.get_ticks_msec() + 12000
		1:
			if app.room.player.held != leaf and marked("gate_aim"):
				if not marked("tool_on"):
					app.room.player.request_action("tool")
					mark("tool_on")
				elif not marked("grabbed"):
					app.room.player.request_action("grab")
					mark("grabbed")
			if app.room.player.held == leaf:
				mark("holding")
				phase = 2
				timer = 0
				deadline_ms = Time.get_ticks_msec() + 12000
			expired("physgun grab of the gate")
		2:
			app.room.get_node("HUD").controls.move_axis = Vector2(0, 1)
			timer += 1
			if timer < 55: return
			app.room.get_node("HUD").controls.move_axis = Vector2.ZERO
			app.room.player.velocity = Vector3.ZERO
			after_basis = leaf.global_basis
			var swing := before_basis.get_rotation_quaternion().angle_to(
					after_basis.get_rotation_quaternion())
			if swing < 0.15:
				fail("gate did not swing (%.2f rad)" % swing)
				return
			var hinge: Vector3 = leaf.get_meta("hinge", Vector3.ZERO)
			var radius: float = leaf.global_position.distance_to(hinge)
			if radius < 0.6 or radius > 1.5:
				fail("gate left its hinge (%.2f m)" % radius)
				return
			gate_position = leaf.global_position
			mark("gate_move", var_to_str(leaf.global_transform))
			print("host: gate swung %.2f rad, radius %.2f" % [swing, radius])
			app.room.player.request_action("grab")
			phase = 3
			deadline_ms = Time.get_ticks_msec() + 12000
		3:
			if not marked("ack_g1_gate"):
				expired("guest saw the gate move")
				return
			print("host: guest saw the gate move")
			mark("late")
			phase = 4
			deadline_ms = Time.get_ticks_msec() + 45000
		4:
			if not marked("joined_g3"):
				expired("late garage join")
				return
			if not marked("finish"):
				mark("finish")
				return
			if not marked("ack_end_g1") or not marked("ack_end_g2") or not marked("ack_end_g3"):
				expired("guest cleanup")
				return
			print("host: late joiner reached the garage")
			done = true
			print("PASS host")
			quit()

func guest_tick() -> void:
	if app.room == null or app.local_slot < 0: return
	if not marked("slot_" + role):
		mark("slot_" + role, str(app.local_slot))
	if role == "g3":
		late_guest()
		return
	if not marked("map_" + role):
		if app.room.scene_file_path != "res://Garage.tscn" or app.room.map_id != "garage":
			fail("joined map is " + app.room.scene_file_path + " / " + str(app.room.map_id))
			return
		for prop in app.room.props:
			if str(prop.get_meta("kind", "")) == "gate":
				gate_before = prop.global_basis
				break
		mark("map_" + role)
		print("%s: joined the garage props=%d" % [role, app.room.props.size()])
	if role == "g1":
		g1_play()
	if role == "g2" and marked("finish"):
		mark("finish_g2")
	if marked("finish_" + role):
		mark("ack_end_" + role)
		done = true
		print("PASS " + role)
		quit()

func g1_play() -> void:
	var hud = app.room.hud_controls
	# A guest may press a card, but the host's map still wins.
	if not marked("lock_g1"):
		if app.select_map("yard"):
			fail("guest changed the map choice")
			return
		if app.room.scene_file_path != "res://Garage.tscn" or app.map_id != "garage":
			fail("guest override changed the room")
			return
		if "Карту выбирает хозяин" not in app.status.text:
			fail("guest override refusal silent: " + app.status.text)
			return
		mark("lock_g1")
		print("g1: guest cannot override the map")
	if marked("gate_move") and not marked("ack_g1_gate"):
		var current = null
		for prop in app.room.props:
			if str(prop.get_meta("kind", "")) == "gate":
				current = prop
				break
		if current != null:
			var moved: float = current.global_position.distance_to(
					app.room.homes[current].origin if app.room.homes.has(current) else current.global_position)
			var angle: float = gate_before.get_rotation_quaternion().angle_to(
					current.global_basis.get_rotation_quaternion())
			if moved > 0.2 or angle > 0.15:
				mark("ack_g1_gate")
				print("g1: gate replication ok move=%.2f angle=%.2f" % [moved, angle])
	if marked("finish"):
		mark("finish_g1")

func late_guest() -> void:
	if marked("joined_g3"):
		if marked("finish") and not marked("ack_end_g3"):
			mark("finish_g3")
			mark("ack_end_g3")
			done = true
			print("PASS g3")
			quit()
		return
	if app.room.scene_file_path != "res://Garage.tscn" or app.room.map_id != "garage":
		fail("late joiner is in " + app.room.scene_file_path + " / " + str(app.map_id))
		return
	if app.room.props.size() != app.room.map_prop_count:
		fail("late joiner props %d" % app.room.props.size())
		return
	var leaf = null
	for prop in app.room.props:
		if str(prop.get_meta("kind", "")) == "gate":
			leaf = prop
			break
	if leaf == null:
		fail("late joiner has no gate")
		return
	if marked("gate_move"):
		var target: Transform3D = str_to_var(read("gate_move"))
		if leaf.global_position.distance_to(target.origin) > 0.7:
			fail("late gate mismatch %.2f" % leaf.global_position.distance_to(target.origin))
			return
	mark("joined_g3")
	print("g3: late garage ok props=%d" % app.room.props.size())
