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
	UIKit.centered(col, "Sound", 28)
	col.add_child(UIKit.option_row(["Off", "On"], int(Settings.sound_on), func(i: int) -> void: Settings.set_sound(i == 1)))
	col.add_child(HSeparator.new())
	var done := UIKit.primary_button("Done")
	done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UIKit.on_press(done, func() -> void: closed.emit())
	col.add_child(done)


func _set_volcano(activity: int) -> void:
	Settings.set_volcano(activity)
	_hint.text = HINTS[activity]
