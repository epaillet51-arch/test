extends Node
## Switches between the start screen and a match, and owns camera and lighting.

const CAMERA_DISTANCE := 17.0
const CAMERA_HEIGHT := 9.5

var game: Game
var hud: Hud
var start_screen: StartScreen
var lobby: LobbyScreen
var settings_screen: SettingsScreen
var lan: LanSession

var _camera: Camera3D
var _grass: Grass
var _tracks: Tracks
var _clouds: MeshInstance3D
var _shore: ShoreSounds
var _marker: MeshInstance3D
var _dialog: Dialog
var _last_opponents := 2
var _camera_yaw := 0.0
var _look_offset := 0.0
var _look_idle := 0.0
var _menu_angle := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.load_all()
	lan = LanSession.new()
	lan.name = "Lan"
	lan.match_ready.connect(_start_lan_match)
	lan.ended.connect(_on_lan_ended)
	add_child(lan)
	add_child(Sound.make_loop(&"sea", -20.0))
	_shore = ShoreSounds.new()
	add_child(_shore)
	_make_environment()
	_camera = Camera3D.new()
	_camera.far = 2500.0
	_camera.fov = 62.0
	add_child(_camera)
	_make_marker()
	show_start_screen()


func show_start_screen() -> void:
	lan.close()
	_show_backdrop()
	start_screen = StartScreen.new()
	start_screen.setup(_last_opponents)
	start_screen.start_requested.connect(start_match)
	start_screen.create_requested.connect(_open_lobby.bind(true))
	start_screen.join_requested.connect(_open_lobby.bind(false))
	start_screen.settings_requested.connect(_open_settings)
	add_child(start_screen)


func _open_settings() -> void:
	_last_opponents = start_screen.opponents
	start_screen.queue_free()
	start_screen = null
	settings_screen = SettingsScreen.new()
	settings_screen.closed.connect(show_start_screen)
	add_child(settings_screen)


func _open_lobby(as_host: bool) -> void:
	_last_opponents = start_screen.opponents
	start_screen.queue_free()
	start_screen = null
	lobby = LobbyScreen.new()
	lobby.setup(lan, as_host)
	lobby.closed.connect(show_start_screen)
	add_child(lobby)


## An empty match, seen from above, behind the menus.
func _show_backdrop() -> void:
	if game and hud == null:
		_clear_screens()
		return
	_clear()
	_new_game(Game.solo_roster(0), World.make_layout(randi(), 1), 0, 2)
	game.vehicles[0].visible = false
	game.process_mode = Node.PROCESS_MODE_DISABLED


func start_match(opponents: int) -> void:
	_last_opponents = opponents
	_clear()
	_new_game(Game.solo_roster(opponents), World.make_layout(randi(), opponents + 1), 0, Settings.volcano_activity)
	_begin()


func _start_lan_match(config: Dictionary) -> void:
	_clear()
	_new_game(config.roster, config.layout, config.you, config.volcano, not lan.is_host)
	lan.attach(game)
	_begin()


func _begin() -> void:
	_tracks = Tracks.new()
	_tracks.setup(game.world)
	game.add_child(_tracks)
	_grass = null
	if Settings.high_graphics:
		_grass = Grass.new()
		_grass.setup(game.world)
		game.add_child(_grass)
		game.built.connect(func(_type: StringName, _f: Faction, _spot: Vector2, _facing: float) -> void: _grass.refresh())
		game.health_changed.connect(func(_b: Building) -> void: _grass.refresh())
	hud = Hud.new()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.setup(game)
	hud.pause_requested.connect(pause)
	hud.camera_dragged.connect(_on_camera_dragged)
	add_child(hud)
	game.finished.connect(_on_finished)
	game.eliminated.connect(_on_eliminated)
	_camera_yaw = game.player.vehicle.yaw
	_look_offset = 0.0
	_follow_player(100.0)


func pause() -> void:
	if hud and _dialog == null:
		var in_lan := lan.is_active()
		var rows := []
		if in_lan:
			rows.append(["You are the host: leaving ends the game for everyone" if lan.is_host else "The game goes on for the others", UIKit.MUTED])
		_open_dialog("Menu" if in_lan else "Paused", rows, {&"resume": "Resume", &"menu": "Leave game" if in_lan else "Main menu"}, true)


