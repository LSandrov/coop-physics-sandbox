extends CanvasLayer

const Controls = preload("res://controls.gd")
var controls := Controls.new()

func _ready() -> void:
	add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	move_child(controls, 0)
