extends Control
## Touch ownership is assigned on press and never changes during a gesture.

signal action_requested(action: String)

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

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_clear)
	visibility_changed.connect(_clear)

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

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_begin(event.index, make_canvas_position_local(event.position))
		else:
			if event.index == _move_id:
				_move_id = -1
				move_axis = Vector2.ZERO
			elif event.index == _look_id:
				_look_id = -1 # Keep pending look until the player consumes it.
			_buttons.erase(event.index)
	elif event is InputEventScreenDrag:
		var p := make_canvas_position_local(event.position)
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
