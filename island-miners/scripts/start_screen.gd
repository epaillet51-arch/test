class_name StartScreen
extends CanvasLayer
## Title and the choice of how many AI opponents to face.

signal start_requested(opponents: int)

const MAX_OPPONENTS := 5

var opponents := 2
var _hint: Label


func setup(initial: int) -> void:
	opponents = initial


func _ready() -> void:
	var root := MarginContainer.new()
	root.theme = UIKit.theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	UIKit.apply_safe_area(root)

	var center := CenterContainer.new()
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIKit.box(UIKit.PANEL, 24, 32))
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	panel.add_child(col)

	_centered(col, UIKit.label("Island Miners", 64, UIKit.ACCENT))
	_centered(col, UIKit.label("Claim islands. Dig ore. Outgrow your rivals.", 24, UIKit.MUTED))
	_centered(col, UIKit.label("AI opponents", 28))

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var group := ButtonGroup.new()
	for i in MAX_OPPONENTS + 1:
		var b := Button.new()
		b.text = str(i)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == opponents
		b.custom_minimum_size = Vector2(88, 88)
		b.add_theme_font_size_override("font_size", 34)
		b.add_theme_stylebox_override("pressed", UIKit.box(UIKit.ACCENT))
		b.add_theme_stylebox_override("hover_pressed", UIKit.box(UIKit.ACCENT))
		b.add_theme_color_override("font_pressed_color", Color("1b2a33"))
		b.add_theme_color_override("font_hover_pressed_color", Color("1b2a33"))
		b.pressed.connect(_select.bind(i))
		row.add_child(b)

	_hint = UIKit.label("", 22, UIKit.MUTED)
	_centered(col, _hint)
	_select(opponents)

	var start := UIKit.primary_button("Start game")
	start.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	start.pressed.connect(func() -> void: start_requested.emit(opponents))
	col.add_child(start)


func _select(count: int) -> void:
	opponents = count
	var islands := World.island_total(count + 1)
	var rivals := "No rivals, explore freely" if count == 0 else ("1 rival" if count == 1 else "%d rivals" % count)
	_hint.text = "%s  ·  %d islands" % [rivals, islands]


func _centered(parent: Control, l: Label) -> void:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
