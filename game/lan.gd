extends Node
## Stage 3 LAN: one host + up to three guests in a private LAN room.
## Only the host runs character and prop physics. Guests send input only; the
## host validates the sender, rejects non-finite input and replicates poses,
## prop transforms and prop ownership. Guest transforms are never trusted.
const Icons := preload("res://icons.gd")
## One registry for lobby cards and the room scene. An id not in this table is
## refused, never substituted.
const MAP_SCENES := {
	"yard": preload("res://Stage1.tscn"),
	"garage": preload("res://Garage.tscn"),
}
const MAX_GUESTS := 3
const MAX_ACTIONS := 8
const SNAPSHOT_EVERY := 3
const PLAYER_FLOATS := 14
const PROP_FLOATS := 12
const ACTIONS := ["grab", "throw", "jump", "tool", "weld", "rope", "pistol"]
const HOST_COLOR := Color("4b8fd6")
const GUEST_COLORS := [Color("6fbf73"), Color("d69a42"), Color("b07cc6")]

## Per-peer input, owned by the host and read by the guest avatar's physics.
class RemoteInput:
	var move_axis := Vector2.ZERO
	var look_delta := Vector2.ZERO

var peer: ENetMultiplayerPeer
var room
## Host's map choice. It travels in the welcome message, so a guest never picks
## (or overrides) the map the room is running.
var map_id := "yard"
var props: Array = []
var crates: Array = []
var boards: Array = []
var guests: Array = []
var inputs: Array = []
var slot_peer: Array = [0, 0, 0]   # guest index -> peer id (0 = free)
var peer_slot: Dictionary = {}     # peer id -> guest index
var local_slot := -1               # client: which guest avatar it drives
var endpoint := ""
var actions: Array[String] = []
var last_axis := Vector2.ZERO
var resend_ticks := 0
var roster_mask := 1
var pending_welcome = null
var welcome_queue: Array = []
## Last command time per slot: a backgrounded phone must not keep walking.
var last_input_ms: Array = [0, 0, 0]
var last_return_ms := 0
@onready var address: LineEdit = $Menu/Box/Address
@onready var status: Label = $Menu/Box/Status

func _ready():
	# Two big picture cards: the host picks the room here, and the choice stays
	# visible while the lobby is open.
	for spec in [["MapYard", "map-yard", "Двор", "yard"],
			["MapGarage", "map-garage", "Гараж", "garage"]]:
		var card: Button = get_node("Menu/Box/Maps/" + spec[0])
		Icons.paint_button(card, spec[1], spec[2], 14)
		card.custom_minimum_size = Vector2(190, 170)
		card.pressed.connect(select_map.bind(spec[3]))
	_refresh_map_cards()
	for ip in IP.get_local_addresses():
		if private_address(ip):
			address.text = ip
			break
	$Menu/Box/Host.pressed.connect(func(): show_error(host_game(address.text.strip_edges())))
	$Menu/Box/Join.pressed.connect(func():
		var parts := address.text.strip_edges().split(":")
		if parts.size() != 2 or not parts[1].is_valid_int():
			show_error(ERR_INVALID_PARAMETER)
		else: show_error(join_game(parts[0], parts[1].to_int())))
	$Menu/Box/Offline.pressed.connect(func():
		leave_game()
		var scene = map_scene(map_id)
		if scene == null:
			status.text = "Неизвестная карта: " + map_id
			return
		get_tree().change_scene_to_packed(scene))
	multiplayer.peer_connected.connect(on_connect)
	multiplayer.peer_disconnected.connect(on_disconnect)
	multiplayer.server_disconnected.connect(connection_lost)
	multiplayer.connection_failed.connect(connection_lost)

func show_error(err: Error):
	if err != OK: status.text = "Проверьте локальный адрес: " + error_string(err)

static func private_address(ip: String) -> bool:
	var parts := ip.split(".")
	if parts.size() != 4: return false
	for part in parts:
		var n := part.to_int()
		if str(n) != part or n < 0 or n > 255: return false
	return parts[0] == "10" or (parts[0] == "192" and parts[1] == "168") or (parts[0] == "172" and parts[1].to_int() in range(16, 32))

## Registry lookup. An unknown id returns null; callers refuse loudly.
func map_scene(id: String) -> PackedScene:
	return MAP_SCENES.get(id, null)

