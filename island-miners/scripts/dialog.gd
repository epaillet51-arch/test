class_name Dialog
extends CanvasLayer
## Centred panel over a dimmed game, used for pause and results.

signal chosen(id: StringName)

## What the Android back button picks.
var back_choice: StringName:
	get: return &"resume" if _options.has(&"resume") else &"menu"

var _title: String
var _rows: Array
var _options: Dictionary
var _with_sound_switch := false


## `rows` holds [text, color] pairs, `options` maps ids to button texts.
## The first option is highlighted.
func setup(title: String, rows: Array, options: Dictionary, with_sound_switch := false) -> void:
	_with_sound_switch = with_sound_switch
	_title = title
	_rows = rows
	_options = options


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.color = Color(0, 0.05, 0.08, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.theme = UIKit.theme()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIKit.box(Color(UIKit.PANEL, 0.95), 24, 32))
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	var heading := UIKit.label(_title, 44, UIKit.ACCENT)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(heading)
	for r in _rows:
		var l := UIKit.label(r[0], 24, r[1])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	if _with_sound_switch:
		var s := UIKit.sound_button()
		s.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(s)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	var first := true
	for id: StringName in _options:
		var b := UIKit.primary_button(_options[id]) if first else Button.new()
		b.text = _options[id]
		b.custom_minimum_size = Vector2(260, 84)
		UIKit.on_press(b, func() -> void: chosen.emit(id))
		row.add_child(b)
		first = false
