extends SceneTree
## Four real Godot processes: host, g1, g2 and a late-joining g3.
## The host arranges poses; every interaction goes through HUD callbacks, RPCs,
## raycasts and real physics. Guests only write "ack" files about their replicas.

const RING := [Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0), Vector3(0, 0, 1.5), Vector3(0, 0, -1.5)]
const PITCH := -0.5
const BRIDGE_CENTER := Vector3(0, 0.09, 8.2)

var app
var role: String
var folder: String
var done := false
var start_ms := 0
var phase := 0
var timer := 0
var retry := 0
var deadline_ms := 0
var winner := -1
var handoff_role := ""
var dc_seen := false
var dc_y := 0.0
var guest_pressed := false
var thrown := false
var bridge_board
var final := false
var final_ms := 0
var throw_from := Vector3.ZERO
var throw_max := 0.0
var throw_speed := 0.0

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
		app.multiplayer.peer_disconnected.connect(func(_id): dc_seen = true)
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

func readv(key: String) -> Vector3:
	var v = str_to_var(read(key, "Vector3(0, 0, 0)"))
	return v if v is Vector3 else Vector3.ZERO

func fail(reason: String):
	if done: return
	done = true
	printerr(role, " failed: ", reason)
	quit(1)

func expired(what: String) -> bool:
	if Time.get_ticks_msec() > deadline_ms:
		fail("timeout: " + what)
		return true
	return false

func tick():
	if done: return
	if Time.get_ticks_msec() - start_ms > 90000:
		fail("global timeout")
		return
	if role == "host":
		host_tick()
	else:
		guest_tick()

# ---------------------------------------------------------------- host ------

func actor_at(i: int):
	return app.room.player if i == 0 else app.guests[i - 1]

func guest_index(role_name: String) -> int:
	return readi("slot_" + role_name, -1)

func actor_index(role_name: String) -> int:
	return guest_index(role_name) + 1

func holders_of(prop) -> Array:
	var out := []
	for i in 4:
		if actor_at(i).held == prop: out.append(i)
	return out

func arrange():
	var c = app.crates[0]
	c.global_transform = app.room.homes[c]
	c.linear_velocity = Vector3.ZERO
	c.angular_velocity = Vector3.ZERO
	c.sleeping = false
	for i in 4:
		var a = actor_at(i)
		if not a.visible: continue
		a.global_transform = Transform3D(Basis(), RING[i] + Vector3.UP * 0.05)
		a.look_at(Vector3(0, 0.05, 0))
		a.eyes.rotation.x = PITCH
		a.velocity = Vector3.ZERO

func stop_host_player():
	app.room.get_node("HUD").controls.move_axis = Vector2.ZERO
	app.room.player.velocity = Vector3.ZERO

