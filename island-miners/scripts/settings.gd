class_name Settings
## Small preferences that survive a restart.

const PATH := "user://settings.cfg"
const MAX_NAME := 14

static var player_name := "Player"
static var last_address := ""
static var sound_on := true


static func load_all() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		player_name = clean_name(str(c.get_value("player", "name", player_name)))
		last_address = str(c.get_value("lan", "address", ""))
		sound_on = bool(c.get_value("sound", "on", true))
	apply_sound()


static func save_all() -> void:
	var c := ConfigFile.new()
	c.set_value("player", "name", player_name)
	c.set_value("lan", "address", last_address)
	c.set_value("sound", "on", sound_on)
	c.save(PATH)


static func set_sound(on: bool) -> void:
	sound_on = on
	apply_sound()
	save_all()


static func apply_sound() -> void:
	AudioServer.set_bus_mute(0, not sound_on)


## Names arrive from other devices too, so keep them short and on one line.
static func clean_name(raw: String) -> String:
	var n := raw.left(64).strip_escapes().strip_edges().left(MAX_NAME)
	return n if n != "" else "Player"
