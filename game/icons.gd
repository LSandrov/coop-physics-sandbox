class_name GameIcons
extends RefCounted
## One place that turns an icon id into a Texture2D.
##
## Icons are flat white pictograms under res://icons/, 96x96, drawn for players
## who cannot read. Godot only loads .svg through the import pipeline, so a
## checkout that has never been imported falls back to rasterising the source
## text; both paths cache the same texture, and a missing id returns null so
## callers can fall back to a text caption instead of crashing.

const DIR := "res://icons/"
const PIXELS := 96

static var _cache: Dictionary = {}

static func has(id: String) -> bool:
	if id.is_empty():
		return false
	if not _cache.has(id):
		_cache[id] = _load(id)
	return _cache[id] != null

static func get_icon(id: String) -> Texture2D:
	if not has(id):
		return null
	return _cache[id]

static func _load(id: String) -> Texture2D:
	var path := DIR + id + ".svg"
	var imported: Texture2D = _imported(path)
	if imported != null:
		return imported
	if not FileAccess.file_exists(path):
		return null
	var source := FileAccess.get_file_as_string(path)
	if source.is_empty():
		return null
	var image := Image.new()
	if image.load_svg_from_string(source, float(PIXELS) / 96.0) != OK:
		return null
	if image.is_empty():
		return null
	return ImageTexture.create_from_image(image)

## Godot can only load a .svg through the import pipeline. Three states matter:
## an imported project (sidecar + cached texture), a fresh checkout (source only,
## rasterise it) and an exported build (no source, the path is remapped). A
## sidecar whose cache is missing must not be touched: load() would log an error.
static func _imported(path: String) -> Texture2D:
	var sidecar := path + ".import"
	if FileAccess.file_exists(sidecar):
		var meta := FileAccess.get_file_as_string(sidecar)
		var marker := 'path="'
		var start := meta.find(marker)
		if start < 0:
			return null
		start += marker.length()
		var end := meta.find('"', start)
		if end < 0:
			return null
		var cached := meta.substr(start, end - start)
		if cached.begins_with("res://") and not FileAccess.file_exists(cached):
			return null
	elif FileAccess.file_exists(path) or not ResourceLoader.exists(path):
		return null
	var loaded = load(path)
	if loaded is Texture2D:
		return loaded
	return null

## Turns a Button into a picture button: the icon is the dominant element and a
## tiny caption sits under it. A missing texture leaves the caption alone, so a
## button is never blank.
static func paint_button(button: Button, id: String, caption: String, font_size := 12) -> void:
	button.text = ""
	button.icon = get_icon(id)
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	# Button has no icon_max_width in 4.4: the content margin of the button's
	# own styleboxes reserves the caption strip and caps the expanded icon.
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := button.get_theme_stylebox(state)
		if style is StyleBox:
			var copy: StyleBox = style.duplicate()
			copy.content_margin_top = 2
			copy.content_margin_bottom = font_size + 10.0
			button.add_theme_stylebox_override(state, copy)
	button.set_meta("icon_id", id)
	button.add_theme_font_size_override("font_size", font_size)
	if caption.is_empty():
		return
	var label := Label.new()
	label.name = "Caption"
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 3)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -font_size - 9
	label.offset_bottom = -2
	button.add_child(label)