## Host-side choice. Before a room exists this is free; once hosting or joined,
## only the host's already-published choice applies. Unknown ids are refused
## with a visible message and never fall back to the yard.
func select_map(id: String) -> bool:
	if map_scene(id) == null:
		status.text = "Неизвестная карта: " + id
		print("REFUSED unknown map id: ", id)
		return false
	if peer != null or room != null:
		status.text = "Карту выбирает хозяин"
		return false
	map_id = id
	_refresh_map_cards()
	status.text = "Карта: " + ("Двор" if id == "yard" else "Гараж")
	return true

func _refresh_map_cards() -> void:
	if not has_node("Menu/Box/Maps"):
		return
	for pair in [["MapYard", "yard"], ["MapGarage", "garage"]]:
		var card: Button = get_node_or_null("Menu/Box/Maps/" + pair[0])
		if card != null:
			card.modulate = Color(1, 1, 1) if pair[1] == map_id else Color(0.66, 0.72, 0.78)

func host_game(ip: String, loopback := false) -> Error:
	if peer: return ERR_ALREADY_IN_USE
	if map_scene(map_id) == null:
		status.text = "Неизвестная карта: " + map_id
		print("REFUSED host with unknown map id: ", map_id)
		return ERR_INVALID_PARAMETER
	if not (loopback and ip == "127.0.0.1"):
		if not private_address(ip) or ip not in IP.get_local_addresses(): return ERR_INVALID_PARAMETER
	var transport := ENetMultiplayerPeer.new()
	transport.set_bind_ip(ip)
	var err := transport.create_server(0, MAX_GUESTS)
	if err != OK: return err
	peer = transport
	multiplayer.multiplayer_peer = peer
	endpoint = "%s:%d" % [ip, peer.host.get_local_port()]
	open_room(true)
	refresh_hint()
	return OK

func join_game(ip: String, port: int, loopback := false) -> Error:
	if peer: return ERR_ALREADY_IN_USE
	if not private_address(ip) and not (loopback and ip == "127.0.0.1"): return ERR_INVALID_PARAMETER
	if port < 1 or port > 65535: return ERR_INVALID_PARAMETER
	var transport := ENetMultiplayerPeer.new()
	var err := transport.create_client(ip, port)
	if err != OK: return err
	peer = transport
	multiplayer.multiplayer_peer = peer
	status.text = "Подключение…"
	return OK

func open_room(hosting: bool):
	if room: return
	$Menu.hide()
	var scene = map_scene(map_id)
	if scene == null:
		status.text = "Неизвестная карта: " + map_id
		print("REFUSED open room with unknown map id: ", map_id)
		$Menu.show()
		return
	room = scene.instantiate()
	add_child(room)
	room.lan_controlled = true
	if hosting: room.links_changed.connect(broadcast_links)
	room.local_owner = 0
	room.return_requested.connect(_on_return_requested)
	room.spawn_requested.connect(_on_spawn_requested)
	room.delete_requested.connect(_on_delete_requested)
	room.shot_resolved.connect(_on_shot_resolved)
	props = room.props
	crates = room.crates
	boards = room.boards
	guests.clear()
	inputs.clear()
	for i in MAX_GUESTS:
		var actor = room.player.duplicate(0)
		actor.set_script(room.player.get_script())
		actor.name = "Guest%d" % (i + 1)
		room.add_child(actor)
		actor.global_transform = Transform3D(Basis(), room.guest_spawns[i])
		actor.spawn = actor.global_transform
		actor.held = null
		actor.controls = null
		# duplicate() shares Array properties: each avatar needs its own queue.
		var queue: Array[String] = []
		actor.pending = queue
		add_capsule(actor, GUEST_COLORS[i])
		guests.append(actor)
		inputs.append(RemoteInput.new())
	add_capsule(room.player, HOST_COLOR)
	if hosting:
		for i in MAX_GUESTS:
			guests[i].controls = inputs[i]
			set_guest_active(i, false)
		room.player.get_node("Collider").disabled = false
		room.player.eyes.make_current()
	else:
		room.set_physics_process(false)
		room.player.set_physics_process(false)
		var controls = room.get_node("HUD").controls
		if controls.action_requested.is_connected(room.player.request_action):
			controls.action_requested.disconnect(room.player.request_action)
		controls.action_requested.connect(queue_action)
		for actor in guests:
			actor.set_physics_process(false)
			actor.visible = false
			actor.get_node("Collider").disabled = true
		for prop in props: prop.freeze = true
		room.player.eyes.make_current()
		room.get_node("HUD/Hint").text = "LAN • Подключение…"
	if pending_welcome != null:
		var welcome_data = pending_welcome
		pending_welcome = null
		apply_welcome(welcome_data[0], welcome_data[1], welcome_data[2], welcome_data[3],
				welcome_data[4], welcome_data[5], welcome_data[6], welcome_data[7], welcome_data[8])

