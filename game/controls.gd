extends Control
## Touch ownership is assigned on press and never changes during a gesture.
## The sandbox spawn panel lives here too: a real Button tree so phone taps use
## Godot's GUI focus/feedback, guarded so touches over the panel never start a
## look-drag. While the panel is hidden it covers nothing.

signal action_requested(action: String)
signal spawn_requested(kind: String)
signal delete_requested
signal reset_requested

var move_axis := Vector2.ZERO
## Radians, positive right/down. The player reads and clears this accumulator.
var look_delta := Vector2.ZERO

const ACTIONS := ["grab", "throw", "jump", "tool"]
const CAPTIONS := ["Взять / отпустить", "Бросить", "Прыжок", "Рука → Физпушка"]
## Every action is a picture first: these are the resting ids, the state table
## below swaps in the variant that matches what the button will do right now.
const ACTION_ICONS := {"grab": "hand-grab", "throw": "throw", "jump": "jump", "tool": "tool-to-gun"}
## Spawnable catalogue ids resolve to their pictogram here. Map props (board,
## support) reuse the same table so the HUD counter can ask for one too.
const PROP_ICONS := {
	"small_crate": "crate-small", "big_crate": "crate-big", "plank": "plank",
	"barrel": "barrel", "tire": "tire", "ladder": "ladder",
	"board": "board", "support": "support",
}
## One sample per distinct picture, so the icon probe can prove the whole table.
const STATE_SAMPLES := [-1, 0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 20, 21, 22, 23]
const ICONS := preload("res://icons.gd")
const HIT_FLASH := 0.55
var tool_status := -1
## Short-lived reticle feedback for the fictional pistol: a ring plus Russian
## text, orange when a board breaks.
var hit_flash := 0.0
var hit_broke := false
const PANEL := Color(0.04, 0.08, 0.12, 0.72)
const ACTIVE := Color(0.10, 0.48, 0.62, 0.87)
var _move_id := -1
var _look_id := -1
var _origin := Vector2.ZERO
var _look_at := Vector2.ZERO
var _buttons := {} # finger index -> button index
var spawn_button: Button
var panel: PanelContainer
var spawn_buttons: Dictionary = {} # catalogue id -> Button
var delete_button: Button
var reset_button: Button
var panel_count: Label
var note_label: Label
var _grid: GridContainer
var _catalogue: Array = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_clear)
	visibility_changed.connect(_clear)
	set_process(false)
	_build_ui()

func flash_hit(broke: bool) -> void:
	hit_flash = HIT_FLASH
	hit_broke = broke
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	if hit_flash <= 0.0:
		set_process(false)
		return
	hit_flash = maxf(0.0, hit_flash - delta)
	queue_redraw()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_EXIT_TREE]:
		_clear()

func _clear() -> void:
	_move_id = -1
	_look_id = -1
	_buttons.clear()
	move_axis = Vector2.ZERO
	look_delta = Vector2.ZERO
	queue_redraw()

func _unit() -> float:
	return maxf(0.01, minf(size.x / 400.0, size.y / 480.0))

func _button_rect(i: int) -> Rect2:
	var u := _unit()
	# The picture and its caption share one tile: the caption strip is reserved
	# inside the button, so a lower button can never paint over it.
	return Rect2(size - Vector2(174, 190 + i * 72) * u, Vector2(158, 58) * u)

# ------------------------------------------------------------------ touch ----

func _ui_at(p: Vector2) -> bool:
	# Presses over real Controls must reach Godot's GUI layer, not the look pad.
	if spawn_button and spawn_button.is_visible_in_tree() and spawn_button.get_global_rect().has_point(p):
		return true
	if panel and panel.is_visible_in_tree() and panel.get_global_rect().has_point(p):
		return true
	return false

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var p := make_canvas_position_local(event.position)
		if event.pressed and not event.canceled and _ui_at(p):
			return # Let the Button handle it; do not mark the event handled.
		if event.pressed and not event.canceled:
			_begin(event.index, p)
		else:
			if event.index == _move_id:
				_move_id = -1
				move_axis = Vector2.ZERO
			elif event.index == _look_id:
				_look_id = -1 # Keep pending look until the player consumes it.
			_buttons.erase(event.index)
	elif event is InputEventScreenDrag:
		var p := make_canvas_position_local(event.position)
		if event.index != _move_id and event.index != _look_id and _ui_at(p):
			return
		if event.index == _move_id:
			move_axis = ((p - _origin) / (55.0 * _unit())).limit_length()
		elif event.index == _look_id:
			look_delta += (p - _look_at) * (0.003 / _unit())
			_look_at = p
	else:
		return
	get_viewport().set_input_as_handled()
	queue_redraw()

