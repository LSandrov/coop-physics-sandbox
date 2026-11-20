extends SceneTree
## Physics checks for the enlarged yard: static-body budget, spawn ring,
## ramp/mezzanine, sunken backyard, and prop placement on the mezzanine.
## Also asserts the surface library stays inside its 5 material / 8 texture
## budget and is generated once, never per prop.

var yard
var done := false

func _initialize():
	call_deferred("start")

func fail(reason):
	done = true
	printerr("yard ", reason)
	quit(1)

func stop():
	yard.get_node("HUD").controls.move_axis = Vector2.ZERO
	yard.player.velocity = Vector3.ZERO
	yard.player.pending.clear()

func place(pos: Vector3, yaw := 0.0):
	stop()
	yard.player.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	yard.player.eyes.rotation.x = 0.0
	yard.player.velocity = Vector3.ZERO

func start():
	yard = load("res://Stage1.tscn").instantiate()
	root.add_child(yard)
	await physics_frame
	if yard.props.size() != 8 or yard.boards.size() != 3:
		fail("yard props")
		return
	for frame in 60: await physics_frame
	stop()

	# The pit and the ledge kept their exact dimensions: only the map grew.
	if yard.PIT_NEAR != 6.0 or yard.PIT_FAR != 10.4 or yard.BOARD_LENGTH != 5.2 \
			or yard.LEDGE_HEIGHT != 1.75:
		fail("pit or ledge constants moved")
		return

	# 1) Static budget: every wall, platform, stair and column is a StaticBody3D.
	var statics := 0
	for child in yard.get_children():
		if child is StaticBody3D:
			statics += 1
	if statics > 60:
		fail("static budget %d" % statics)
		return
	print("PASS yard-bodies static=%d props=%d" % [statics, yard.props.size()])

	# 2) Spawn ring: four players 1.6 m apart and nobody inside a prop.
	var points: Array[Vector3] = [yard.player.spawn.origin]
	for point in yard.guest_spawns:
		points.append(point)
	for i in points.size():
		for j in range(i + 1, points.size()):
			if points[i].distance_to(points[j]) < 1.6:
				fail("spawns %d and %d overlap" % [i, j])
				return
		for prop in yard.props:
			var half: Vector3 = prop.get_meta("size") * 0.5
			var delta: Vector3 = prop.global_position - points[i]
			if absf(delta.x) < half.x + 0.32 and absf(delta.z) < half.z + 0.32 \
					and absf(delta.y) < half.y + 0.9:
				fail("spawn %d starts inside a %s" % [i, prop.get_meta("kind")])
				return
	print("PASS yard-spawns points=%d" % points.size())

	# 3) Surface library: five materials, eight textures, built once.
	var library = yard.surfaces
	if library == null or library.materials.size() != 5 or library.textures.size() != 8:
		fail("materials=%s textures=%s" % [
			str(library.materials.size() if library else -1),
			str(library.textures.size() if library else -1)])
		return
	if library.build_count != 1:
		fail("library built %d times" % library.build_count)
		return
	var texture_ids: Array[int] = []
	for texture in library.textures:
		texture_ids.append(texture.get_instance_id())
	var material_ids := {}
	for family in library.materials:
		material_ids[family] = library.materials[family].get_instance_id()
	print("PASS yard-materials materials=%d textures=%d gen_ms=%.2f" % [
		library.materials.size(), library.textures.size(), library.generation_ms])

	# 4) Spawned props must reuse the same materials and textures.
	place(Vector3(-2.8, 0.1, 0.4))
	for i in 6:
		place(Vector3(-2.8 + i * 1.1, 0.1, 0.4))
		for frame in 8: await physics_frame
		var spawned: Dictionary = yard.spawn_for("small_crate", 0, yard.player)
		if not spawned["ok"]:
			fail("spawn %d refused: %s" % [i, str(spawned["message"])])
			return
		for frame in 3: await physics_frame
	if library.build_count != 1:
		fail("library rebuilt while spawning")
		return
	for index in library.textures.size():
		if library.textures[index].get_instance_id() != texture_ids[index]:
			fail("texture %d replaced while spawning" % index)
			return
	for family in library.materials:
		if library.materials[family].get_instance_id() != int(material_ids[family]):
			fail("material %s replaced while spawning" % family)
			return
	print("PASS yard-shared-textures builds=%d" % library.build_count)
	stop()

	# 5) The ramp must carry a walker from the yard up to the mezzanine.
	place(Vector3(6.6, 0.1, -4.55))
	yard.get_node("HUD").controls.move_axis = Vector2(1, 0)
	var reached := false
	for frame in 300:
		await physics_frame
		var p: Vector3 = yard.player.global_position
		if p.y > yard.MEZZ_HEIGHT - 0.15 and p.x > yard.MEZZ_X0 + 0.5 and yard.player.is_on_floor():
			reached = true
			break
	var at: Vector3 = yard.player.global_position
	stop()
	if not reached:
		fail("mezzanine unreachable x=%.2f y=%.2f" % [at.x, at.y])
		return
	print("PASS yard-mezzanine x=%.2f y=%.2f" % [at.x, at.y])

	# 6) Spawning on the mezzanine lands on the mezzanine, not the yard below.
	place(Vector3(13.9, yard.MEZZ_HEIGHT + 0.1, -4.8), PI)
	for frame in 12: await physics_frame
	var on_top: Dictionary = yard.spawn_for("small_crate", 0, yard.player)
	if not on_top["ok"]:
		fail("mezzanine spawn refused: %s" % str(on_top["message"]))
		return
	var top_prop = yard.find_prop(int(on_top["id"]))
	if top_prop == null or top_prop.global_position.y < yard.MEZZ_HEIGHT - 0.2:
		fail("mezzanine spawn landed at y=%.2f" % (top_prop.global_position.y if top_prop else -99.0))
		return
	print("PASS yard-mezz-spawn y=%.2f" % top_prop.global_position.y)

	# 7) At the mezzanine edge a prop must never be dropped into the yard below:
	# either it lands on the mezzanine or the request is refused.
	place(Vector3(13.9, yard.MEZZ_HEIGHT + 0.1, -1.62), PI)
	for frame in 12: await physics_frame
	var at_edge: Dictionary = yard.spawn_for("small_crate", 0, yard.player)
	if at_edge["ok"]:
		var edge_prop = yard.find_prop(int(at_edge["id"]))
		if edge_prop == null or edge_prop.global_position.y < yard.MEZZ_HEIGHT - 0.3:
			fail("edge spawn fell to y=%.2f" % (edge_prop.global_position.y if edge_prop else -99.0))
			return
		print("PASS yard-edge-spawn y=%.2f" % edge_prop.global_position.y)
	else:
		print("PASS yard-edge-spawn refused=%s" % str(at_edge["message"]))

	# 8) The sunken backyard is a real floor: a player lands on it and stays.
	place(Vector3(18.3, 0.4, -3.0))
	for frame in 90: await physics_frame
	var low: Vector3 = yard.player.global_position
	if not yard.player.is_on_floor() or low.y > -1.05 or low.y < -1.4:
		fail("backyard floor y=%.2f floor=%s" % [low.y, str(yard.player.is_on_floor())])
		return
	var low_spawn: Dictionary = yard.spawn_for("small_crate", 0, yard.player)
	if not low_spawn["ok"]:
		fail("backyard spawn refused: %s" % str(low_spawn["message"]))
		return
	var low_prop = yard.find_prop(int(low_spawn["id"]))
	if low_prop == null or low_prop.global_position.y > -0.8:
		fail("backyard spawn y=%.2f" % (low_prop.global_position.y if low_prop else -99.0))
		return
	print("PASS yard-backyard y=%.2f prop_y=%.2f" % [low.y, low_prop.global_position.y])

	# 9) Three steps lead back out of the backyard onto the yard walkway.
	place(Vector3(18.3, -1.1, -2.8))
	yard.get_node("HUD").controls.move_axis = Vector2(0, 1)
	var climbed := false
	for frame in 240:
		await physics_frame
		var p: Vector3 = yard.player.global_position
		if p.z > 0.9 and p.y > -0.1 and yard.player.is_on_floor():
			climbed = true
			break
	stop()
	var out: Vector3 = yard.player.global_position
	if not climbed:
		fail("backyard exit blocked z=%.2f y=%.2f" % [out.z, out.y])
		return
	print("PASS yard-backyard-exit z=%.2f y=%.2f" % [out.z, out.y])

	# 10) Reset behaviour is unchanged: spawned props vanish, eight stay.
	yard.reset_world()
	await physics_frame
	if yard.props.size() != 8:
		fail("reset left %d props" % yard.props.size())
		return
	print("PASS yard-reset props=%d" % yard.props.size())
	done = true
	quit()