func host_tick():
	var c = app.crates[0]
	match phase:
		0:
			if app.connected_guests() < 2 or not marked("slot_g1") or not marked("slot_g2"):
				return
			arrange()
			mark("phase1")
			phase = 1
			deadline_ms = Time.get_ticks_msec() + 8000
		1:
			var hint: String = app.room.get_node("HUD/Hint").text
			if not ("3/4" in hint and "Гость 1" in hint and "Гость 2" in hint):
				fail("room roster not shown: " + hint)
				return
			if not (marked("ack_g1_1") and marked("ack_g2_1")):
				expired("guests reached the ring")
				return
			print("host: roster ok")
			arrange()
			mark("phase2")
			phase = 22
			timer = 0
			deadline_ms = Time.get_ticks_msec() + 8000
		22:
			# Everyone competes, but the host joins a few ticks later so both a
			# guest winner and the host winner paths get exercised by CI runs.
			timer += 1
			if timer < 3: return
			app.room.get_node("HUD").controls.action_requested.emit("grab")
			phase = 2
			timer = 0
			deadline_ms = Time.get_ticks_msec() + 8000
		2:
			if not (marked("ack_g1_2") and marked("ack_g2_2")):
				expired("competing grabs")
				return
			timer += 1
			var owners := holders_of(c)
			if owners.is_empty():
				expired("no grab winner")
				return
			if timer < 8: return
			if owners.size() != 1:
				fail("competing grabs produced %d owners" % owners.size())
				return
			winner = owners[0]
			mark("winner", str(winner))
			print("host: one grab owner actor=%d" % winner)
			if winner == 0:
				app.room.get_node("HUD").controls.action_requested.emit("grab")
			mark("phase3")
			phase = 3
			deadline_ms = Time.get_ticks_msec() + 8000
		3:
			if not (marked("ack_g1_3") and marked("ack_g2_3")):
				expired("release")
				return
			if not holders_of(c).is_empty(): return
			arrange()
			handoff_role = "g2" if winner == actor_index("g1") else "g1"
			mark("handoff", handoff_role)
			mark("phase4")
			phase = 4
			deadline_ms = Time.get_ticks_msec() + 8000
		4:
			if not marked("ack_%s_4" % handoff_role):
				expired("handoff")
				return
			if holders_of(c).size() != 1 or actor_at(actor_index(handoff_role)).held != c:
				fail("handoff did not transfer to " + handoff_role)
				return
			print("host: handoff ok -> " + handoff_role)
			mark("throw", handoff_role)
			mark("phase5")
			phase = 5
			throw_from = c.global_position
			throw_max = 0.0
			throw_speed = 0.0
			deadline_ms = Time.get_ticks_msec() + 8000
		5:
			throw_max = maxf(throw_max, c.global_position.distance_to(throw_from))
			throw_speed = maxf(throw_speed, c.linear_velocity.length())
			if not marked("ack_%s_5" % handoff_role):
				expired("throw")
				return
			if c.has_meta("holder"):
				fail("throw left the prop held")
				return
			if throw_speed < 3.0:
				fail("throw lacked impulse (speed %.2f, moved %.2f)" % [throw_speed, throw_max])
				return
			arrange()
			mark("phase6")
			phase = 6
			deadline_ms = Time.get_ticks_msec() + 8000
		6:
			if not marked("ack_g2_6"):
				expired("g2 grab before disconnect")
				return
			if actor_at(actor_index("g2")).held != c:
				fail("g2 did not hold the crate before disconnecting")
				return
			dc_y = c.global_position.y
			mark("phase7")
			phase = 7
			deadline_ms = Time.get_ticks_msec() + 12000
		7:
			if not dc_seen:
				expired("guest disconnect")
				return
			if c.has_meta("holder"):
				fail("disconnected holder kept the prop")
				return
			if c.gravity_scale != 1.0:
				fail("disconnect did not restore gravity")
				return
			for i in 4:
				if c.get_collision_exceptions().has(actor_at(i)):
					fail("disconnect kept a collision exception")
					return
			if c.global_position.y > dc_y - 0.1:
				expired("released prop fall (%.2f -> %.2f)" % [dc_y, c.global_position.y])
				return
			print("host: disconnect restored prop")
			# Hand the crate to g1, then reset the room while it is held.
			arrange()
			mark("phase7b")
			phase = 21
			deadline_ms = Time.get_ticks_msec() + 8000
		21:
			if not marked("ack_g1_7b"):
				expired("g1 grab before return to room")
				return
			var holder = actor_at(actor_index("g1"))
			if holder.held != c:
				fail("g1 is not holding before the return-to-room reset")
				return
			app.room.player.global_position = Vector3(1.0, 0.05, 2.0)
			app.room.player.velocity = Vector3.ZERO
			app.room.return_button.pressed.emit()
			mark("phase8")
			phase = 8
			deadline_ms = Time.get_ticks_msec() + 8000
		8:
			if not marked("ack_g1_8"):
				expired("host return to room")
				return
			if c.global_position.distance_to(app.room.homes[c].origin) > 0.15:
				expired("crate did not return home")
				return
			if app.room.player.global_position.distance_to(app.room.player.spawn.origin) > 0.25:
				expired("host did not return to spawn")
				return
			if c.has_meta("holder") or actor_at(actor_index("g1")).held != null:
				fail("return to room did not clear the held prop")
				return
			print("host: return cleared held prop")
			c.global_transform = Transform3D(Basis(), Vector3(-2.0, 0.5, 2.5))
			c.linear_velocity = Vector3.ZERO
			c.angular_velocity = Vector3.ZERO
			mark("phase9")
			phase = 9
			deadline_ms = Time.get_ticks_msec() + 8000
		9:
			if not marked("ack_g1_9"):
				expired("guest-requested return to room")
				return
			if c.global_position.distance_to(app.room.homes[c].origin) > 0.15:
				expired("guest reset did not reach the host")
				return
			c.global_transform = Transform3D(Basis(), Vector3(-1.5, 0.45, 1.5))
			c.linear_velocity = Vector3.ZERO
			c.angular_velocity = Vector3.ZERO
			var board = app.boards[0]
			board.global_transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(1.2, app.room.BOARD_THICK / 2 + 0.02, 3.0))
			board.linear_velocity = Vector3.ZERO
			board.angular_velocity = Vector3.ZERO
			app.room.player.global_position = Vector3(0, 0.05, 1.8)
			app.room.player.velocity = Vector3.ZERO
			mark("expect_crate", var_to_str(c.global_position))
			mark("expect_board", var_to_str(board.global_position))
			mark("expect_host", var_to_str(app.room.player.global_position))
			mark("expect_g1", var_to_str(actor_at(actor_index("g1")).global_position))
			mark("late")
			phase = 10
			deadline_ms = Time.get_ticks_msec() + 30000
		10:
			if app.connected_guests() < 2:
				expired("late guest connection")
				return
			if not marked("joined_g3"):
				expired("late guest state")
				return
			if not marked("ack_g1_10"):
				expired("guest acknowledged late join")
				return
			mark("bad_cmd")
			phase = 20
			deadline_ms = Time.get_ticks_msec() + 8000
		20:
			if not marked("ack_bad_g3"):
				expired("late guest injected a bad command")
				return
			var slot := guest_index("g3")
			if not app.inputs[slot].move_axis.is_finite() or app.inputs[slot].move_axis.length() > 0.01:
				fail("host accepted a non-finite guest axis")
				return
			if not app.guests[slot].pending.is_empty():
				fail("host queued actions from a rejected packet")
				return
			print("host: rejected non-finite command")
			app.room.player.global_position = Vector3(0.5, 0.05, 2.0)
			app.room.player.velocity = Vector3.ZERO
			mark("sync_target", var_to_str(app.room.player.global_position))
			mark("phase11")
			phase = 11
			deadline_ms = Time.get_ticks_msec() + 8000
		11:
			if not (marked("ack_g1_11") and marked("ack_g3_11")):
				expired("late guest sync")
				return
			bridge_board = app.boards[0]
			bridge_board.global_transform = Transform3D(Basis(), Vector3(0, app.room.BOARD_THICK / 2 + 0.01,
					(app.room.PIT_NEAR + app.room.PIT_FAR) * 0.5))
			bridge_board.linear_velocity = Vector3.ZERO
			bridge_board.angular_velocity = Vector3.ZERO
			bridge_board.sleeping = false
			timer = 0
			phase = 12
		12:
			timer += 1
			if timer < 70: return
			if bridge_board.global_position.y < -0.2:
				fail("bridge board fell into the pit")
				return
			app.room.player.global_position = Vector3(0, 0.05, 4.4)
			app.room.player.rotation = Vector3.ZERO
			app.room.player.eyes.rotation.x = 0
			app.room.player.velocity = Vector3.ZERO
			app.room.get_node("HUD").controls.move_axis = Vector2(0, 1)
			mark("phase12")
			phase = 13
			deadline_ms = Time.get_ticks_msec() + 10000
		13:
			var p: Vector3 = app.room.player.global_position
			if p.z > app.room.PIT_FAR + 0.5:
				stop_host_player()
				if p.y < -0.2:
					fail("host fell while crossing the board")
					return
				mark("host_crossed")
				print("host: crossed bridge z=%.2f" % p.z)
				phase = 14
				deadline_ms = Time.get_ticks_msec() + 8000
			else:
				expired("host did not cross the pit (z=%.2f)" % p.z)
		14:
			if not (marked("ack_g1_12") and marked("ack_g3_12")):
				expired("guests saw the crossing")
				return
			app.room.get_node("HUD").controls.move_axis = Vector2(0, -1)
			mark("phase13")
			phase = 15
			deadline_ms = Time.get_ticks_msec() + 10000
		15:
			var back: Vector3 = app.room.player.global_position
			if back.z < app.room.PIT_NEAR - 1.0 and back.y > -0.2:
				stop_host_player()
				app.room.player.global_position = Vector3(0, 0.05, 5.1)
				app.room.player.rotation = Vector3(0, PI, 0)
				app.room.player.eyes.rotation.x = -1.15
				app.room.player.velocity = Vector3.ZERO
				timer = 0
				phase = 16
				deadline_ms = Time.get_ticks_msec() + 8000
			else:
				expired("host did not walk back")
		16:
			timer += 1
			if timer == 6:
				app.room.player.request_action("grab")
			if timer < 14: return
			if app.room.player.held != bridge_board:
				fail("could not grab the bridge board to dismantle it")
				return
			app.room.get_node("HUD").controls.move_axis = Vector2(0, 1)
			timer = 0
			phase = 17
		17:
			timer += 1
			if timer < 30: return
			stop_host_player()
			if bridge_board.global_position.distance_to(BRIDGE_CENTER) < 0.4:
				fail("board did not move when pulled")
				return
			print("host: dismantled board z=%.2f" % bridge_board.global_position.z)
			app.room.player.request_action("grab")
			phase = 18
			timer = 0
			deadline_ms = Time.get_ticks_msec() + 8000
		18:
			timer += 1
			if timer == 6:
				app.room.return_button.pressed.emit()
				mark("phase14")
			if timer < 16: return
			if bridge_board.global_position.distance_to(app.room.homes[bridge_board].origin) > 0.15:
				expired("dismantled board did not return home")
				return
			phase = 19
			deadline_ms = Time.get_ticks_msec() + 8000
		19:
			if not (marked("ack_g1_14") and marked("ack_g3_14")):
				expired("guests saw the final reset")
				return
			done = true
			print("PASS host")
			quit()

