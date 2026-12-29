class_name SettingsScreen
extends CanvasLayer
## Options to set before a game. They are remembered.

signal closed

const HINTS: Array[String] = [
	"The volcano sleeps",
	"A fireball destroys a random building about every 2 minutes",
	"A fireball destroys a random building about every minute",
	"A fireball destroys a random building about every 30 seconds",
]

var _hint: Label


func _ready() -> void:
	var col := UIKit.page(self)
	col.custom_minimum_size.x = 720
	UIKit.centered(col, "Settings", 44, UIKit.ACCENT)
	UIKit.centered(col, "Volcano activity", 28)
	col.add_child(UIKit.option_row(Volcano.ACTIVITY_NAMES, Settings.volcano_activity, _set_volcano))
	_hint = UIKit.centered(col, HINTS[Settings.volcano_activity], 22, UIKit.MUTED)
	# Side by side, or the page gets too tall for the screen.
	var pair := HBoxContainer.new()
	pair.alignment = BoxContainer.ALIGNMENT_CENTER
	pair.add_theme_constant_override("separation", 70)
	col.add_child(pair)
	var left := VBoxContainer.new()
	pair.add_child(left)
	UIKit.centered(left, "Graphics", 28)
	left.add_child(UIKit.option_row(["Low", "High"], int(Settings.high_graphics), func(i: int) -> void: Settings.set_graphics(i == 1)))
	var right := VBoxContainer.new()
	pair.add_child(right)
	UIKit.centered(right, "Sound", 28)
	right.add_child(UIKit.option_row(["Off", "On"], int(Settings.sound_on), func(i: int) -> void: Settings.set_sound(i == 1)))
	UIKit.centered(col, "Choose Low graphics if the game doesn't run smoothly", 22, UIKit.MUTED)
	col.add_child(HSeparator.new())
	var done := UIKit.primary_button("Done")
	done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UIKit.on_press(done, func() -> void: closed.emit())
	col.add_child(done)


func _set_volcano(activity: int) -> void:
	Settings.set_volcano(activity)
	_hint.text = HINTS[activity]