func add_capsule(actor, tint: Color) -> void:
	var body := MeshInstance3D.new()
	var shape := CapsuleMesh.new()
	shape.radius = 0.32
	shape.height = 1.7
	body.mesh = shape
	body.position.y = 0.85
	var surface := StandardMaterial3D.new()
	surface.albedo_color = tint
	body.material_override = surface
	actor.add_child(body)
	actor.set_meta("mesh", body)
	body.visible = multiplayer.is_server() == (actor != room.player)

func set_guest_active(index: int, active: bool) -> void:
	var actor = guests[index]
	actor.visible = active
	actor.get_node("Collider").disabled = not active
	actor.set_physics_process(active)
	actor.get_meta("mesh").visible = active
	if not active:
		actor.pending.clear()

func connected_guests() -> int:
	var n := 0
	for id in slot_peer:
		if id != 0: n += 1
	return n

func active_mask() -> int:
	var mask := 1
	for i in MAX_GUESTS:
		if slot_peer[i] != 0: mask |= 1 << (i + 1)
	return mask

func on_connect(id: int):
	if multiplayer.is_server():
		var slot := -1
		for i in MAX_GUESTS:
			if slot_peer[i] == 0:
				slot = i
				break
		if slot < 0:
			if peer: peer.disconnect_peer(id)
			return
		slot_peer[slot] = id
		peer_slot[id] = slot
		last_input_ms[slot] = Time.get_ticks_msec()
		guests[slot].respawn()
		set_guest_active(slot, true)
		roster_mask = active_mask()
		refresh_hint()
		# ENet may still be finishing the handshake here; the full state is sent
		# from host_tick once the channel is up, so the joiner never misses it.
		welcome_queue.append(id)
		for other in peer_slot:
			if other != id and live_peer(other): roster_state.rpc_id(other, roster_mask)
	elif id == 1:
		# The guest does not open a scene yet: the host's welcome carries the map
		# id, so the correct room is instantiated once, never replaced afterwards.
		status.text = "Соединение • ожидание карты…"

func on_disconnect(id: int):
	if not multiplayer.is_server(): return
	var slot := -1
	if peer_slot.has(id): slot = peer_slot[id]
	if slot < 0: return
	peer_slot.erase(id)
	slot_peer[slot] = 0
	var actor = guests[slot]
	# Never leave a prop floating: restore gravity and collisions for the body.
	actor.release()
	actor.physgun = false
	actor.build_tool = ""
	actor.tool_status = -1
	# Leave builds in the room, but retire this occupant's delete rights.
	var orphaned := false
	for prop in props:
		if int(prop.get_meta("owner")) == slot + 1:
			prop.set_meta("owner", -1)
			orphaned = true
	if orphaned:
		room.prop_rev += 1
		broadcast_props()
	actor.pending.clear()
	actor.respawn()
	inputs[slot].move_axis = Vector2.ZERO
	inputs[slot].look_delta = Vector2.ZERO
	set_guest_active(slot, false)
	roster_mask = active_mask()
	refresh_hint()
	for other in peer_slot:
		if live_peer(other): roster_state.rpc_id(other, roster_mask)
	broadcast_state()

func connection_lost():
	leave_game()
	status.text = "Связь потеряна. Можно войти снова."

## Removes the room scene and every array bound to it, leaving the peers alone.
func _close_room() -> void:
	if room:
		remove_child(room)
		room.queue_free()
	room = null
	guests.clear()
	inputs.clear()
	props.clear()
	crates.clear()
	boards.clear()

