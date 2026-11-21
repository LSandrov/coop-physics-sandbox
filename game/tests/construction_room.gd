extends "res://tests/sandbox_probe4.gd"

func start():
	var args := OS.get_cmdline_user_args()
	if args[0] == "g3":
		var end := Time.get_ticks_msec()+18000
		while not FileAccess.file_exists(args[1]+"/late"):
			if Time.get_ticks_msec()>end: fail("late gate"); return
			await process_frame
	super.start()

func host_tick():
	if not app.room: return
	if phase == 0 and marked("slot_g1") and marked("slot_g2"):
		var actor = actor_at(owner_slot("g1"))
		actor.position = Vector3(-4,0.05,0)
		actor.eyes.look_at(app.crates[0].position)
		mark("first"); phase = 1
	elif phase == 1 and actor_at(owner_slot("g1")).first_id == app.crates[0].get_meta("prop_id"):
		actor_at(owner_slot("g1")).eyes.look_at(app.crates[1].position)
		mark("second"); phase = 2
	elif phase == 2 and app.room.links.size() == 1:
		if app.room.links[0].kind != "rope": fail("wrong guest link"); return
		app.room.player.position = Vector3(-4.2,0.05,4.7)
		app.room.player.eyes.look_at(app.boards[0].position)
		app.room.player.request_action("weld"); app.room.player.request_action("grab"); phase = 20
	elif phase == 20 and app.room.player.first_id == app.boards[0].get_meta("prop_id"):
		app.room.player.eyes.look_at(app.boards[1].position)
		app.room.player.request_action("grab"); phase = 21
	elif phase == 21 and app.room.links.size() == 2:
		mark("late"); phase = 3
	elif phase == 3 and all_marked(["seen_g1","seen_g2","seen_g3"]):
		app.return_to_room(); mark("reset"); phase = 4
	elif phase == 4 and all_marked(["end_g1","end_g2","end_g3"]):
		done = true; print("PASS host"); quit()
	if Time.get_ticks_msec()-start_ms > 24000: fail("construction handshake")

func guest_tick():
	if not app.room or app.local_slot < 0: return
	if not marked("slot_"+role): mark("slot_"+role,str(app.local_slot))
	var hud = app.room.hud_controls
	if role == "g1" and marked("first") and not marked("first_req"):
		hud.action_requested.emit("rope"); hud.action_requested.emit("grab"); mark("first_req")
	if role == "g1" and marked("second") and not marked("second_req"):
		hud.action_requested.emit("grab"); mark("second_req")
	if app.room.links.size() == 2 and not marked("seen_"+role):
		var rope = app.room.links[0]
		var weld = app.room.links[1]
		if rope.a != app.crates[0] or rope.b != app.crates[1] or rope.segments.size()!=8 or rope.is_physics_processing(): fail("rope replica"); return
		if weld.a != app.boards[0] or weld.b != app.boards[1] or weld.get_child_count()!=0: fail("weld replica"); return
		mark("seen_"+role)
	if marked("reset") and app.room.links.is_empty():
		mark("end_"+role); done = true; print("PASS "+role); quit()
