extends SceneTree
## Offline icon audit. Proves four things without a screen:
##   1. every .svg on disk loads as a 96x96 texture whose ink is flat white,
##   2. every panel button is a picture button, never text-only,
##   3. every catalogue prop and every tool/panel action resolves to a picture,
##   4. walking tool_status through one sample per state picks the expected art.
##
## Prints PASS lines and one machine-readable row per check.

const Icons := preload("res://icons.gd")
const CATALOGUE := ["small_crate", "big_crate", "plank", "barrel", "tire", "ladder"]

var seen := {}
var checked := {}

func _initialize() -> void:
	call_deferred("start")

func frames(n: int) -> void:
	for i in n:
		await process_frame

func disk_ids() -> Array:
	var ids: Array = []
	var dir := DirAccess.open(Icons.DIR)
	if dir == null:
		return ids
	for name in dir.get_files():
		if name.ends_with(".svg"):
			ids.append(name.trim_suffix(".svg"))
	ids.sort()
	return ids

func inspect(id: String) -> bool:
	seen[id] = true
	if checked.has(id):
		return checked[id]
	var texture := Icons.get_icon(id)
	if texture == null:
		print("TEX id=%s ok=false" % id)
		checked[id] = false
		return false
	var size := texture.get_size()
	var image := texture.get_image()
	if image == null or image.is_empty():
		print("TEX id=%s ok=false empty" % id)
		checked[id] = false
		return false
	image.convert(Image.FORMAT_RGBA8)
	var data := image.get_data()
	var dark := 0
	var ink := 0
	for i in range(0, data.size(), 4):
		if data[i + 3] > 8:
			ink += 1
			if data[i] < 235 or data[i + 1] < 235 or data[i + 2] < 235:
				dark += 1
	var ok: bool = int(size.x) == 96 and int(size.y) == 96 and ink > 40 and dark == 0
	print("TEX id=%s ok=%s size=%dx%d ink=%d dark=%d" % [id, ok, int(size.x), int(size.y), ink, dark])
	checked[id] = ok
	return ok