## A guest takes the host's map id from the welcome. An id this build does not
## know is a loud refusal: the connection is dropped and the lobby says why, so
## nobody ends up in a silently substituted yard.
func adopt_map(id: String) -> bool:
	if map_scene(id) == null:
		status.text = "Неизвестная карта: " + id
		print("REFUSED unknown map id from host: ", id)
		if peer:
			peer.close()
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
			peer = null
		_close_room()
		slot_peer = [0, 0, 0]
		peer_slot.clear()
		local_slot = -1
		roster_mask = 1
		pending_welcome = null
		welcome_queue.clear()
		$Menu.show()
		return false
	if room != null and id != map_id:
		_close_room()
	map_id = id
	_refresh_map_cards()
	return true

func leave_game():
	if peer:
		peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		peer = null
	_close_room()
	slot_peer = [0, 0, 0]
	peer_slot.clear()
	last_input_ms = [0, 0, 0]
	local_slot = -1
	roster_mask = 1
	pending_welcome = null
	welcome_queue.clear()
	actions.clear()
	last_axis = Vector2.ZERO
	resend_ticks = 0
	$Menu.show()

func _unhandled_input(event):
	if peer and event.is_action_pressed("ui_cancel"):
		leave_game()
		status.text = "Сеть отключена"

func _physics_process(_delta):
	if not room: return
	if multiplayer.is_server():
		host_tick()
	else:
		client_tick()

func live_peer(id: int) -> bool:
	if not multiplayer.get_peers().has(id): return false
	# A peer can still be listed while ENet tears its channels down; sending
	# then logs an engine error, so only talk to fully connected peers.
	if peer is ENetMultiplayerPeer:
		var packet_peer := peer.get_peer(id)
		if packet_peer == null: return false
		if packet_peer.get_state() != ENetPacketPeer.STATE_CONNECTED: return false
	return true

func host_tick() -> void:
	var mask := active_mask()
	for id in welcome_queue.duplicate():
		if not live_peer(id): continue
		var slot: int = peer_slot.get(id, -1)
		if slot < 0:
			welcome_queue.erase(id)
			continue
		var roster: Dictionary = room.prop_roster()
		welcome.rpc_id(id, map_id, slot, player_data(), prop_data(), holder_data(), mask,
				roster["ids"], roster["kinds"], roster["owners"], room.prop_rev)
		sync_links.rpc_id(id, link_records())
		welcome_queue.erase(id)
	for i in MAX_GUESTS:
		if slot_peer[i] == 0: continue
		var actor = guests[i]
		if Time.get_ticks_msec() - last_input_ms[i] > 1200:
			inputs[i].move_axis = Vector2.ZERO
			inputs[i].look_delta = Vector2.ZERO
		if room.outside(actor.global_position):
			actor.respawn()
	if mask != roster_mask:
		roster_mask = mask
		for peer_id in peer_slot:
			if live_peer(peer_id): roster_state.rpc_id(peer_id, mask)
		refresh_hint()
	if peer_slot.is_empty(): return
	if Engine.get_physics_frames() % SNAPSHOT_EVERY != 0: return
	var players := player_data()
	var boxes := prop_data()
	var holders := holder_data()
	for peer_id in peer_slot:
		if live_peer(peer_id):
			snapshot.rpc_id(peer_id, players, boxes, holders, mask, room.prop_rev)

func client_tick() -> void:
	if not live_peer(1): return
	var controls = room.get_node("HUD").controls
	var look: Vector2 = controls.look_delta
	resend_ticks += 1
	if controls.move_axis == last_axis and look == Vector2.ZERO and actions.is_empty() and resend_ticks < 20:
		return
	resend_ticks = 0
	command.rpc_id(1, controls.move_axis, look, actions)
	last_axis = controls.move_axis
	controls.look_delta = Vector2.ZERO
	actions.clear()

func queue_action(action: String) -> void:
	if actions.size() < MAX_ACTIONS:
		actions.append(action)

func player_data() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for actor in all_actors():
		pack_transform(actor.global_transform, out)
		out.append(actor.eyes.rotation.x)
		out.append(actor.tool_status)
	return out

func prop_data() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for prop in props:
		pack_transform(prop.global_transform, out)
	return out

func holder_data() -> PackedInt32Array:
	var out := PackedInt32Array()
	for prop in props:
		out.append(holder_of(prop))
	return out

