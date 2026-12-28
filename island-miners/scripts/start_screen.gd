class_name StartScreen
extends CanvasLayer
## Title, the choice of AI opponents for playing alone, and the LAN options.

signal start_requested(opponents: int)
signal create_requested
signal join_requested
signal settings_requested

const MAX_OPPONENTS := 5

var opponents := 2
var _hint: Label


func setup(initial: int) -> void:
	opponents = initial


func _ready() -> void:
	var col := UIKit.page(self)
	UIKit.centered(col, "Island Miners", 60, UIKit.ACCENT)
	UIKit.centered(col, "Claim islands. Dig ore. Outgrow your rivals.", 24, UIKit.MUTED)
	UIKit.centered(col, "AI opponents", 28)
	col.add_child(UIKit.number_row(0, MAX_OPPONENTS, opponents, _select))
	_hint = UIKit.centered(col, "", 22, UIKit.MUTED)
	_select(opponents)

	var start := UIKit.primary_button("Start game")
	start.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UIKit.on_press(start, func() -> void: start_requested.emit(opponents))
	col.add_child(start)

	col.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var create := UIKit.button("Create LAN game")
	UIKit.on_press(create, func() -> void: create_requested.emit())
	row.add_child(create)
	var join := UIKit.button("Join LAN game")
	UIKit.on_press(join, func() -> void: join_requested.emit())
	row.add_child(join)
	var settings := UIKit.button("Settings")
	UIKit.on_press(settings, func() -> void: settings_requested.emit())
	row.add_child(settings)


func _select(count: int) -> void:
	opponents = count
	var islands := World.island_total(count + 1)
	var rivals := "No rivals, explore freely" if count == 0 else ("1 rival" if count == 1 else "%d rivals" % count)
	_hint.text = "%s  ·  %d islands" % [rivals, islands]
