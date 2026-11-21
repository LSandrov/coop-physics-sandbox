extends SceneTree
## Offline pistol pass: Russian touch selection, board-only hits, hit/break
## feedback, untouched players and props, and a reset that restores the boards.
## The gun is fictional: two arcade hits crack a wooden board, nothing else.

func _initialize(): call_deferred("start")

func frames(n):
	for i in n: await physics_frame

func fail(reason):
	printerr("pistol: ", reason)
	quit(1)

func finger(hud, index: int, point: Vector2, down := true):
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = hud.get_global_transform_with_canvas() * point
	e.pressed = down
	hud._input(e)

func tap(hud, action: String):
	var point: Vector2 = hud._button_rect(hud.ACTIONS.find(action)).get_center()
	finger(hud, 7, point)
	finger(hud, 7, point, false)

func start():
	var room = load("res://Stage1.tscn").instantiate()
	root.add_child(room)
	var p = room.player
	var hud = room.hud_controls
	room.static_box("TestFloor", Vector3(0, 19.5, 0), Vector3(30, 1, 30), Color.WHITE)
	p.spawn = Transform3D(Basis(), Vector3(0, 20.01, 4))
	p.global_position = p.spawn.origin
	p.rotation = Vector3.ZERO
	p.eyes.rotation.x = 0
	var board0 = room.boards[0]
	var board1 = room.boards[1]
	var crate = room.crates[0]
	board0.global_transform = Transform3D(Basis(), Vector3(0, 20.1, 0))
	board1.global_transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(2.6, 20.1, 0))
	crate.global_transform = Transform3D(Basis(), Vector3(-2.6, 20.9, 2.5))
	for prop in [board0, board1, crate]:
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		prop.sleeping = false
	await frames(30)

	# The panel carries the Russian tool; one tap selects the pistol.
	hud.spawn_button.pressed.emit()
	var button = hud.panel.find_child("pistol", true, false)
	if button == null:
		fail("no pistol button in the panel")
		return
	button.pressed.emit()
	await frames(3)
	if hud.panel.visible:
		fail("tool panel stayed open")
		return
	if p.build_tool != "pistol":
		fail("pistol not selected: '" + p.build_tool + "'")
		return
	if hud.tool_status < 20:
		fail("no pistol reticle status")
		return

	# Aiming at a wooden board reads as a valid target.
	p.eyes.look_at(board0.global_position)
	await frames(3)
	if hud.tool_status != 21:
		fail("board aim status %d" % hud.tool_status)
		return

	# First hit: the board survives one arcade hit, feedback is unambiguous.
	var id0: int = int(board0.get_meta("prop_id"))
	tap(hud, "grab")
	await frames(4)
	if room.find_prop(id0) != board0:
		fail("board broke on the first hit")
		return
	if hud.hit_flash <= 0.0 or hud.hit_broke:
		fail("hit feedback missing")
		return
	if not room.toast.text.contains("Попадание"):
		fail("hit toast: " + room.toast.text)
		return
	if room.board_counter.text != "Доски 3/3":
		fail("board count after a hit: " + room.board_counter.text)
		return

	# Wait for the marker to fade so the refusal check below is honest.
	await frames(40)

	# Other props are not targets: the crate must survive and say so.
	p.eyes.look_at(crate.global_position)
	await frames(3)
	if hud.tool_status != 22:
		fail("crate aim status %d" % hud.tool_status)
		return
	tap(hud, "grab")
	await frames(4)
	if room.find_prop(int(crate.get_meta("prop_id"))) != crate or room.props.size() != 8:
		fail("the pistol damaged a crate")
		return
	if hud.hit_flash > 0.0:
		fail("refusal flashed a hit")
		return
	if not room.toast.text.contains("Только доски"):
		fail("board-only toast: " + room.toast.text)
		return

	# Second hit breaks the board and updates every count.
	p.eyes.look_at(board0.global_position)
	await frames(3)
	if hud.tool_status != 21:
		fail("board aim lost after the hit")
		return
	tap(hud, "grab")
	await frames(4)
	if room.find_prop(id0) != null:
		fail("board survived two hits")
		return
	if room.boards.size() != 2:
		fail("board list not updated")
		return
	if room.props.size() != 7:
		fail("prop count after the break: %d" % room.props.size())
		return
	if room.board_counter.text != "Доски 2/3":
		fail("board count after the break: " + room.board_counter.text)
		return
	if hud.hit_flash <= 0.0 or not hud.hit_broke:
		fail("break feedback missing")
		return
	if not room.toast.text.contains("сломана"):
		fail("break toast: " + room.toast.text)
		return
	if not room.boards.has(board1):
		fail("the other board was destroyed")
		return

	# Players are never targets. A second avatar stands in the line of fire.
	room.reset_world()
	await frames(8)
	var other = p.duplicate(0)
	other.set_script(p.get_script())
	room.add_child(other)
	other.controls = null
	other.pending.clear()
	other.held = null
	other.global_position = Vector3(0, 20.01, 2.0)
	other.velocity = Vector3.ZERO
	await frames(8)
	p.global_position = Vector3(0, 20.01, 4.0)
	p.velocity = Vector3.ZERO
	p.eyes.look_at(other.global_position + Vector3.UP * 1.1)
	await frames(3)
	if hud.tool_status != 22:
		fail("player aim status %d" % hud.tool_status)
		return
	var before: Vector3 = other.global_position
	tap(hud, "grab")
	await frames(4)
	if other.global_position.distance_to(before) > 0.25:
		fail("the pistol pushed a player")
		return
	if room.props.size() != 8:
		fail("a player hit changed the prop count")
		return
	other.queue_free()
	await frames(3)

	# Reset restores the three original boards with their ids and homes.
	room.reset_world()
	await frames(8)
	if room.props.size() != 8 or room.boards.size() != 3:
		fail("reset did not restore the boards (%d props, %d boards)" % [room.props.size(), room.boards.size()])
		return
	for i in 3:
		if int(room.boards[i].get_meta("prop_id")) != 4 + i:
			fail("restored board %d has id %d" % [i, int(room.boards[i].get_meta("prop_id"))])
			return
		var spec: Dictionary = room.original_boards[i]
		if room.boards[i].global_position.distance_to(spec["transform"].origin) > 0.06:
			fail("restored board %d is not home" % i)
			return
	if room.board_counter.text != "Доски 3/3":
		fail("reset board count: " + room.board_counter.text)
		return

	# Health is restored too: one hit on a fresh board must not break it.
	var fresh = room.boards[0]
	fresh.global_transform = Transform3D(Basis(), Vector3(0, 20.1, 0))
	fresh.linear_velocity = Vector3.ZERO
	fresh.angular_velocity = Vector3.ZERO
	await frames(20)
	p.global_position = Vector3(0, 20.01, 4.0)
	p.eyes.look_at(fresh.global_position)
	await frames(3)
	tap(hud, "grab")
	await frames(4)
	if room.find_prop(int(fresh.get_meta("prop_id"))) != fresh:
		fail("restored board was still cracked")
		return
	print("PASS pistol")
	quit()
