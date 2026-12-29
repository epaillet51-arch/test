class_name Settings
## Small preferences that survive a restart.

const PATH := "user://settings.cfg"
const MAX_NAME := 14

static var player_name := "Player"
static var last_address := ""
static var sound_on := true
## Index into Volcano.ACTIVITY_NAMES.
static var volcano_activity := 2
## Off for older phones: simpler ground, no smoothed edges, lower resolution.
static var high_graphics := true


static func load_all() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		player_name = clean_name(str(c.get_value("player", "name", player_name)))
		last_address = str(c.get_value("lan", "address", ""))
		volcano_activity = clampi(int(c.get_value("game", "volcano", volcano_activity)), 0, Volcano.ACTIVITY_NAMES.size() - 1)
		sound_on = bool(c.get_value("sound", "on", true))
		high_graphics = bool(c.get_value("graphics", "high", true))
	apply_sound()
	apply_graphics()


static func save_all() -> void:
	var c := ConfigFile.new()
	c.set_value("player", "name", player_name)
	c.set_value("lan", "address", last_address)
	c.set_value("game", "volcano", volcano_activity)
	c.set_value("sound", "on", sound_on)
	c.set_value("graphics", "high", high_graphics)
	c.save(PATH)


static func set_sound(on: bool) -> void:
	sound_on = on
	apply_sound()
	save_all()


static func set_volcano(activity: int) -> void:
	volcano_activity = activity
	save_all()


static func set_graphics(high: bool) -> void:
	high_graphics = high
	apply_graphics()
	save_all()


static func apply_graphics() -> void:
	var view := (Engine.get_main_loop() as SceneTree).root
	view.scaling_3d_scale = 1.0 if high_graphics else 0.7
	view.msaa_3d = Viewport.MSAA_2X if high_graphics else Viewport.MSAA_DISABLED
	MeshKit.apply_graphics()


static func apply_sound() -> void:
	AudioServer.set_bus_mute(0, not sound_on)


## Names arrive from other devices too, so keep them short and on one line.
static func clean_name(raw: String) -> String:
	var n := raw.left(64).strip_escapes().strip_edges().left(MAX_NAME)
	return n if n != "" else "Player"