func holder_of(prop) -> int:
	if not prop.has_meta("holder"): return -1
	var holder = prop.get_meta("holder")
	if holder == room.player: return 0
	var i: int = guests.find(holder)
	if i < 0: return -1
	return i + 1

func pack_transform(t: Transform3D, out: PackedFloat32Array) -> void:
	out.append(t.basis.x.x); out.append(t.basis.x.y); out.append(t.basis.x.z)
	out.append(t.basis.y.x); out.append(t.basis.y.y); out.append(t.basis.y.z)
	out.append(t.basis.z.x); out.append(t.basis.z.y); out.append(t.basis.z.z)
	out.append(t.origin.x); out.append(t.origin.y); out.append(t.origin.z)

func read_transform(data: PackedFloat32Array, i: int) -> Transform3D:
	var basis := Basis(Vector3(data[i], data[i + 1], data[i + 2]),
			Vector3(data[i + 3], data[i + 4], data[i + 5]),
			Vector3(data[i + 6], data[i + 7], data[i + 8]))
	return Transform3D(basis, Vector3(data[i + 9], data[i + 10], data[i + 11]))

func all_actors() -> Array:
	return [room.player] + guests

func apply_state(players: PackedFloat32Array, boxes: PackedFloat32Array, holders: PackedInt32Array, mask: int, rev: int) -> void:
	if not room: return
	for i in 4:
		var o := i * PLAYER_FLOATS
		if players.size() < o + PLAYER_FLOATS: break
		var actor = room.player if i == 0 else guests[i - 1]
		actor.global_transform = read_transform(players, o)
		actor.eyes.rotation.x = players[o + 12]
		if local_slot >= 0 and i == local_slot + 1:
			room.get_node("HUD").controls.set_tool_status(int(players[o + 13]))
	# A snapshot built before the last spawn/delete carries a stale prop order.
	# Skip its prop block entirely; the reliable roster sync follows with the
	# authoritative transforms for the new order.
	if rev == room.prop_rev:
		apply_prop_transforms(boxes, holders)
	var changed := mask != roster_mask
	roster_mask = mask
	sync_visibility()
	if changed: refresh_hint()

func apply_prop_transforms(boxes: PackedFloat32Array, holders: PackedInt32Array) -> void:
	if not room: return
	for i in mini(room.props.size(), int(boxes.size() / PROP_FLOATS)):
		room.props[i].global_transform = read_transform(boxes, i * PROP_FLOATS)
	var actors := all_actors()
	for actor in actors: actor.held = null
	for i in mini(room.props.size(), holders.size()):
		var who := holders[i]
		if who >= 0 and who < actors.size():
			actors[who].held = room.props[i]

## Clients never simulate: show every connected avatar except their own.
func sync_visibility() -> void:
	if multiplayer.is_server() or local_slot < 0: return
	for i in MAX_GUESTS:
		var active: bool = (roster_mask & (1 << (i + 1))) != 0
		guests[i].visible = active or i == local_slot
		guests[i].get_meta("mesh").visible = active and i != local_slot

func apply_welcome(slot: int, players: PackedFloat32Array, boxes: PackedFloat32Array, holders: PackedInt32Array, mask: int,
		ids: PackedInt32Array, kinds: PackedStringArray, owners: PackedInt32Array, rev: int) -> void:
	local_slot = slot
	room.local_owner = slot + 1
	room.apply_prop_roster(ids, kinds, owners, rev)
	apply_state(players, boxes, holders, mask, rev)
	guests[slot].eyes.make_current()
	sync_visibility()
	refresh_hint()

func roster_text(mask: int) -> String:
	var names := PackedStringArray(["Хозяин"])
	for i in MAX_GUESTS:
		if mask & (1 << (i + 1)):
			names.append("Гость %d" % (i + 1))
	return ", ".join(names)

func refresh_hint() -> void:
	if not room: return
	var hint: Label = room.get_node("HUD/Hint")
	if multiplayer.is_server():
		var mask := active_mask()
		if mask == 1:
			hint.text = "Ожидание игроков: %s • 1/4" % endpoint
		else:
			hint.text = "%s • %d/4" % [roster_text(mask), connected_guests() + 1]
	else:
		var me := ("Гость %d" % (local_slot + 1)) if local_slot >= 0 else "подключение"
		var count := 0
		for bit in 4:
			if roster_mask & (1 << bit): count += 1
		hint.text = "%s • %d/4 • Вы: %s" % [roster_text(roster_mask), count, me]

