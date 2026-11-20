extends SceneTree
## Four real Godot processes for sandbox step 1: host, g1, g2, late g3.
## Guests only press HUD buttons / send catalogue ids; the host does all
## placement, ownership, limit and reset work. Guests assert on their replicas.

const RING := [Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0), Vector3(0, 0, 1.5), Vector3(0, 0, -1.5)]
const PITCH := -0.25

var app
var role: String
var folder: String
var done := false
var final := false
var final_ms := 0
var start_ms := 0
var phase := 0
var timer := 0
var deadline_ms := 0
var slot_g1 := -1
var slot_g2 := -1
var barrel_id := 0
var small_id := 0
var tire_id := 0
var fill_row := 0
var fill_col := 0
var fill_attempts := 0
var bomb_stage := 0

func _initialize():
	call_deferred("start")

func start():
	var args := OS.get_cmdline_user_args()
	role = args[0]
	folder = args[1] + "/"
	start_ms = Time.get_ticks_msec()
	app = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(app)
	if role == "host":
		if app.host_game("127.0.0.1", true) != OK:
			fail("loopback bind")
			return
		mark("port", str(app.peer.host.get_local_port()))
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

func mark(key, value = "1"):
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

func fail(reason: String):
	if done: return
	done = true
	printerr(role, " failed (phase ", phase, "): ", reason)
	quit(1)

func expired(what: String) -> bool:
	if Time.get_ticks_msec() > deadline_ms:
		fail("timeout: " + what)
		return true
	return false

func tick():
	if done: return
	if Time.get_ticks_msec() - start_ms > 150000:
		fail("global timeout")
		return
	if role == "host":
		host_tick()
	else:
		guest_tick()

# ------------------------------------------------------------------ host ------

func actor_at(i: int):
	return app.room.player if i == 0 else app.guests[i - 1]

func arrange():
	for i in 4:
		var actor = actor_at(i)
		if not actor.visible: continue
		actor.global_transform = Transform3D(Basis(), RING[i] + Vector3.UP * 0.05)
		actor.look_at(Vector3(0, 0.05, 0))
		actor.eyes.rotation.x = PITCH
		actor.velocity = Vector3.ZERO
	app.room.get_node("HUD").controls.move_axis = Vector2.ZERO

func owner_of(prop) -> int:
	return int(prop.get_meta("owner", -1))

func prop_of_kind(kind: String):
	for prop in app.props:
		if str(prop.get_meta("kind")) == kind:
			return prop
	return null

func owner_slot(role_name: String) -> int:
	return readi("slot_" + role_name, -1) + 1

func all_marked(keys: Array) -> bool:
	for key in keys:
		if not marked(key): return false
	return true

func expect_files():
	var ids: Array[String] = []
	var kinds: Array[String] = []
	var owners: Array[String] = []
	var positions := []
	for prop in app.props:
		ids.append(str(int(prop.get_meta("prop_id", 0))))
		kinds.append(str(prop.get_meta("kind", "")))
		owners.append(str(owner_of(prop)))
		positions.append(prop.global_position)
	mark("expect_ids", ",".join(ids))
	mark("expect_kinds", ",".join(kinds))
	mark("expect_owners", ",".join(owners))
	mark("expect_positions", var_to_str(positions))
	mark("expect_count", str(app.props.size()))