func _begin(id: int, p: Vector2) -> void:
	if id == _move_id or id == _look_id or _buttons.has(id):
		return
	for i in ACTIONS.size():
		if tool_status in range(4) and ACTIONS[i] == "throw": continue
		if _button_rect(i).has_point(p):
			_buttons[id] = i
			action_requested.emit(ACTIONS[i])
			return
	if p.x < size.x * 0.5:
		if _move_id == -1:
			_move_id = id
			_origin = p
	elif _look_id == -1:
		_look_id = id
		_look_at = p

# ------------------------------------------------------------------- panel ---

## A panel button is a picture with a tiny caption under it. Names and pressed
## handlers stay untouched so probes find the same nodes as before.
func _paint_button(button: Button, icon_id: String, caption: String, font_size := 12) -> void:
	ICONS.paint_button(button, icon_id, caption, font_size)

func _icon_button(node_name: String, icon_id: String, caption: String, height: float, font_size := 12) -> Button:
	var button := Button.new()
	button.name = node_name
	button.custom_minimum_size = Vector2(0, height)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_button(button, icon_id, caption, font_size)
	return button

func _build_ui() -> void:
	spawn_button = Button.new()
	spawn_button.name = "SpawnToggle"
	spawn_button.anchor_left = 0.0
	spawn_button.anchor_right = 0.0
	spawn_button.anchor_top = 1.0
	spawn_button.anchor_bottom = 1.0
	spawn_button.offset_left = 12
	spawn_button.offset_right = 168
	spawn_button.offset_top = -278
	spawn_button.offset_bottom = -200
	_paint_button(spawn_button, "spawn-panel", "Предметы", 13)
	spawn_button.pressed.connect(toggle_panel)
	add_child(spawn_button)

	var center := CenterContainer.new()
	center.name = "PanelCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = PanelContainer.new()
	panel.name = "SpawnPanel"
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)
	var title := Label.new()
	title.text = "Песочница • предметы"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	box.add_child(title)
	var count_row := HBoxContainer.new()
	count_row.alignment = BoxContainer.ALIGNMENT_CENTER
	count_row.add_theme_constant_override("separation", 8)
	box.add_child(count_row)
	var count_icon := TextureRect.new()
	count_icon.name = "CountIcon"
	count_icon.texture = ICONS.get_icon("crate-small")
	count_icon.custom_minimum_size = Vector2(22, 22)
	count_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	count_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	count_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count_row.add_child(count_icon)
	panel_count = Label.new()
	panel_count.text = "Предметы 0/60"
	panel_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel_count.add_theme_font_size_override("font_size", 17)
	count_row.add_child(panel_count)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_grid)
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	box.add_child(tools)
	for kind in [["weld", "Сварка"], ["rope", "Верёвка"], ["pistol", "Пистолет"]]:
		var btn := _icon_button(kind[0], kind[0], kind[1], 68)
		btn.pressed.connect(func(): action_requested.emit(kind[0]); panel.hide())
		tools.add_child(btn)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	var delete_btn := _icon_button("DeleteLast", "delete-last", "Удалить", 66)
	delete_btn.pressed.connect(func(): delete_requested.emit())
	row.add_child(delete_btn)
	delete_button = delete_btn
	var reset_btn := _icon_button("ReturnAll", "reset-all", "Вернуть", 66)
	reset_btn.pressed.connect(func(): reset_requested.emit())
	row.add_child(reset_btn)
	reset_button = reset_btn
	var close_btn := _icon_button("Close", "close", "Закрыть", 66)
	close_btn.pressed.connect(func(): panel.hide())
	row.add_child(close_btn)
	note_label = Label.new()
	note_label.text = ""
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.add_theme_font_size_override("font_size", 15)
	note_label.add_theme_color_override("font_color", Color("f0c060"))
	box.add_child(note_label)
	panel.visible = false

