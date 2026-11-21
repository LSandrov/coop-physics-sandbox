extends "res://tests/sandbox_probe4.gd"
## Step 4 LAN: host + g1 + g2, then late g3. A guest fires the fictional pistol
## at a crate (refused) and at one of two welded boards (broken). The host keeps
## the partner board, drops the dead weld, and the late joiner must receive the
## reduced board count; reset restores the three original boards.

var board_a := 0
var board_b := 0
var crate_id := 0

func start():
	var args := OS.get_cmdline_user_args()
	if args[0] == "g3":
		var end := Time.get_ticks_msec() + 60000
		while not FileAccess.file_exists(args[1] + "/late"):
			if Time.get_ticks_msec() > end:
				fail("late gate")
				return
			await process_frame
	super.start()

func host_tick():
	if app.room == null: return
	# Only the opening needs two guests; they may leave as soon as they have
	# acknowledged the reset, while the host still waits for every end mark.
	if phase == 0 and (app.connected_guests() < 2 or not marked("slot_g1") or not marked("slot_g2")):
		return
	match phase:
		0:
			var actor = actor_at(owner_slot("g1"))
			var a = app.boards[0]
			var b = app.boards[1]
			board_a = int(a.get_meta("prop_id"))
			board_b = int(b.get_meta("prop_id"))
			crate_id = int(app.crates[0].get_meta("prop_id"))
			app.room.install_link(a, b, "weld", a.global_position.distance_to(b.global_position) + 0.7, true)
			app.room.links_changed.emit()
			actor.global_position = Vector3(0, 0.05, 2.0)
			actor.rotation = Vector3.ZERO
			actor.velocity = Vector3.ZERO
			actor.eyes.look_at(app.crates[0].global_position)
			mark("aim_crate")
			phase = 1
			deadline_ms = Time.get_ticks_msec() + 20000
		1:
			if not marked("ack_crate"):
				expired("guest crate refusal")
				return
			if app.props.size() != 8 or app.room.find_prop(crate_id) == null:
				fail("guest damaged a crate")
				return
			var actor2 = actor_at(owner_slot("g1"))
			actor2.global_position = Vector3(-4.8, 0.05, 0.6)
			actor2.velocity = Vector3.ZERO
			actor2.eyes.look_at(app.room.find_prop(board_a).global_position)
			mark("aim_board")
			phase = 2
			deadline_ms = Time.get_ticks_msec() + 20000
		2:
			if not marked("ack_broke_g1"):
				expired("guest board break")
				return
			if app.props.size() != 7:
				fail("host prop count after the break: %d" % app.props.size())
				return
			if app.room.find_prop(board_a) != null:
				fail("board survived two guest hits")
				return
			if app.room.find_prop(board_b) == null:
				fail("welded partner was destroyed")
				return
			if not app.room.links.is_empty():
				fail("weld survived the broken board")
				return
			if not marked("ack_see_g2"):
				expired("break replication")
				return
			print("host: guest shot broke one board, partner %d kept, links=%d" % [board_b, app.room.links.size()])
			mark("late")
			phase = 3
			deadline_ms = Time.get_ticks_msec() + 60000
		3:
			if not marked("joined_g3"):
				expired("late join")
				return
			app.return_to_room()
			mark("reset")
			phase = 4
			deadline_ms = Time.get_ticks_msec() + 20000
		4:
			if app.props.size() != 8 or app.boards.size() != 3:
				expired("reset restore")
				return
			for i in 3:
				if int(app.boards[i].get_meta("prop_id")) != 4 + i:
					fail("restored board %d has id %d" % [i, int(app.boards[i].get_meta("prop_id"))])
					return
				var spec: Dictionary = app.room.original_boards[i]
				if app.boards[i].global_position.distance_to(spec["transform"].origin) > 0.4:
					fail("restored board %d is not home" % i)
					return
			if not all_marked(["end_g1", "end_g2", "end_g3"]):
				expired("reset replication")
				return
			print("host: reset restored three boards")
			done = true
			print("PASS host")
			quit()

func guest_tick():
	if app.room == null: return
	if app.local_slot < 0: return
	if not marked("slot_" + role):
		mark("slot_" + role, str(app.local_slot))
	if marked("reset"):
		if app.props.size() == 8 and app.boards.size() == 3 and app.room.board_counter.text == "Доски 3/3":
			mark("end_" + role)
			done = true
			print("PASS " + role)
			quit()
		return
	g3_join()
	if role == "g1": g1_play()
	elif role == "g2": g2_watch()

func g3_join():
	if role != "g3" or marked("joined_g3") or not marked("late"): return
	if app.props.size() != 7:
		fail("late join props %d" % app.props.size())
		return
	if app.boards.size() != 2:
		fail("late join boards %d" % app.boards.size())
		return
	if app.room.board_counter.text != "Доски 2/3":
		fail("late join counter: " + app.room.board_counter.text)
		return
	if not app.room.links.is_empty():
		fail("late join received a dead weld")
		return
	var boards := 0
	for prop in app.props:
		if str(prop.get_meta("kind", "")) == "board": boards += 1
	if boards != 2:
		fail("late join board kinds %d" % boards)
		return
	mark("joined_g3")
	print("g3: late roster ok boards=2")

func g1_play():
	var hud = app.room.hud_controls
	if marked("aim_crate") and not marked("ack_crate"):
		if not marked("picked"):
			hud.action_requested.emit("pistol")
			mark("picked")
		if hud.tool_status == 22 and not marked("fired_crate"):
			hud.action_requested.emit("grab")
			mark("fired_crate")
		if marked("fired_crate") and toast_text().contains("Только доски"):
			if app.props.size() != 8:
				fail("crate vanished on the guest replica")
				return
			mark("ack_crate")
	if marked("aim_board") and not marked("ack_broke_g1"):
		if hud.tool_status == 21 and not marked("fired_board1"):
			hud.action_requested.emit("grab")
			mark("fired_board1")
		if marked("fired_board1") and not marked("seen_hit") and toast_text().contains("Попадание"):
			if hud.hit_flash <= 0.0:
				fail("guest saw no hit flash")
				return
			mark("seen_hit")
			timer = 0
		if marked("seen_hit") and not marked("fired_board2"):
			timer += 1
			if timer >= 12:
				hud.action_requested.emit("grab")
				mark("fired_board2")
		if marked("fired_board2") and not marked("ack_broke_g1"):
			if app.props.size() == 7 and app.boards.size() == 2 and app.room.board_counter.text == "Доски 2/3":
				if not toast_text().contains("сломана"):
					fail("guest break toast: " + toast_text())
					return
				mark("ack_broke_g1")

func g2_watch():
	if marked("ack_see_g2") or not marked("aim_board"): return
	if app.props.size() == 7 and app.boards.size() == 2 \
			and app.room.board_counter.text == "Доски 2/3" and app.room.links.is_empty():
		mark("ack_see_g2")