func _process(delta: float) -> void:
	if hud == null:
		_menu_angle += delta * 0.05
		var r := game.world.bounds * 0.85
		_camera.position = Vector3(cos(_menu_angle) * r, 85, sin(_menu_angle) * r)
		_camera.look_at(Vector3(0, -5, 0))
		_clouds.position = _camera.position
		return
	if get_tree().paused:
		return
	var v := game.player.vehicle
	# A LAN match keeps running behind a dialog, but the truck then stands still.
	var driving := _dialog == null
	v.throttle = clampf(hud.stick.y + _axis(KEY_W, KEY_UP) - _axis(KEY_S, KEY_DOWN), -1, 1) if driving else 0.0
	v.steer = clampf(hud.stick.x + _axis(KEY_D, KEY_RIGHT) - _axis(KEY_A, KEY_LEFT), -1, 1) if driving else 0.0
	# Let the camera swing back behind the truck once you drive on.
	_look_idle += delta
	if _look_idle > 1.2 and absf(v.speed) > 3.0:
		_look_offset = lerp_angle(_look_offset, 0.0, 1.0 - exp(-2.5 * delta))
	_follow_player(delta)
	_update_marker()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_go_back()
		NOTIFICATION_APPLICATION_PAUSED:
			if lan and not lan.is_active():
				pause()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_go_back()


## Android back button / Esc.
func _go_back() -> void:
	if lobby or settings_screen:
		show_start_screen()
	elif _dialog:
		_on_dialog_chosen(_dialog.back_choice)
	elif hud == null:
		get_tree().quit()
	else:
		pause()


func _axis(a: Key, b: Key) -> float:
	return 1.0 if Input.is_key_pressed(a) or Input.is_key_pressed(b) else 0.0


func _new_game(roster: Array, layout: Dictionary, local_index: int, volcano_activity: int, replica := false) -> void:
	game = Game.new()
	game.volcano_activity = volcano_activity
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game)
	game.setup(roster, layout, local_index, replica)


func _clear() -> void:
	get_tree().paused = false
	_marker.visible = false
	_clear_screens()
	for n: Node in [game, hud]:
		if n:
			n.queue_free()
	game = null
	hud = null


func _clear_screens() -> void:
	for n: Node in [start_screen, lobby, settings_screen, _dialog]:
		if n:
			n.queue_free()
	start_screen = null
	lobby = null
	settings_screen = null
	_dialog = null


func _on_eliminated(f: Faction) -> void:
	if not f.is_player:
		return
	Sound.play(&"lose", -4.0)
	if _dialog:
		_dialog.queue_free()
		_dialog = null
	var rows := [["You lost your last island while a rival owns more than a third of them", UIKit.TEXT]]
	if lan.is_active() and lan.is_host:
		rows.append(["You are the host: leaving ends the game for everyone", UIKit.MUTED])
	_open_dialog("You are out", rows, {&"resume": "Keep watching", &"menu": "Leave game" if lan.is_active() else "Main menu"})


func _on_finished() -> void:
	var rows := []
	for f in game.ranking():
		var n := f.island_count
		rows.append(["%s:  %d %s, %d ore mined" % [f.name, n, "island" if n == 1 else "islands", int(f.total_mined)], f.color.lightened(0.35)])
	var won := game.ranking()[0].is_player
	var title := "You win!" if won else "%s owns every island" % game.ranking()[0].name
	if game.factions.size() == 1:
		title = "Every island is yours!"
	Sound.play(&"win" if won else &"lose", -4.0)
	if _dialog:
		_dialog.queue_free()
		_dialog = null
	_open_dialog(title, rows, {&"menu": "Main menu", &"resume": "Keep building"})


## The LAN session is gone: refused, unreachable, or the host left.
func _on_lan_ended(reason: String) -> void:
	if lobby:
		lobby.show_problem(reason)
	elif hud:
		if _dialog:
			_dialog.queue_free()
			_dialog = null
		_open_dialog("Game ended", [[reason, UIKit.TEXT]], {&"menu": "Main menu"})