func host_tick():
	if app.room == null: return
	if app.connected_guests() < 2 or not marked("slot_g1") or not marked("slot_g2"):
		return
	match phase:
		0:
			arrange()
			mark("phase1")
			print("host: two guests ready, props=%d" % app.props.size())
			phase = 1
			deadline_ms = Time.get_ticks_msec() + 12000
		1:
			if app.props.size() != 9:
				expired("guest barrel spawn")
				return
			var barrel = prop_of_kind("barrel")
			if barrel == null:
				expired("no barrel in host props")
				return
			if owner_of(barrel) != owner_slot("g1"):
				fail("barrel owner %d != g1 %d" % [owner_of(barrel), owner_slot("g1")])
				return
			barrel_id = int(barrel.get_meta("prop_id"))
			var distance: float = barrel.global_position.distance_to(actor_at(owner_slot("g1")).global_position)
			if distance < 0.8 or distance > 3.2:
				fail("barrel not placed in front of g1 (%.2f)" % distance)
				return
			if barrel.global_position.y < 0.2:
				fail("barrel not resting on the floor")
				return
			if not all_marked(["ack_g1_1", "seen1_g1", "seen1_g2"]):
				expired("barrel replication")
				return
			print("host: guest barrel id=%d owner=%d dist=%.2f" % [barrel_id, owner_of(barrel), distance])
			mark("phase2")
			phase = 2
			deadline_ms = Time.get_ticks_msec() + 12000
		2:
			if app.props.size() != 11:
				expired("concurrent guest spawns")
				return
			var crate = prop_of_kind("small_crate")
			var tire = prop_of_kind("tire")
			if crate == null or tire == null:
				expired("missing concurrent props")
				return
			if owner_of(crate) != owner_slot("g1") or owner_of(tire) != owner_slot("g2"):
				fail("concurrent ownership wrong: crate=%d tire=%d" % [owner_of(crate), owner_of(tire)])
				return
			small_id = int(crate.get_meta("prop_id"))
			tire_id = int(tire.get_meta("prop_id"))
			if small_id == tire_id or small_id == barrel_id or tire_id == barrel_id:
				fail("duplicate prop ids on the wire")
				return
			if not all_marked(["ack_g1_2", "ack_g2_2", "seen2_g1", "seen2_g2"]):
				expired("concurrent replication")
				return
			print("host: concurrent spawns ids %d/%d owners %d/%d" % [small_id, tire_id, owner_of(crate), owner_of(tire)])
			mark("tire_id", str(tire_id))
			mark("phase3")
			phase = 3
			deadline_ms = Time.get_ticks_msec() + 12000
		3:
			if not marked("ack_g1_3"):
				expired("g1 foreign delete request")
				return
			timer += 1
			if timer < 25: return
			if app.room.find_prop(tire_id) == null:
				fail("g1 deleted g2's prop")
				return
			if not marked("refused_g1"):
				expired("g1 never saw the foreign-delete refusal")
				return
			if app.props.size() != 11:
				fail("foreign delete changed the prop count")
				return
			if bomb_stage == 0:
				mark("bomb")
				bomb_stage = 1
				return
			if not marked("refused_bomb"):
				expired("g1 unknown-id refusal")
				return
			if app.props.size() != 11:
				fail("unknown id changed the prop count")
				return
			print("host: foreign delete refused, tire still %d" % tire_id)
			print("host: unknown id refused")
			mark("phase4")
			phase = 4
			deadline_ms = Time.get_ticks_msec() + 12000
		4:
			if app.props.size() != 10:
				expired("g1 delete last")
				return
			if app.room.find_prop(small_id) != null:
				fail("g1's last prop was not the one deleted")
				return
			if app.room.find_prop(barrel_id) == null:
				fail("delete removed an older prop")
				return
			if not all_marked(["ack_g1_4", "seen4_g1", "seen4_g2"]):
				expired("delete replication")
				return
			print("host: guest delete replicated, props=%d" % app.props.size())
			app.room.get_node("HUD").controls.spawn_buttons["ladder"].pressed.emit()
			mark("phase5")
			phase = 5
			deadline_ms = Time.get_ticks_msec() + 12000
		5:
			if app.props.size() != 11:
				expired("host UI spawn")
				return
			if not all_marked(["seen5_g1", "seen5_g2"]):
				expired("host spawn replication")
				return
			print("host: host UI spawn ok props=%d, filling map" % app.props.size())
			mark("filling")
			phase = 6
			timer = 0
			fill_row = 0
			fill_col = 0
			deadline_ms = Time.get_ticks_msec() + 20000
		6:
			if app.props.size() >= 60:
				app.broadcast_props()
				mark("filled")
				print("host: limit reached props=%d attempts=%d" % [app.props.size(), fill_attempts])
				phase = 7
				timer = 0
				deadline_ms = Time.get_ticks_msec() + 15000
				return
			if fill_col >= 10:
				fill_col = 0
				fill_row += 1
			if fill_row >= 8:
				expired("could not fill the map (%d props)" % app.props.size())
				return
			var x := -5.6 + fill_col * 1.25
			var z := 4.6 - fill_row * 1.25
			app.room.player.global_position = Vector3(x, 0.05, z)
			app.room.player.velocity = Vector3.ZERO
			app.room.spawn_for("tire", 0, app.room.player)
			fill_attempts += 1
			fill_col += 1
		7:
			timer += 1
			if timer < 35: return
			expect_files()
			mark("late")
			phase = 8
			deadline_ms = Time.get_ticks_msec() + 45000
		8:
			if not marked("limit_g2"):
				expired("g2 limit refusal")
				return
			if app.props.size() != 60:
				fail("refused over-limit spawn still changed host props")
				return
			if not marked("joined_g3"):
				expired("late guest roster")
				return
			if not all_marked(["seen60_g1", "seen60_g2"]):
				expired("limits did not reach the early guests")
				return
			print("host: limit refused and late join ok props=%d" % app.props.size())
			mark("phase9")
			phase = 9
			timer = 0
			deadline_ms = Time.get_ticks_msec() + 20000
		9:
			if app.props.size() != 8:
				expired("guest-requested return")
				return
			for prop in app.props:
				if prop.global_position.distance_to(app.room.homes[prop].origin) > 0.35:
					fail("original prop did not return home")
					return
			for i in 4:
				var actor = actor_at(i)
				if actor.visible and actor.global_position.distance_to(actor.spawn.origin) > 0.45:
					fail("player %d did not respawn" % i)
					return
			if not all_marked(["ack_g2_9", "seen8_g1", "seen8_g2", "seen8_g3"]):
				expired("guest reset replication")
				return
			print("host: guest reset cleared spawned props")
			mark("phase10")
			phase = 10
			deadline_ms = Time.get_ticks_msec() + 10000
		10:
			app.room.get_node("HUD").controls.spawn_buttons["barrel"].pressed.emit()
			mark("phase10")
			phase = 11
			timer = 0
			deadline_ms = Time.get_ticks_msec() + 15000
		11:
			if app.props.size() != 9:
				expired("host spawn after reset")
				return
			if not all_marked(["seen9b_g1", "seen9b_g2", "seen9b_g3"]):
				expired("host spawn after reset did not replicate")
				return
			timer += 1
			if timer < 20: return
			app.room.get_node("HUD").controls.reset_button.pressed.emit()
			mark("phase11")
			phase = 12
			deadline_ms = Time.get_ticks_msec() + 12000
		12:
			if app.props.size() != 8:
				expired("host return_all after reset")
				return
			if not all_marked(["seen8c_g1", "seen8c_g2", "seen8c_g3"]):
				expired("host reset replication")
				return
			print("host: host reset ok")
			done = true
			print("PASS host")
			quit()

