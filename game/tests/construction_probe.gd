extends "res://tests/physgun_probe.gd"

func start():
	var room = load("res://Stage1.tscn").instantiate()
	root.add_child(room)
	var p = room.player
	var hud = room.hud_controls
	var a = room.crates[0]
	var b = room.crates[1]
	await frames(20)
	for kind in ["weld", "rope"]:
		hud.spawn_button.pressed.emit()
		hud.panel.find_child(kind,true,false).pressed.emit(); await frames(2)
		if hud.panel.visible: fail("tool menu stayed open"); return
		p.eyes.look_at(a.position); tap(hud,"grab"); await frames(2)
		if hud.tool_status < 4: fail("construction selection missing"); return
		tap(hud,"throw"); await frames(2)
		if p.first_id != 0: fail("cancel kept target"); return
		tap(hud,"grab"); await frames(2); tap(hud,"grab"); await frames(2)
		if room.links.size() != 0: fail("self link"); return
		p.eyes.look_at(b.position); tap(hud,"grab"); await frames(3)
		if room.links.size() != 1: fail("missing " + kind); return
		if kind == "rope":
			var link = room.links[0]
			if link.segments[3].position.y >= minf(a.position.y,b.position.y)-0.1: fail("no visible slack"); return
		var relative: Transform3D = a.global_transform.affine_inverse() * b.global_transform
		var start_b: Vector3 = b.position
		tap(hud,"tool"); await frames(2); p.eyes.look_at(a.position); tap(hud,"grab"); await frames(3)
		if p.held != a: fail("physgun pickup"); return
		hud.move_axis = Vector2.RIGHT
		for i in 80:
			await frames(1)
			if kind == "weld" and (a.global_transform * relative).origin.distance_to(b.position) > 0.15: fail("weld stretched"); return
			if kind == "weld" and (a.global_basis*relative.basis).get_rotation_quaternion().angle_to(b.global_basis.get_rotation_quaternion()) > 0.1: fail("weld twisted"); return
			if kind == "rope" and a.position.distance_to(b.position) > relative.origin.length()+0.95: fail("rope stretched"); return
		hud.move_axis = Vector2.ZERO
		if b.position.distance_to(start_b) < 0.6: fail("partner did not move: " + kind); return
		room.reset_world(); await frames(5)
		if room.links.size() != 0: fail("reset kept link"); return
	var result = room.spawn_for("barrel",0,p)
	if not result.ok: fail("delete fixture spawn"); return
	var barrel = room.find_prop(result.id)
	p.request_action("rope"); await frames(3)
	p.eyes.look_at(barrel.position); tap(hud,"grab"); await frames(2)
	if p.first_id != result.id: fail("first endpoint not selected"); return
	if not room.delete_for(result.id,0).ok or p.first_id != 0: fail("deleted selection survived"); return
	result = room.spawn_for("barrel",0,p); await frames(3)
	barrel = room.find_prop(result.id)
	p.eyes.look_at(barrel.position); tap(hud,"grab"); await frames(2)
	var other = p.duplicate(0); other.set_script(p.get_script()); room.add_child(other); other.position = Vector3(-3,0.05,1)
	other.eyes.look_at(b.position); other.physgun = true; other.grab()
	if other.held != b: fail("occupied fixture"); return
	p.position = Vector3(0,0.05,-1); await frames(2)
	p.eyes.look_at(b.position)
	if p.aimed_prop(p.TOOL_REACH) != b: fail("occupied target not in sight"); return
	tap(hud,"grab"); await frames(2)
	if not room.links.is_empty() or p.first_id != result.id: fail("accepted occupied target"); return
	other.release(); tap(hud,"grab"); await frames(2)
	if room.links.size()!=1: fail("retry after release"); return
	if not room.delete_for(result.id,0).ok or not room.links.is_empty(): fail("deleted link survived"); return
	print("PASS construction"); quit()