func _on_return_requested() -> void:
	if not room: return
	if multiplayer.is_server():
		return_to_room()
	elif peer:
		request_return.rpc_id(1)

func return_to_room() -> void:
	room.reset_world()
	for i in MAX_GUESTS:
		if slot_peer[i] != 0:
			guests[i].respawn()
		inputs[i].move_axis = Vector2.ZERO
		inputs[i].look_delta = Vector2.ZERO
	broadcast_props()
	broadcast_state()

func broadcast_state() -> void:
	if not multiplayer.is_server(): return
	for peer_id in peer_slot:
		if live_peer(peer_id):
			world_state.rpc_id(peer_id, player_data(), prop_data(), holder_data(),
					active_mask(), room.prop_rev)

## Reliable roster + transforms. Sent on every spawn/delete/reset and on join,
## so a late guest starts from the exact current set (ids, kinds, owners).
func broadcast_props() -> void:
	if not multiplayer.is_server() or not room: return
	var roster: Dictionary = room.prop_roster()
	var boxes := prop_data()
	var holders := holder_data()
	var mask := active_mask()
	for peer_id in peer_slot:
		if live_peer(peer_id):
			props_sync.rpc_id(peer_id, roster["ids"], roster["kinds"], roster["owners"],
					boxes, holders, mask, room.prop_rev)

# ------------------------------------------------------- spawn/delete cmds ---

func link_records() -> Array:
	var records := []
	for link in room.links:
		records.append([link.a.get_meta("prop_id"), link.b.get_meta("prop_id"), link.kind, link.length_limit])
	return records

func broadcast_links():
	var records := link_records()
	for id in peer_slot:
		if live_peer(id) and not welcome_queue.has(id): sync_links.rpc_id(id, records)

@rpc("authority", "call_remote", "reliable")
func sync_links(records: Array):
	if not room: return
	for link in room.links.duplicate(): room.forget_link(link)
	for record in records:
		var a = room.find_prop(record[0])
		var b = room.find_prop(record[1])
		if a and b: room.install_link(a,b,record[2],record[3],false)

func _on_spawn_requested(kind: String) -> void:
	if not room: return
	if multiplayer.is_server():
		host_spawn(0, kind)
	elif peer:
		request_spawn.rpc_id(1, kind)

func _on_delete_requested(prop_id: int) -> void:
	if not room: return
	if multiplayer.is_server():
		host_delete(0, prop_id)
	elif peer:
		request_delete.rpc_id(1, prop_id)

func host_spawn(slot: int, kind: String) -> void:
	if not room or not multiplayer.is_server(): return
	var actor = null
	if slot == 0:
		actor = room.player
	else:
		if slot < 1 or slot > MAX_GUESTS: return
		if slot_peer[slot - 1] == 0: return
		actor = guests[slot - 1]
	var result: Dictionary = room.spawn_for(kind, slot, actor)
	if result["ok"]:
		refresh_hint()
		broadcast_props()
	else:
		_notice_owner(slot, str(result["message"]))

func host_delete(slot: int, prop_id: int) -> void:
	if not room or not multiplayer.is_server(): return
	var result: Dictionary = room.delete_for(prop_id, slot)
	if result["ok"]:
		broadcast_props()
	else:
		_notice_owner(slot, str(result["message"]))

## Host-only: a pistol shot that broke a board changes the roster (and any
## weld/rope already went out through links_changed). The shooter's own peer
## gets the Russian hit/break text plus the reticle flash.
func _on_shot_resolved(actor, result: Dictionary) -> void:
	if not room or not multiplayer.is_server(): return
	var broke := bool(result.get("broke", false))
	if broke:
		broadcast_props()
		broadcast_state()
	if actor == room.player or actor == null: return
	var index: int = guests.find(actor)
	if index < 0: return
	var text := str(result.get("message", ""))
	if text == "": return
	var flash := "break" if broke else ("hit" if bool(result.get("ok", false)) else "")
	_notice_owner(index + 1, text, flash)

