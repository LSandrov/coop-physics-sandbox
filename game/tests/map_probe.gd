extends SceneTree
## Offline lobby check for map cards and the map registry.
## The two cards must be picture buttons, the host choice must drive the room
## scene, and an unknown id must be refused with a visible message rather than
## silently falling back to the yard.

var lobby
var done := false

func _initialize() -> void:
	call_deferred("start")

func fail(reason: String) -> void:
	if done: return
	done = true
	printerr("map-selection: ", reason)
	quit(1)

func check(condition: bool, reason: String) -> bool:
	if not condition:
		fail(reason)
	return condition

func caption_of(button: Button) -> String:
	for child in button.get_children():
		if child is Label:
			return child.text
	return ""

func start() -> void:
	lobby = load("res://Lobby.tscn").instantiate()
	root.add_child(lobby)
	await process_frame
	await process_frame

	var yard_card: Button = lobby.get_node_or_null("Menu/Box/Maps/MapYard")
	var garage_card: Button = lobby.get_node_or_null("Menu/Box/Maps/MapGarage")
	if not check(yard_card != null and garage_card != null, "lobby has no map cards"):
		return
	for card in [yard_card, garage_card]:
		if not check(card.text == "", "map card relies on text: " + card.text):
			return
		if not check(card.icon is Texture2D, "map card has no picture: " + str(card.name)):
			return
		if not check(not str(card.get_meta("icon_id", "")).is_empty(), "map card has no icon id"):
			return
		if not check(card.custom_minimum_size.y >= 140.0, "map card is not big: " + str(card.name)):
			return
		if not check(caption_of(card) != "", "map card has no caption: " + str(card.name)):
			return
	if not check(str(yard_card.get_meta("icon_id")) == "map-yard", "yard card icon"):
		return
	if not check(str(garage_card.get_meta("icon_id")) == "map-garage", "garage card icon"):
		return
	if not check(lobby.map_id == "yard", "default map is " + lobby.map_id):
		return
	if not check(lobby.map_scene("yard") != null and lobby.map_scene("garage") != null, "map registry incomplete"):
		return
	if not check(str(lobby.map_scene("garage").resource_path) == "res://Garage.tscn", "garage scene path"):
		return

	# The host choice comes from the card, not a hidden default.
	garage_card.pressed.emit()
	if not check(lobby.map_id == "garage", "garage card did not select the garage"):
		return
	yard_card.pressed.emit()
	if not check(lobby.map_id == "yard", "yard card did not select the yard"):
		return
	garage_card.pressed.emit()

	# An id the game does not know is refused loudly and never substituted.
	var before: String = lobby.map_id
	if not check(not lobby.select_map("hangar"), "unknown map id was accepted"):
		return
	if not check(lobby.map_id == before, "unknown map id changed the selection"):
		return
	if not check(lobby.map_scene("hangar") == null, "unknown map id resolved to a scene"):
		return
	if not check("Неизвестная карта" in lobby.status.text, "unknown map refusal is silent: " + lobby.status.text):
		return
	if lobby.adopt_map("hangar"):
		fail("welcome accepted an unknown map id")
		return
	if not check("Неизвестная карта" in lobby.status.text, "welcome refusal is silent"):
		return
	lobby.map_id = "hangar"
	if lobby.host_game("127.0.0.1", true) == OK:
		fail("host started a room with an unknown map")
		return
	if not check("Неизвестная карта" in lobby.status.text, "host refusal is silent"):
		return
	lobby.map_id = "garage"
	print("PASS map-cards ids=map-yard,map-garage")
	print("PASS map-unknown refuse='%s'" % lobby.status.text)

	# Offline play honours the host's card too.
	lobby.get_node("Menu/Box/Offline").pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	var room = current_scene
	if not check(room != null, "offline did not open a scene"):
		return
	if not check(room.scene_file_path == "res://Garage.tscn", "offline opened " + room.scene_file_path):
		return
	if not check(room.map_id == "garage", "offline room map id " + str(room.map_id)):
		return
	if not check(room.props.size() == room.map_prop_count and room.boards.size() == 3, "garage props at start"):
		return
	print("PASS map-offline scene=%s props=%d" % [room.scene_file_path, room.props.size()])
	quit()