# --------------------------------------------------------------- guest ------

func ack(n: int):
	mark("ack_%s_%d" % [role, n])

func acked(n: int) -> bool:
	return marked("ack_%s_%d" % [role, n])

func active(n: int) -> bool:
	return role != "g3" or n >= 10

func near_ring(mine) -> bool:
	return mine.global_position.distance_to(RING[app.local_slot + 1] + Vector3.UP * 0.05) < 0.4

func g3_welcome_check():
	if role != "g3" or marked("joined_g3") or app.local_slot < 0 or not marked("late"): return
	if app.props.size() != 8:
		fail("late join received %d props" % app.props.size())
		return
	var expect = readv("expect_crate")
	if app.crates[0].global_position.distance_to(expect) > 0.3:
		fail("late join crate mismatch (%.2f)" % app.crates[0].global_position.distance_to(expect))
		return
	if app.boards[0].global_position.distance_to(readv("expect_board")) > 0.3:
		fail("late join board mismatch")
		return
	if app.room.player.global_position.distance_to(readv("expect_host")) > 0.4:
		fail("late join host pose mismatch")
		return
	var other = app.guests[readi("slot_g1", 0)]
	if other.global_position.distance_to(readv("expect_g1")) > 0.4:
		fail("late join guest pose mismatch")
		return
	if not app.guests[app.local_slot].eyes.current:
		fail("late join has no own camera")
		return
	mark("joined_g3")
	print("g3: late state ok props=%d" % app.props.size())

