extends SceneTree

func _initialize(): call_deferred("start")

func frames(n):
	for i in n: await physics_frame

func fail(reason): printerr(reason); quit(1)

func finger(hud, index: int, point: Vector2, down := true):
	var e := InputEventScreenTouch.new()
	e.index = index; e.position = hud.get_global_transform_with_canvas() * point; e.pressed = down
	hud._input(e)

func drag(hud, index: int, point: Vector2):
	var e := InputEventScreenDrag.new()
	e.index = index; e.position = hud.get_global_transform_with_canvas() * point
	hud._input(e)

func tap(hud, action: String):
	var point: Vector2 = hud._button_rect(hud.ACTIONS.find(action)).get_center()
	finger(hud, 7, point); finger(hud, 7, point, false)

func start():
	var room = load("res://Stage1.tscn").instantiate()
	root.add_child(room)
	var p = room.player
	var hud = room.get_node("HUD").controls
	room.static_box("TestFloor", Vector3(0, 19.5, 0), Vector3(30, 1, 30), Color.WHITE)
	p.global_position = Vector3(0,20.01,4)
	p.rotation = Vector3.ZERO
	var box = room.crates[0]
	box.global_position = Vector3(0,20.7,-2)
	await frames(25)
	p.eyes.look_at(box.global_position)
	p.grab()
	if p.held: fail("hand reached distant prop"); return
	var left := Vector2(40, 400)
	var right := Vector2(550, 100)
	finger(hud, 1, left); finger(hud, 2, right)
	tap(hud, "tool"); await frames(2)
	if hud.tool_status != 1: fail("no available-target feedback"); return
	tap(hud, "grab")
	drag(hud, 1, left + Vector2(20,0)); drag(hud, 2, right + Vector2(4,0))
	if hud.move_axis.x <= 0 or hud.look_delta.x <= 0: fail("tool consumed movement or look finger"); return
	finger(hud, 1, left, false); finger(hud, 2, right, false)
	await frames(4)
	if p.held != box: fail("physgun did not grab a visible distant crate"); return
	var start_x: float = box.position.x
	room.static_box("TestWall", Vector3(2,22,0), Vector3(0.08,5,12), Color.WHITE)
	p.rotation.y = -0.9
	await frames(75)
	if box.position.x < start_x + 0.6 or box.position.x > 2.0 - float(box.get_meta("size").x)/2 + 0.03:
		fail("held crate did not travel safely up to thin wall: " + str(box.position)); return
	hud.action_requested.emit("tool"); await frames(3)
	if p.held or box.has_meta("holder") or box.gravity_scale != 1: fail("tool switch left hold"); return
	hud.action_requested.emit("tool"); await frames(2)
	box.global_position = Vector3(4,20.7,2); await frames(12)
	p.eyes.look_at(box.global_position); p.grab()
	if p.held: fail("grab through wall"); return
	box.global_position = Vector3(0,20.7,-9); await frames(12)
	p.eyes.look_at(box.global_position); p.grab()
	if p.held: fail("grab beyond reach"); return
	box.global_position = Vector3(0,20.7,-2); await frames(12)
	p.eyes.look_at(box.global_position); p.grab(); await frames(2)
	if p.held != box: fail("reacquire before reset"); return
	room.static_box("Screen", Vector3(0,22,1), Vector3(1.2,5,0.1), Color.WHITE)
	await frames(4)
	if p.held: fail("remote hold survived loss of sight behind a wall"); return
	room.get_node("Screen").queue_free(); await frames(3)
	p.eyes.look_at(box.global_position); p.grab()
	if p.held != box: fail("reacquire after removing screen"); return
	room.reset_world()
	if p.held or box.gravity_scale != 1: fail("reset left remote hold"); return
	print("PASS physics"); quit()
