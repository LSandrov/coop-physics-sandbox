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

const ACTIONS := ["grab", "throw", "jump"]
const CAPTIONS := ["Взять / отпустить", "Бросить", "Прыжок"]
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
	_build_ui()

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
	return Rect2(size - Vector2(174, 182 - i * 58) * u, Vector2(158, 50) * u)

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

func _build_ui() -> void:
	spawn_button = Button.new()
	spawn_button.name = "SpawnToggle"
	spawn_button.text = "Предметы"
	spawn_button.anchor_left = 0.0
	spawn_button.anchor_right = 0.0
	spawn_button.anchor_top = 1.0
	spawn_button.anchor_bottom = 1.0
	spawn_button.offset_left = 12
	spawn_button.offset_right = 152
	spawn_button.offset_top = -258
	spawn_button.offset_bottom = -206
	spawn_button.add_theme_font_size_override("font_size", 20)
	spawn_button.pressed.connect(toggle_panel)
	add_child(spawn_button)

	var center := CenterContainer.new()
	center.name = "PanelCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = PanelContainer.new()
	panel.name = "SpawnPanel"
	panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	var title := Label.new()
	title.text = "Песочница • предметы"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	panel_count = Label.new()
	panel_count.text = "Предметы 0/60"
	panel_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel_count.add_theme_font_size_override("font_size", 18)
	box.add_child(panel_count)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_grid)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	var delete_btn := Button.new()
	delete_btn.name = "DeleteLast"
	delete_btn.text = "Удалить последнее"
	delete_btn.custom_minimum_size = Vector2(0, 52)
	delete_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	delete_btn.add_theme_font_size_override("font_size", 18)
	delete_btn.pressed.connect(func(): delete_requested.emit())
	row.add_child(delete_btn)
	delete_button = delete_btn
	var reset_btn := Button.new()
	reset_btn.name = "ReturnAll"
	reset_btn.text = "Вернуть всё"
	reset_btn.custom_minimum_size = Vector2(0, 52)
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.add_theme_font_size_override("font_size", 18)
	reset_btn.pressed.connect(func(): reset_requested.emit())
	row.add_child(reset_btn)
	reset_button = reset_btn
	var close_btn := Button.new()
	close_btn.text = "Закрыть"
	close_btn.custom_minimum_size = Vector2(0, 52)
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_btn.add_theme_font_size_override("font_size", 18)
	close_btn.pressed.connect(func(): panel.hide())
	row.add_child(close_btn)
	note_label = Label.new()
	note_label.text = ""
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.add_theme_font_size_override("font_size", 17)
	note_label.add_theme_color_override("font_color", Color("f0c060"))
	box.add_child(note_label)
	panel.visible = false

func set_catalogue(entries: Array) -> void:
	_catalogue = entries
	if _grid == null:
		return
	for child in _grid.get_children():
		child.queue_free()
	spawn_buttons.clear()
	for entry in _catalogue:
		var button := Button.new()
		button.text = str(entry["label"])
		button.name = "Spawn_" + str(entry["id"])
		button.custom_minimum_size = Vector2(0, 58)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 20)
		var kind := str(entry["id"])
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

func _draw() -> void:
	var u := _unit()
	var center := size * 0.5
	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var start: Vector2 = center + direction * 3.0 * u
		var end: Vector2 = center + direction * 10.0 * u
		draw_line(start, end, Color.BLACK, 4.0 * u, true)
		draw_line(start, end, Color.WHITE, 2.0 * u, true)
	var stick := _origin if _move_id != -1 else Vector2(82.0 * u, size.y - 82.0 * u)
	draw_circle(stick, 55.0 * u, PANEL)
	draw_circle(stick + move_axis * 55.0 * u, 20.0 * u, ACTIVE)
	var hint_box := Rect2(0, 8 * u, size.x * 0.5, 32 * u)
	var font_size := maxi(1, roundi(17.0 * u))
	_caption("Слева — движение", hint_box, font_size)
	hint_box.position.x = size.x * 0.5
	_caption("Справа — обзор", hint_box, font_size)
	for i in ACTIONS.size():
		var rect := _button_rect(i)
		draw_rect(rect, ACTIVE if i in _buttons.values() else PANEL)
		_caption(CAPTIONS[i], rect, font_size)
