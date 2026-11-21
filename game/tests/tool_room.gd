extends "res://tests/sandbox_probe4.gd"

func host_tick():
	if app.room == null: return
	var own := OS.get_cmdline_user_args()[2] == "ownership"
	if phase == 0 and all_marked(["slot_g1", "slot_g2", "slot_g3"]):
		slot_g1 = owner_slot("g1")
		var actor = actor_at(slot_g1)
		actor.global_position = Vector3(-4, 0.05, 4)
		actor.rotation = Vector3.ZERO
		actor.eyes.rotation.x = -0.15
		if own:
			app.host_spawn(slot_g1, "barrel")
			barrel_id = app.room.last_owned_id(slot_g1)
			if barrel_id <= 0: fail("fixture spawn failed"); return
			var barrel = app.room.find_prop(barrel_id)
			barrel.global_position = Vector3(-4,0.65,-2)
			mark("old_id", str(barrel_id))
		else:
			app.crates[0].global_position = Vector3(-4, 0.65, -2)
			app.crates[0].linear_velocity = Vector3.ZERO
			var other = actor_at(owner_slot("g2"))
			other.global_position = Vector3(-3,0.05,4)
			other.look_at(Vector3(-4,0.05,-2)); other.eyes.rotation.x = -0.15
		mark("go")
		phase = 1
		deadline_ms = Time.get_ticks_msec() + 12000
	elif phase == 1 and own and app.connected_guests() == 2:
		var barrel = app.room.find_prop(barrel_id)
		if barrel.has_meta("holder") or barrel.gravity_scale != 1: fail("disconnect left remote hold"); return
		mark("vacant")
		phase = 2
		deadline_ms = Time.get_ticks_msec() + 20000
	elif phase == 2 and own:
		if app.room.find_prop(barrel_id) == null: fail("replacement deleted previous guest's barrel"); return
		if marked("refusal"):
			if slot_g1 != owner_slot("replacement"): fail("not a reused slot"); return
			mark("finish"); phase = 3
	elif phase == 1 and not own and all_marked(["held_g1", "held_g2", "held_g3", "contested"]):
		if actor_at(slot_g1).held != app.crates[0]: fail("host holder mismatch"); return
		mark("drop"); phase = 2
	elif phase == 2 and not own and marked("dropped") and actor_at(slot_g1).held == null:
		mark("finish"); phase = 3
	elif phase == 3 and all_marked(["end_g2", "end_g3", "end_replacement" if own else "end_g1"]):
		done = true; print("PASS host"); quit()
	if phase > 0 and not done: expired("no acknowledgement in phase %d" % phase)

func guest_tick():
	if app.room == null or app.local_slot < 0: return
	if not marked("slot_" + role): mark("slot_" + role, str(app.local_slot))
	var hud = app.room.get_node("HUD").controls
	var own := OS.get_cmdline_user_args()[2] == "ownership"
	if marked("finish"):
		mark("end_" + role); done = true; print("PASS " + role); quit(); return
	if not marked("go"): return
	if own:
		if role == "g1" and app.room.find_prop(readi("old_id")) != null:
			if not marked("first_grab"):
				hud.action_requested.emit("tool"); hud.action_requested.emit("grab"); mark("first_grab")
			if hud.tool_status == 3:
				app.leave_game(); done = true; print("PASS g1"); quit()
		if role == "replacement" and not marked("requested"):
			app.request_delete.rpc_id(1, readi("old_id")); mark("requested")
		if role == "replacement" and "чужой" in toast_text(): mark("refusal")
	else:
		if role == "g1" and not marked("requested"):
			hud.action_requested.emit("tool"); hud.action_requested.emit("grab"); mark("requested")
		if actor_at(owner_slot("g1")).held == app.crates[0] and (role != "g1" or hud.tool_status == 3) and not marked("held_" + role): mark("held_" + role)
		if role == "g2" and marked("held_g2") and not marked("contest"):
			hud.action_requested.emit("tool"); hud.action_requested.emit("grab"); mark("contest")
		if role == "g2" and hud.tool_status == 2 and not marked("contested"):
			if app.guests[app.local_slot].held: fail("second holder"); return
			mark("contested")
		if role == "g1" and marked("drop") and not marked("dropped"):
			hud.action_requested.emit("tool"); mark("dropped")