func prop_icon(kind: String) -> String:
	return str(PROP_ICONS.get(kind, "crate-small"))

## The picture on round button `i` for the current tool_status. A child should
## see: hand to grab, hand dropping to let go, dots to pick a first/second end,
## X to cancel a selection, a flash to fire.
func action_icon(i: int) -> String:
	var action: String = ACTIONS[i]
	if tool_status >= 20:
		match action:
			"grab": return "fire"
			"throw": return "pistol"
			"tool": return "tool-to-gun"
	elif tool_status >= 4:
		match action:
			"grab": return "select-second" if (tool_status - 4) % 6 >= 3 else "select-first"
			"throw": return "cancel-selection"
			"tool": return "tool-to-gun"
	elif tool_status >= 0:
		match action:
			"grab": return "hand-release" if tool_status == 3 else "hand-grab"
			"tool": return "gun-to-hand"
	return str(ACTION_ICONS.get(action, "hand-grab"))

## What the player is holding, painted in the middle of the reticle.
func reticle_icon() -> String:
	if tool_status >= 20:
		return "aim-target"
	if tool_status >= 10:
		return "rope"
	if tool_status >= 4:
		return "weld"
	if tool_status >= 0:
		return "physgun"
	return ""

func set_catalogue(entries: Array) -> void:
	_catalogue = entries
	if _grid == null:
		return
	for child in _grid.get_children():
		child.queue_free()
	spawn_buttons.clear()
	for entry in _catalogue:
		var kind := str(entry["id"])
		var button := _icon_button("Spawn_" + kind, prop_icon(kind), str(entry["label"]), 74, 12)
		button.pressed.connect(func(): spawn_requested.emit(kind))
		_grid.add_child(button)
		spawn_buttons[kind] = button

func toggle_panel() -> void:
	panel.visible = not panel.visible
	note_label.text = ""
	_clear()

func set_counts(count: int, maximum: int) -> void:
	if panel_count:
		panel_count.text = "Предметы %d/%d" % [count, maximum]

func show_note(text: String) -> void:
	if note_label:
		note_label.text = text

# -------------------------------------------------------------------- draw ---

func _caption(text: String, box: Rect2, font_size: int) -> void:
	var font := get_theme_default_font()
	var baseline := box.get_center().y + (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	var pos := Vector2(box.position.x, baseline)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, font_size, maxi(2, font_size / 7), Color.BLACK)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, font_size, Color.WHITE)

## Crosshair while empty-handed, the equipped tool's pictogram once there is one.
func _draw_reticle(center: Vector2, u: float) -> void:
	var texture := ICONS.get_icon(reticle_icon())
	if texture != null:
		var side := 30.0 * u
		draw_texture_rect(texture, Rect2(center - Vector2(side, side) * 0.5, Vector2(side, side)), false)
		return
	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var start: Vector2 = center + direction * 3.0 * u
		var end: Vector2 = center + direction * 10.0 * u
		draw_line(start, end, Color.BLACK, 4.0 * u, true)
		draw_line(start, end, Color.WHITE, 2.0 * u, true)

## Height reserved inside a tile for the caption strip, in unit space.
const CAPTION_STRIP := 18.0

## Paints `icon_id` centred in the part of `rect` above the caption strip; false
## when the art is missing, so the caller can keep the old text-only button.
func _draw_action_icon(rect: Rect2, icon_id: String) -> bool:
	var texture := ICONS.get_icon(icon_id)
	if texture == null:
		return false
	var u := _unit()
	var area := Rect2(rect.position, Vector2(rect.size.x, rect.size.y - CAPTION_STRIP * u))
	var side := minf(area.size.x, area.size.y) * 0.9
	var box := Rect2(area.get_center() - Vector2(side, side) * 0.5, Vector2(side, side))
	draw_texture_rect(texture, box, false)
	return true