# ----------------------------------------------------------------- guests -----

func ack(n: int):
	mark("ack_%s_%d" % [role, n])

func acked(n: int) -> bool:
	return marked("ack_%s_%d" % [role, n])

func toast_text() -> String:
	return app.room.toast.text if app.room != null else ""

func roster_csv() -> String:
	var ids: Array[String] = []
	for prop in app.props:
		ids.append(str(int(prop.get_meta("prop_id", 0))))
	return ",".join(ids)

func kinds_csv() -> String:
	var out: Array[String] = []
	for prop in app.props:
		out.append(str(prop.get_meta("kind", "")))
	return ",".join(out)

func owners_csv() -> String:
	var out: Array[String] = []
	for prop in app.props:
		out.append(str(int(prop.get_meta("owner", -1))))
	return ",".join(out)

func g3_welcome_check():
	if role != "g3" or marked("joined_g3") or app.local_slot < 0 or not marked("late"):
		return
	var expected_count := readi("expect_count", -1)
	if app.props.size() != expected_count:
		fail("late join received %d props, expected %d" % [app.props.size(), expected_count])
		return
	if roster_csv() != read("expect_ids"):
		fail("late join ids mismatch")
		return
	if kinds_csv() != read("expect_kinds"):
		fail("late join kinds mismatch")
		return
	if owners_csv() != read("expect_owners"):
		fail("late join owners mismatch")
		return
	var positions = str_to_var(read("expect_positions"))
	if not positions is Array or positions.size() != app.props.size():
		fail("late join position snapshot malformed")
		return
	var worst := 0.0
	var close := 0
	for i in app.props.size():
		var delta: float = app.props[i].global_position.distance_to(positions[i])
		worst = maxf(worst, delta)
		if delta <= 0.5:
			close += 1
		if delta > 1.6:
			fail("late join prop %d off by %.2f" % [i, delta])
			return
	# The yard keeps simulating while g3 connects, so spawned props can still
	# be settling; the roster + most transforms must already match.
	if close < app.props.size() * 3 / 4:
		fail("late join transforms too stale (%d/%d close)" % [close, app.props.size()])
		return
	if app.room.counter.text != "Предметы %d/60" % expected_count:
		fail("late join counter: " + app.room.counter.text)
		return
	if not app.guests[app.local_slot].eyes.current:
		fail("late join has no own camera")
		return
	mark("joined_g3")
	print("g3: late roster ok props=%d worst=%.2f" % [app.props.size(), worst])