func guest_tick():
	if app.room == null: return
	if final:
		if Time.get_ticks_msec() - final_ms > 8000:
			done = true
			print("PASS " + role)
			quit()
		return
	if app.local_slot < 0: return
	var mine = app.guests[app.local_slot]
	var hud = app.room.get_node("HUD").controls
	var c = app.crates[0]
	if not marked("slot_" + role):
		mark("slot_" + role, str(app.local_slot))
	g3_welcome_check()
	if retry > 0: retry -= 1
	if active(1) and marked("phase1") and not acked(1):
		if near_ring(mine) and mine.held == null: ack(1)
	if active(2) and marked("phase2") and not acked(2):
		hud.action_requested.emit("grab")
		ack(2)
	if active(3) and marked("phase3") and not acked(3):
		if readi("winner", -1) == app.local_slot + 1:
			hud.action_requested.emit("grab")
		ack(3)
	if active(4) and marked("phase4") and not acked(4) and read("handoff") == role:
		if mine.held == c:
			ack(4)
		elif retry == 0:
			hud.action_requested.emit("grab")
			retry = 10
	if active(5) and marked("phase5") and not acked(5) and read("throw") == role:
		if not thrown and mine.held == c:
			hud.action_requested.emit("throw")
			thrown = true
		if thrown and mine.held == null:
			ack(5)
	if active(6) and marked("phase6") and not acked(6) and role == "g2":
		if mine.held == c:
			ack(6)
		elif retry == 0:
			hud.action_requested.emit("grab")
			retry = 10
	if active(7) and marked("phase7b") and role == "g1" and not marked("ack_g1_7b"):
		if mine.held == c:
			mark("ack_g1_7b")
		elif retry == 0:
			hud.action_requested.emit("grab")
			retry = 10
	if marked("bad_cmd") and role == "g3" and not marked("ack_bad_g3"):
		# Stop the normal input stream, then inject a non-finite packet.
		app.set_physics_process(false)
		app.command.rpc_id(1, Vector2(INF, NAN), Vector2(NAN, INF), ["__bad__", "jump"])
		mark("ack_bad_g3")
	if marked("phase7") and role == "g2":
		app.leave_game()
		done = true
		print("PASS g2")
		quit()
		return
	if active(8) and marked("phase8") and not acked(8):
		if c.global_position.distance_to(app.room.homes[c].origin) < 0.2 \
				and mine.global_position.distance_to(mine.spawn.origin) < 0.35:
			ack(8)
	if active(9) and marked("phase9") and not acked(9):
		if role == "g1" and not guest_pressed:
			app.room.return_button.pressed.emit()
			guest_pressed = true
		if c.global_position.distance_to(app.room.homes[c].origin) < 0.2:
			ack(9)
	if active(10) and marked("late") and not acked(10):
		if role == "g1": ack(10)
	if marked("phase11") and not acked(11):
		if app.room.player.global_position.distance_to(readv("sync_target")) < 0.4:
			ack(11)
	if marked("phase12") and not acked(12):
		var hp: Vector3 = app.room.player.global_position
		if hp.z > app.room.PIT_FAR + 0.3 and hp.y > -0.3:
			ack(12)
	if marked("phase13") and not acked(13):
		if app.boards[0].global_position.distance_to(BRIDGE_CENTER) > 0.6:
			ack(13)
	if marked("phase14") and not acked(14):
		var b = app.boards[0]
		if b.global_position.distance_to(app.room.homes[b].origin) < 0.25:
			ack(14)
			# Let the host finish first so the teardown has no in-flight packets.
			final = true
			final_ms = Time.get_ticks_msec()
			app.multiplayer.server_disconnected.connect(func():
				if done: return
				done = true
				print("PASS " + role)
				quit())