## Caption strip inside the tile: same centre as the picture, nothing outside
## the button, so the tile below cannot cover it.
func _caption_rect(rect: Rect2, u: float) -> Rect2:
	return Rect2(rect.position.x + 2.0 * u, rect.end.y - (CAPTION_STRIP - 1.0) * u,
			rect.size.x - 4.0 * u, (CAPTION_STRIP - 2.0) * u)

func set_tool_status(status: int) -> void:
	if tool_status != status:
		tool_status = status
		queue_redraw()

func _draw() -> void:
	var u := _unit()
	var center := size * 0.5
	_draw_reticle(center, u)
	var stick := _origin if _move_id != -1 else Vector2(82.0 * u, size.y - 82.0 * u)
	draw_circle(stick, 55.0 * u, PANEL)
	draw_circle(stick + move_axis * 55.0 * u, 20.0 * u, ACTIVE)
	var hint_box := Rect2(0, 8 * u, size.x * 0.5, 32 * u)
	var font_size := maxi(1, roundi(17.0 * u))
	_caption("Слева — движение", hint_box, font_size)
	hint_box.position.x = size.x * 0.5
	_caption("Справа — обзор", hint_box, font_size)
	for i in ACTIONS.size():
		if tool_status in range(4) and ACTIONS[i] == "throw": continue
		var rect := _button_rect(i)
		draw_rect(rect, ACTIVE if i in _buttons.values() else PANEL)
		var caption: String = CAPTIONS[i]
		if tool_status >= 20:
			if ACTIONS[i] == "tool": caption = "К физпушке"
			if ACTIONS[i] == "grab": caption = "Выстрел"
			if ACTIONS[i] == "throw": caption = "Убрать пистолет"
		elif tool_status >= 0:
			if ACTIONS[i] == "tool": caption = "Физпушка → Рука"
			if ACTIONS[i] == "grab": caption = "Отпустить" if tool_status == 3 else "Захватить"
		if tool_status >= 4 and tool_status < 20:
			if ACTIONS[i] == "tool": caption = "К физпушке"
			if ACTIONS[i] == "throw": caption = "Отмена выбора"
			if ACTIONS[i] == "grab": caption = "Выбрать второй" if (tool_status-4)%6 >= 3 else "Выбрать первый"
		if _draw_action_icon(rect, action_icon(i)):
			_caption(caption, _caption_rect(rect, u), maxi(1, roundi(13.0 * u)))
		else:
			_caption(caption, rect, font_size)
	if tool_status >= 20:
		var pistol_tips := ["Нет цели", "Доска", "Только доски", "Доска в руках"]
		_caption("Пистолет: " + pistol_tips[mini(tool_status - 20, 3)],
				Rect2(center + Vector2(-150, 14) * u, Vector2(300, 30) * u), font_size)
	elif tool_status >= 4:
		var tool := "Верёвка" if tool_status >= 10 else "Сварка"
		var tip: String = ["Нет цели", "Можно выбрать", "Недоступно"][(tool_status-4)%3]
		_caption(tool + ": " + tip, Rect2(center+Vector2(-130,14)*u,Vector2(260,30)*u),font_size)
	elif tool_status >= 0:
		var tips := ["Нет цели", "Можно взять", "Уже занято", "Удерживается"]
		_caption(tips[tool_status], Rect2(center + Vector2(-90, 14)*u, Vector2(180, 30)*u), font_size)
	if hit_flash > 0.0:
		var fade := hit_flash / HIT_FLASH
		var tint := Color("ff8a3c") if hit_broke else Color("ffe066")
		draw_arc(center, (16.0 + 9.0 * (1.0 - fade)) * u, 0.0, TAU, 24, tint, 3.0 * u, true)
		_caption("ДОСКА СЛОМАНА" if hit_broke else "ПОПАДАНИЕ",
				Rect2(center + Vector2(-120, 28) * u, Vector2(240, 28) * u),
				maxi(1, roundi(18.0 * u)))