func guest_tick():
	if app.room == null: return
	if final:
		if Time.get_ticks_msec() - final_ms > 8000:
			done = true
			print("PASS " + role)
			quit()
		return
	if app.local_slot < 0: return
	g3_welcome_check()
	if not marked("slot_" + role):
		mark("slot_" + role, str(app.local_slot))
	var hud = app.room.get_node("HUD").controls
	if marked("phase1") and role in ["g1", "g2"]:
		if role == "g1" and not acked(1):
			hud.spawn_buttons["barrel"].pressed.emit()
			ack(1)
		if not marked("seen1_" + role) and app.props.size() == 9:
			mark("seen1_" + role)
	if marked("phase2") and role in ["g1", "g2"]:
		if not acked(2):
			hud.spawn_buttons["small_crate" if role == "g1" else "tire"].pressed.emit()
			ack(2)
		if not marked("seen2_" + role) and app.props.size() == 11:
			mark("seen2_" + role)
	if marked("phase3") and role == "g1":
		if not acked(3):
			app.request_delete.rpc_id(1, readi("tire_id"))
			ack(3)
		if not marked("refused_g1") and "чужой" in toast_text():
			mark("refused_g1")
		if marked("bomb") and not marked("sent_bomb"):
			app.request_spawn.rpc_id(1, "bomb")
			mark("sent_bomb")
		if marked("sent_bomb") and not marked("refused_bomb") and "Неизвестный предмет" in toast_text():
			mark("refused_bomb")
	if marked("phase4") and role == "g1":
		if not acked(4):
			hud.delete_button.pressed.emit()
			ack(4)
		if not marked("seen4_" + role) and app.props.size() == 10:
			mark("seen4_" + role)
	if marked("phase4") and role == "g2":
		if not marked("seen4_g2") and app.props.size() == 10:
			mark("seen4_g2")
	if marked("phase5"):
		if not marked("seen5_" + role) and app.props.size() == 11:
			mark("seen5_" + role)
	if marked("filled") and app.props.size() == 60:
		if not marked("seen60_" + role):
			mark("seen60_" + role)
		if role == "g2" and not acked(7):
			hud.spawn_buttons["small_crate"].pressed.emit()
			ack(7)
		if role == "g2" and not marked("limit_g2") and "Лимит предметов" in toast_text():
			mark("limit_g2")
	if marked("phase9"):
		if role == "g2" and not acked(9):
			hud.reset_button.pressed.emit()
			ack(9)
		if not marked("seen8_" + role) and app.props.size() == 8:
			mark("seen8_" + role)
	if marked("phase10"):
		if not marked("seen9b_" + role) and app.props.size() == 9:
			mark("seen9b_" + role)
	if marked("phase11"):
		if not marked("seen8c_" + role) and app.props.size() == 8:
			mark("seen8c_" + role)
			final = true
			final_ms = Time.get_ticks_msec()
			app.multiplayer.server_disconnected.connect(func():
				if done: return
				done = true
				print("PASS " + role)
				quit())
