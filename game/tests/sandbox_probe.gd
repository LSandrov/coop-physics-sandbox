extends SceneTree
## Offline sandbox check: the same UI signals, spawn/delete/reset code paths and
## the 60-prop ceiling that LAN uses, but with no networking.

const LABELS := ["Ящик малый", "Ящик большой", "Доска", "Бочка", "Шина", "Лестница"]

var app
var yard
var controls
var done := false

func _initialize():
	call_deferred("start")

func fail(reason: String):
	if done: return
	done = true
	printerr("sandbox-offline failed: ", reason)
	quit(1)

func check(condition: bool, reason: String) -> bool:
	if not condition:
		fail(reason)
		return false
	return true

func start():
	app = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(app)
	app.get_node("Menu/Box/Offline").pressed.emit()
	await process_frame
	await process_frame
	yard = current_scene
	if not check(yard != null and yard.scene_file_path == "res://Stage1.tscn", "offline did not open the yard"):
		return
	controls = yard.get_node("HUD").controls
	if not check(yard.props.size() == 8 and yard.homes.size() == 8, "yard should start with eight props"):
		return
	if not check(yard.counter.text == "Предметы 8/60", "counter start: " + yard.counter.text):
		return

	# Catalogue: six Russian labels, distinct sizes, masses and colours.
	if not check(controls.spawn_buttons.size() == 6, "panel should offer six items"):
		return
	var labels: Array[String] = []
	var sizes := {}
	var masses := {}
	var tints := {}
	for entry in yard.PROP_CATALOGUE:
		labels.append(str(entry["label"]))
		sizes[str(entry["size"])] = true
		masses[str(entry["mass"])] = true
		tints[str(entry["tint"].to_html())] = true
	if not check(labels == LABELS, "catalogue labels: " + str(labels)):
		return
	if not check(sizes.size() == 6 and masses.size() == 6 and tints.size() == 6, "catalogue entries are not distinct"):
		return
	if not check(not controls.panel.visible, "spawn panel should start closed"):
		return

	# Closed panel must leave the look pad free; an open panel owns its rect and
	# the spawn button owns its own; neither may start a gesture.
	var touch := InputEventScreenTouch.new()
	touch.index = 7
	touch.pressed = true
	touch.position = Vector2(480, 270)
	controls._input(touch)
	if not check(controls._look_id == 7, "center touch should start look"):
		return
	var release := InputEventScreenTouch.new()
	release.index = 7
	release.pressed = false
	release.position = touch.position
	controls._input(release)
	if not check(controls._look_id == -1, "release should end look"):
		return
	var button_center: Vector2 = controls.spawn_button.get_global_rect().get_center()
	touch.position = button_center
	controls._input(touch)
	if not check(controls._move_id == -1 and controls._look_id == -1, "spawn button started a gesture"):
		return
	controls._input(release)
	touch.position = Vector2(480, 270)

	# Open from the touch button and spawn through the catalogue button.
	controls.spawn_button.pressed.emit()
	if not check(controls.panel.visible, "spawn button did not open the panel"):
		return
	controls._input(touch)
	if not check(controls._look_id == -1, "touch on the open panel started look"):
		return
	controls._input(release)
	controls.spawn_buttons["barrel"].pressed.emit()
	if not check(yard.props.size() == 9, "barrel did not spawn"):
		return
	var barrel = yard.props[8]
	if not check(str(barrel.get_meta("kind")) == "barrel", "wrong kind spawned"):
		return
	if not check(int(barrel.get_meta("owner")) == 0 and bool(barrel.get_meta("spawned")), "barrel ownership"):
		return
	var barrel_id: int = int(barrel.get_meta("prop_id"))
	if not check(barrel_id >= 9, "host ids must start after the map props"):
		return
	if not check(barrel.global_position.is_finite(), "barrel position is not finite"):
		return
	var reach: float = barrel.global_position.distance_to(yard.player.global_position)
	if not check(reach > 0.8 and reach < 3.2, "barrel not placed in front (%.2f)" % reach):
		return
	if not check(barrel.global_position.y > 0.2 and barrel.global_position.y < 1.2, "barrel did not rest on the floor"):
		return
	if not check(yard.counter.text == "Предметы 9/60", "counter after spawn: " + yard.counter.text):
		return
	if not check(controls.panel_count.text == "Предметы 9/60", "panel counter after spawn"):
		return

	# Last-spawned deletion only; the earlier barrel must survive.
	controls.spawn_buttons["plank"].pressed.emit()
	if not check(yard.props.size() == 10, "plank did not spawn"):
		return
	var plank = yard.props[9]
	var plank_id: int = int(plank.get_meta("prop_id"))
	if not check(plank_id != barrel_id, "ids were reused"):
		return
	controls.delete_button.pressed.emit()
	if not check(yard.props.size() == 9, "last prop was not deleted"):
		return
	if not check(yard.find_prop(plank_id) == null, "plank still exists after delete"):
		return
	if not check(yard.find_prop(barrel_id) != null, "deleting the last prop removed an older one"):
		return
	controls.spawn_buttons["small_crate"].pressed.emit()
	var crate_id := int(yard.props[9].get_meta("prop_id"))
	if not check(crate_id == plank_id + 1, "ids must keep increasing after delete"):
		return

	# A held prop cannot be deleted.
	var held = yard.find_prop(crate_id)
	held.set_meta("holder", yard.player)
	yard.player.held = held
	controls.delete_button.pressed.emit()
	if not check(yard.find_prop(crate_id) != null, "held prop was deleted"):
		return
	if not check("руках" in yard.toast.text, "held refusal text: " + yard.toast.text):
		return
	yard.player.release()

	# Other owners' props cannot be deleted, unknown ids are refused, and a
	# non-finite requester pose is rejected before placement.
	if not check(str(yard.delete_for(crate_id, 1)["message"]) == "Это чужой предмет", "foreign delete was allowed"):
		return
	if not check(str(yard.spawn_for("bomb", 0, yard.player)["message"]) == "Неизвестный предмет", "unknown id was allowed"):
		return
	var saved: Vector3 = yard.player.global_position
	yard.player.global_position = Vector3(INF, 0.0, 0.0)
	if not check(str(yard.spawn_for("tire", 0, yard.player)["message"]) == "Некорректный запрос", "non-finite pose was allowed"):
		return
	yard.player.global_position = saved
	if not check(yard.props.size() == 10, "refusals changed the prop count"):
		return

	# Fill the map by walking the host to free floor spots; every spawn still
	# goes through the same placement and limit checks.
	var attempts := 0
	var row := 0
	while yard.props.size() < 60 and row < 8 and attempts < 500:
		var z := 4.6 - row * 1.25
		var col := 0
		while col < 10 and yard.props.size() < 60:
			var x := -5.6 + col * 1.25
			yard.player.global_position = Vector3(x, 0.05, z)
			yard.player.rotation = Vector3.ZERO
			yard.player.velocity = Vector3.ZERO
			yard.spawn_for("tire", 0, yard.player)
			attempts += 1
			col += 1
			await physics_frame
		row += 1
	if not check(yard.props.size() == 60, "could not reach the limit (%d props, %d attempts)" % [yard.props.size(), attempts]):
		return
	if not check(yard.counter.text == "Предметы 60/60", "counter at limit: " + yard.counter.text):
		return
	yard.player.global_position = Vector3(0, 0.05, 2.0)
	controls.spawn_buttons["tire"].pressed.emit()
	if not check(yard.counter.text == "Предметы 60/60", "counter changed on a refused spawn"):
		return
	if not check(yard.props.size() == 60, "over-limit spawn changed the count"):
		return
	if not check("Лимит предметов" in yard.toast.text, "limit refusal text: " + yard.toast.text):
		return

	# "Вернуть всё": every spawned prop disappears, originals return home.
	var homes := {}
	for prop in yard.props:
		homes[prop] = yard.homes[prop]
	controls.reset_button.pressed.emit()
	if not check(yard.props.size() == 8, "reset left %d props" % yard.props.size()):
		return
	for prop in yard.props:
		if not check(prop.global_position.distance_to(homes[prop].origin) < 0.35, "original prop did not return home"):
			return
	if not check(yard.player.global_position.distance_to(yard.player.spawn.origin) < 0.3, "player did not return to spawn"):
		return
	if not check(yard.counter.text == "Предметы 8/60", "counter after reset: " + yard.counter.text):
		return

	# Reset while a spawned prop is held must drop the reference before freeing.
	# Deferred frees land at the end of the frame, so let physics settle first.
	await physics_frame
	await physics_frame
	controls.spawn_buttons["barrel"].pressed.emit()
	if not check(yard.props.size() == 9, "post-reset barrel did not spawn (" + yard.toast.text + ")"):
		return
	var held_spawn = yard.props[8]
	held_spawn.set_meta("holder", yard.player)
	yard.player.held = held_spawn
	controls.reset_button.pressed.emit()
	if not check(yard.props.size() == 8, "held-spawn reset left props"):
		return
	if not check(yard.player.held == null, "held spawned prop survived reset"):
		return

	# The panel still works after a reset; closing it must not leave a drag.
	if not check(controls.panel.visible, "panel should still be open"):
		return
	controls.toggle_panel()
	if not check(not controls.panel.visible, "panel did not close"):
		return
	controls.toggle_panel()
	if not check(controls.panel.visible, "panel did not reopen"):
		return

	print("PASS sandbox-offline props=%d" % yard.props.size())
	done = true
	quit()