func start() -> void:
	var room = load("res://Stage1.tscn").instantiate()
	root.add_child(room)
	await frames(4)
	var hud = room.hud_controls
	var failures := 0

	# (1) Every icon file in the project, not just the ones this scene touches.
	var on_disk := disk_ids()
	print("DISK count=%d ids=%s" % [on_disk.size(), ",".join(PackedStringArray(on_disk))])
	for id in on_disk:
		if not inspect(id):
			failures += 1

	# (2) Panel buttons: every one carries a picture, none relies on text.
	var buttons: Array = hud.panel.find_children("*", "Button", true, false)
	buttons.append(hud.spawn_button)
	buttons.append(room.return_button)
	for button in buttons:
		var id := str(button.get_meta("icon_id", ""))
		var caption := ""
		for child in button.get_children():
			if child is Label:
				caption = child.text
		var has_icon: bool = button.icon is Texture2D
		var text_only: bool = button.text != ""
		var ok: bool = has_icon and not text_only and not id.is_empty()
		if not ok:
			failures += 1
		print("BUTTON name=%s icon=%s has_icon=%s text='%s' caption='%s' ok=%s" %
				[button.name, id, has_icon, button.text, caption, ok])
		if not id.is_empty() and not inspect(id):
			failures += 1

	# Layout: the panel must fit on screen and no picture button may collapse.
	hud.panel.show()
	await frames(3)
	# Headless has no real window, so measure against the project viewport.
	var view := Vector2(
			ProjectSettings.get_setting("display/window/size/viewport_width", 960),
			ProjectSettings.get_setting("display/window/size/viewport_height", 540))
	var small := 0
	for button in buttons:
		if button.size.y < 44.0:
			small += 1
	print("PANEL size=%dx%d view=%dx%d small_buttons=%d" % [
		int(hud.panel.size.x), int(hud.panel.size.y), int(view.x), int(view.y), small])
	if hud.panel.size.y > view.y or hud.panel.size.x > view.x or small > 0:
		failures += 1
	# The expanded icon has to stay a big-but-capped picture: measure the area
	# the stylebox leaves it.
	var sample: Button = hud.spawn_buttons["small_crate"]
	var style: StyleBox = sample.get_theme_stylebox("normal") if sample != null else null
	var art_h := -1
	if style != null:
		art_h = int(sample.size.y - style.content_margin_top - style.content_margin_bottom)
	print("ICONAREA prop=%dpx toggle=%dpx" % [art_h, int(hud.spawn_button.size.y)])
	if art_h < 40 or art_h > 66:
		failures += 1
	hud.panel.hide()

	# (3) Every catalogue prop resolves through the table the panel used.
	for entry in CATALOGUE:
		var id: String = hud.prop_icon(entry)
		var ok: bool = hud.spawn_buttons.has(entry) and Icons.has(id)
		if not ok:
			failures += 1
		print("PROP id=%s icon=%s button=%s ok=%s" % [entry, id, hud.spawn_buttons.has(entry), ok])

	# (4) The state table itself, one row per sampled tool_status.
	for status in hud.STATE_SAMPLES:
		hud.set_tool_status(status)
		print("MAP status=%d grab=%s throw=%s jump=%s tool=%s reticle=%s" % [
			status, hud.action_icon(0), hud.action_icon(1), hud.action_icon(2),
			hud.action_icon(3), hud.reticle_icon()])
		for id in [hud.action_icon(0), hud.action_icon(1), hud.action_icon(2),
				hud.action_icon(3), hud.reticle_icon()]:
			if not str(id).is_empty() and not on_disk.has(id):
				failures += 1
				print("MAP-MISSING status=%d id=%s" % [status, id])
	hud.set_tool_status(-1)

	# (5) Tile geometry: the caption strip lives inside its own button and the
	# picture sits fully above it, so a lower button can never cover the text
	# (that overlap is what made the right-hand captions look crooked).
	hud.set_size(view)
	await frames(2)
	var u: float = hud._unit()
	for i in hud.ACTIONS.size():
		var rect: Rect2 = hud._button_rect(i)
		var strip: Rect2 = hud._caption_rect(rect, u)
		var art := Rect2(rect.position, Vector2(rect.size.x, rect.size.y - hud.CAPTION_STRIP * u))
		var inside: bool = rect.encloses(strip)
		var art_px := int(round(art.size.y))
		var on_screen: bool = rect.position.x >= 0.0 and rect.position.y >= 0.0 \
				and rect.end.x <= view.x + 0.5 and rect.end.y <= view.y + 0.5
		var ok: bool = inside and on_screen and art_px >= 40
		if not ok:
			failures += 1
		print("GEOM i=%d inside=%s on_screen=%s art=%d strip_bottom=%.1f rect_bottom=%.1f ok=%s" % [
			i, inside, on_screen, art_px, strip.end.y, rect.end.y, ok])

	# (6) Captions must also fit: a string wider than its strip is clipped or
	# overflows to the screen edge, which reads as a crooked label.
	var font: Font = hud.get_theme_default_font()
	var caption_px := maxi(1, roundi(13.0 * u))
	for i in hud.ACTIONS.size():
		var rect: Rect2 = hud._button_rect(i)
		var strip: Rect2 = hud._caption_rect(rect, u)
		var text: String = hud.CAPTIONS[i]
		var text_w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, caption_px).x
		var fits: bool = text_w <= strip.size.x
		if not fits:
			failures += 1
		print("FIT i=%d text='%s' width=%d strip=%d fits=%s" % [
			i, text, int(ceil(text_w)), int(strip.size.x), fits])
	for button in buttons:
		var label: Label = null
		for child in button.get_children():
			if child is Label:
				label = child
		if label == null:
			continue
		var size_px := label.get_theme_font_size("font_size")
		var label_w: float = font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var label_fits: bool = label_w <= button.size.x - 4.0
		if not label_fits:
			failures += 1
		print("FIT name=%s text='%s' width=%d button=%d fits=%s" % [
			button.name, label.text, int(ceil(label_w)), int(button.size.x), label_fits])


	# Lobby map cards: both are picture buttons and both pictures load.
	var lobby = load("res://Lobby.tscn").instantiate()
	root.add_child(lobby)
	await frames(4)
	for card_name in ["MapYard", "MapGarage"]:
		var card: Button = lobby.get_node_or_null("Menu/Box/Maps/" + card_name)
		if card == null:
			failures += 1
			print("CARD name=%s ok=false missing" % card_name)
			continue
		var card_id := str(card.get_meta("icon_id", ""))
		var caption := ""
		for child in card.get_children():
			if child is Label:
				caption = child.text
		var card_ok: bool = card.icon is Texture2D and card.text == "" \
				and not card_id.is_empty() and caption != "" \
				and card.custom_minimum_size.y >= 140.0
		if not card_ok:
			failures += 1
		print("CARD name=%s icon=%s has_icon=%s text='%s' caption='%s' ok=%s" % [
			card_name, card_id, card.icon is Texture2D, card.text, caption, card_ok])
		if not card_id.is_empty() and not inspect(card_id):
			failures += 1

	for id in seen.keys():
		if not on_disk.has(id):
			failures += 1
	print("REF count=%d" % seen.size())

	# A missing id must fail safe instead of returning junk.
	var missing := Icons.get_icon("definitely-not-an-icon")
	print("FALLBACK missing_null=%s has_false=%s" % [missing == null, not Icons.has("definitely-not-an-icon")])
	if missing != null or Icons.has("definitely-not-an-icon"):
		failures += 1

	# HUD counters lead with a picture.
	var board_icon = room.get_node_or_null("HUD/BoardIcon")
	var count_icon = hud.panel.find_child("CountIcon", true, false)
	var hud_ok: bool = board_icon != null and board_icon.texture is Texture2D \
			and count_icon != null and count_icon.texture is Texture2D
	print("HUD board_icon=%s board_text='%s' count_icon=%s" % [
		board_icon != null and board_icon.texture is Texture2D,
		room.board_counter.text, count_icon != null and count_icon.texture is Texture2D])
	if not hud_ok:
		failures += 1

	if failures == 0:
		print("PASS icons")
		quit(0)
	else:
		printerr("icons: %d failures" % failures)
		quit(1)
