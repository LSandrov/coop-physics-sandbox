extends SceneTree
## Offline pistol pass over welded/roped boards: breaking one side must remove
## exactly that board and its link, keep the partner alive and free, and never
## leave a dangling holder or selection behind.

func _initialize(): call_deferred("start")

func frames(n):
	for i in n: await physics_frame

func fail(reason):
	printerr("pistol-links: ", reason)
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

func place(room, p, a, b):
	a.global_transform = Transform3D(Basis(), Vector3(-1.6, 20.1, 0))
	b.global_transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.9, 20.1, 0))
	for prop in [a, b]:
		prop.linear_velocity = Vector3.ZERO
		prop.angular_velocity = Vector3.ZERO
		prop.sleeping = false
	p.global_position = Vector3(0, 20.01, 4.0)
	p.rotation = Vector3.ZERO
	p.eyes.rotation.x = 0
	p.velocity = Vector3.ZERO

func link(p, room, a, b, kind: String):
	p.build_tool = kind
	room.select_endpoint(p, a)
	if p.first_id != int(a.get_meta("prop_id")):
		fail(kind + ": first endpoint not selected")
		return
	room.select_endpoint(p, b)
	if p.first_id != 0:
		fail(kind + ": selection survived")
		return
	if room.links.size() != 1 or room.links[0].kind != kind:
		fail(kind + " was not installed")
		return

func shoot_until_broken(room, p, hud, target, prop_id: int):
	p.build_tool = "pistol"
	p.first_id = 0
	for i in 6:
		p.eyes.look_at(target.global_position)
		await frames(2)
		tap(hud, "grab")
		await frames(3)
		if room.find_prop(prop_id) == null:
			return
	fail("board %d survived six hits" % prop_id)

func start():
	var room = load("res://Stage1.tscn").instantiate()
	root.add_child(room)
	var p = room.player
	var hud = room.hud_controls
	room.static_box("TestFloor", Vector3(0, 19.5, 0), Vector3(30, 1, 30), Color.WHITE)
	p.spawn = Transform3D(Basis(), Vector3(0, 20.01, 4))
	var a = room.boards[0]
	var b = room.boards[1]
	var id_a: int = int(a.get_meta("prop_id"))
	var id_b: int = int(b.get_meta("prop_id"))

	# --- weld: one broken board removes the weld, the partner stays intact.
	place(room, p, a, b)
	await frames(25)
	link(p, room, a, b, "weld")
	await frames(5)
	if room.links.size() != 1:
		fail("weld vanished before the shot")
		return
	var b_home: Vector3 = b.global_position
	await shoot_until_broken(room, p, hud, a, id_a)
	if room.find_prop(id_a) != null:
		fail("welded board survived")
		return
	if not room.links.is_empty() or room.link_for(b) != null:
		fail("weld survived its broken endpoint")
		return
	if room.find_prop(id_b) != b or not room.boards.has(b):
		fail("weld partner was destroyed")
		return
	if b.global_position.distance_to(b_home) > 0.3:
		fail("weld partner was thrown")
		return
	if b.has_meta("holder"):
		fail("weld partner kept a holder")
		return
	p.build_tool = ""
	p.physgun = true
	p.eyes.look_at(b.global_position)
	p.grab()
	if p.held != b:
		fail("surviving weld partner is not grabbable")
		return
	p.release()
	p.physgun = false
	p.build_tool = "pistol"

	# --- rope: same rule for the rope kind.
	room.reset_world()
	await frames(8)
	a = room.boards[0]
	b = room.boards[1]
	place(room, p, a, b)
	await frames(25)
	id_a = int(a.get_meta("prop_id"))
	id_b = int(b.get_meta("prop_id"))
	link(p, room, a, b, "rope")
	await frames(8)
	b_home = b.global_position
	await shoot_until_broken(room, p, hud, a, id_a)
	if room.find_prop(id_a) != null:
		fail("roped board survived")
		return
	if not room.links.is_empty() or room.link_for(b) != null:
		fail("rope survived its broken endpoint")
		return
	if room.find_prop(id_b) != b:
		fail("rope partner was destroyed")
		return
	if b.global_position.distance_to(b_home) > 0.6:
		fail("rope partner was thrown")
		return

	# --- a welded partner held by another player survives with its holder.
	room.reset_world()
	await frames(8)
	a = room.boards[0]
	b = room.boards[1]
	place(room, p, a, b)
	await frames(25)
	id_a = int(a.get_meta("prop_id"))
	id_b = int(b.get_meta("prop_id"))
	link(p, room, a, b, "weld")
	await frames(5)
	var other = p.duplicate(0)
	other.set_script(p.get_script())
	room.add_child(other)
	other.controls = null
	other.pending.clear()
	other.held = null
	other.global_position = Vector3(0.9, 20.01, 1.35)
	other.velocity = Vector3.ZERO
	await frames(3)
	other.build_tool = ""
	other.physgun = true
	other.eyes.look_at(b.global_position)
	await frames(2)
	other.grab()
	if other.held != b:
		fail("fixture could not hold the welded partner")
		return
	await frames(3)
	await shoot_until_broken(room, p, hud, a, id_a)
	if room.find_prop(id_b) != b:
		fail("held partner was destroyed with its weld")
		return
	if other.held != b or not b.has_meta("holder"):
		fail("held partner reference was cleared")
		return
	await frames(5)
	if not is_instance_valid(b):
		fail("held partner was freed under its holder")
		return
	other.release()
	if b.has_meta("holder"):
		fail("release left a holder meta")
		return
	print("PASS pistol-links")
	quit()