func _open_dialog(title: String, rows: Array, options: Dictionary, sound_switch := false) -> void:
	hud.release_touches()
	hud.set_process_input(false)
	get_tree().paused = not lan.is_active()
	_dialog = Dialog.new()
	_dialog.setup(title, rows, options, sound_switch)
	_dialog.chosen.connect(_on_dialog_chosen)
	add_child(_dialog)


func _on_dialog_chosen(id: StringName) -> void:
	if id == &"menu":
		show_start_screen()
		return
	_dialog.queue_free()
	_dialog = null
	hud.set_process_input(true)
	get_tree().paused = false


func _on_camera_dragged(relative: Vector2) -> void:
	_look_offset = wrapf(_look_offset - relative.x * 0.006, -PI, PI)
	_look_idle = 0.0


func _follow_player(delta: float) -> void:
	var v := game.player.vehicle
	_camera_yaw = lerp_angle(_camera_yaw, v.yaw, 1.0 - exp(-3.0 * delta))
	var a := _camera_yaw + _look_offset
	var pos := v.position + Vector3(sin(a) * CAMERA_DISTANCE, CAMERA_HEIGHT, cos(a) * CAMERA_DISTANCE)
	pos.y = maxf(pos.y, game.world.height_at(Vector2(pos.x, pos.z)) + 4.0)
	# Smooth only the height: the truck itself already moves smoothly.
	pos.y = lerpf(_camera.position.y, pos.y, 1.0 - exp(-6.0 * delta))
	_camera.position = pos
	_camera.look_at(v.position + Vector3(0, 3.0, 0))
	_clouds.position = _camera.position
	_tracks.follow(game.vehicles, minf(delta, 0.1))
	_shore.follow(v.ground_pos(), game.world, minf(delta, 0.1))
	if _grass:
		# A little ahead, because nobody sees the grass behind the camera.
		_grass.follow(v.ground_pos() - Vector2(sin(a), cos(a)) * 9.0)


## Ring on the ground showing where a mine would go: green if allowed.
func _update_marker() -> void:
	var spot := game.build_spot(game.player)
	_marker.visible = game.world.height_at(spot) > 0.0
	if not _marker.visible:
		return
	_marker.position = Vector3(spot.x, game.world.height_at(spot) + 0.35, spot.y)
	_marker.quaternion = Quaternion(Vector3.UP, game.world.normal_at(spot, 2.0))
	var ok := game.build_problem(BuildingTypes.MINE, game.player, spot) == ""
	(_marker.material_override as StandardMaterial3D).albedo_color = Color(0.3, 1, 0.45, 0.8) if ok else Color(1, 0.3, 0.25, 0.7)


func _make_marker() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = Building.RADIUS - 0.35
	ring.outer_radius = Building.RADIUS
	ring.rings = 32
	ring.ring_segments = 6
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker = MeshInstance3D.new()
	_marker.mesh = ring
	_marker.material_override = m
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_marker)


func _make_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("2f7cc4")
	sky_mat.sky_horizon_color = Color("d3e3e6")
	sky_mat.ground_horizon_color = Color("d3e3e6")
	sky_mat.ground_bottom_color = Color("2b6f8f")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.95
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_light_color = Color("c9dce2")
	env.fog_density = 0.0009
	env.fog_sun_scatter = 0.12
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -35, 0)
	sun.light_color = Color("ffe2b8")
	sun.light_energy = 1.25
	sun.light_specular = 0.5
	# The OpenGL fallback adds light in sRGB space, which comes out brighter.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		sun.light_energy = 0.65
		env.ambient_light_energy = 0.55
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 110.0
	add_child(sun)
	var dome := SphereMesh.new()
	dome.is_hemisphere = true
	dome.radius = 2000.0
	dome.height = 2000.0
	dome.radial_segments = 32
	dome.rings = 12
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/clouds.gdshader")
	mat.set_shader_parameter("clouds_tex", preload("res://textures/clouds.png"))
	mat.set_shader_parameter("to_sun", sun.basis.z)
	# Behind the sea and the smoke, which are see-through as well.
	mat.render_priority = -10
	_clouds = MeshInstance3D.new()
	_clouds.mesh = dome
	_clouds.material_override = mat
	_clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_clouds)