func _notice_owner(slot: int, text: String, flash := "") -> void:
	if text == "" or not room: return
	if slot == 0:
		room.notify(text)
	else:
		notice.rpc_id(slot_peer[slot - 1], text, flash)

@rpc("any_peer", "call_remote", "reliable")
func request_spawn(kind: String) -> void:
	if not multiplayer.is_server() or not room: return
	var sender := multiplayer.get_remote_sender_id()
	# Only members of this room may ask; the host never trusts a pose from the
	# packet, it places the prop from its own replica of that guest.
	if not peer_slot.has(sender): return
	var slot: int = peer_slot[sender]
	if slot < 0 or slot >= MAX_GUESTS or slot_peer[slot] != sender: return
	if kind.length() > 32: return
	host_spawn(slot + 1, kind)

@rpc("any_peer", "call_remote", "reliable")
func request_delete(prop_id: int) -> void:
	if not multiplayer.is_server() or not room: return
	var sender := multiplayer.get_remote_sender_id()
	if not peer_slot.has(sender): return
	var slot: int = peer_slot[sender]
	if slot < 0 or slot >= MAX_GUESTS or slot_peer[slot] != sender: return
	host_delete(slot + 1, prop_id)

@rpc("authority", "call_remote", "reliable")
func notice(text: String, flash := ""):
	if room:
		room.notify(text)
		if flash != "" and room.hud_controls:
			room.hud_controls.flash_hit(flash == "break")

@rpc("any_peer", "call_remote", "reliable")
func command(axis: Vector2, look: Vector2, buttons: Array) -> void:
	if not multiplayer.is_server(): return
	var sender := multiplayer.get_remote_sender_id()
	if not peer_slot.has(sender): return
	if not axis.is_finite() or not look.is_finite(): return
	if buttons.size() > MAX_ACTIONS: return
	var slot: int = peer_slot[sender]
	var input = inputs[slot]
	last_input_ms[slot] = Time.get_ticks_msec()
	input.move_axis = axis.limit_length()
	input.look_delta = (input.look_delta + look.limit_length(3.0)).limit_length(6.0)
	var actor = guests[slot]
	for a in buttons:
		if a in ACTIONS and actor.pending.size() < MAX_ACTIONS:
			actor.request_action(a)

@rpc("authority", "call_remote", "unreliable_ordered")
func snapshot(players: PackedFloat32Array, boxes: PackedFloat32Array, holders: PackedInt32Array, mask: int, rev: int) -> void:
	apply_state(players, boxes, holders, mask, rev)

@rpc("authority", "call_remote", "reliable")
func world_state(players: PackedFloat32Array, boxes: PackedFloat32Array, holders: PackedInt32Array, mask: int, rev: int) -> void:
	apply_state(players, boxes, holders, mask, rev)

@rpc("authority", "call_remote", "reliable")
func props_sync(ids: PackedInt32Array, kinds: PackedStringArray, owners: PackedInt32Array,
		boxes: PackedFloat32Array, holders: PackedInt32Array, mask: int, rev: int) -> void:
	if not room:
		return
	room.apply_prop_roster(ids, kinds, owners, rev)
	apply_prop_transforms(boxes, holders)
	roster_mask = mask
	sync_visibility()
	refresh_hint()

@rpc("authority", "call_remote", "reliable")
func welcome(map_name: String, slot: int, players: PackedFloat32Array, boxes: PackedFloat32Array, holders: PackedInt32Array, mask: int,
		ids: PackedInt32Array, kinds: PackedStringArray, owners: PackedInt32Array, rev: int) -> void:
	if not adopt_map(map_name):
		return
	if not room:
		pending_welcome = [slot, players, boxes, holders, mask, ids, kinds, owners, rev]
		open_room(false)
		return
	apply_welcome(slot, players, boxes, holders, mask, ids, kinds, owners, rev)

@rpc("authority", "call_remote", "reliable")
func roster_state(mask: int) -> void:
	roster_mask = mask
	refresh_hint()

@rpc("any_peer", "call_remote", "reliable")
func request_return() -> void:
	if not multiplayer.is_server(): return
	var id := multiplayer.get_remote_sender_id()
	if not peer_slot.has(id): return
	var now := Time.get_ticks_msec()
	if now - last_return_ms < 500: return
	last_return_ms = now
	return_to_room()
