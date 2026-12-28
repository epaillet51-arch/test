class_name Hud
extends CanvasLayer
## In-game interface and touch input.
##
## Godot's own Buttons only react to the first finger, so nobody could build
## while steering. All touches are therefore dispatched here: buttons first,
## then the floating stick (left half) or the camera (right half).

signal pause_requested
signal camera_dragged(relative: Vector2)

const STICK_RADIUS := 95.0
const STICK_DEAD_ZONE := 0.12
const NO_FINGER := -1

var game: Game
## x = steer (right is positive), y = throttle (forward is positive).
var stick := Vector2.ZERO

var _touchables: Dictionary[Button, Callable] = {}
var _build_buttons: Dictionary[StringName, Button] = {}
var _stick_finger := NO_FINGER
var _stick_origin := Vector2.ZERO
var _camera_finger := NO_FINGER

var _margin: MarginContainer
var _ore: Label
var _income: Label
var _island: Label
var _island_detail: Label
var _toast: Label
var _toast_panel: PanelContainer
var _toast_left := 0.0
var _standings: VBoxContainer
var _stick_view: Control


func setup(g: Game) -> void:
	game = g
	game.message.connect(_show_message)


func _ready() -> void:
	_stick_view = Control.new()
	_stick_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stick_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stick_view.draw.connect(_draw_stick)
	add_child(_stick_view)

	_margin = MarginContainer.new()
	_margin.theme = UIKit.theme()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_margin)
	UIKit.apply_safe_area(_margin)
	get_viewport().size_changed.connect(UIKit.apply_safe_area.bind(_margin))

	_make_resources()
	_make_island_info()
	_make_right_column()
	_make_build_buttons()
	_ignore_mouse(_margin)


func _process(delta: float) -> void:
	var p := game.player
	_ore.text = "%d ore" % int(p.resources)
	_income.text = "+%.1f per second" % game.current_income(p)
	_update_island_info()
	_update_build_buttons()
	_update_standings()
	_toast_left -= delta
	_toast_panel.modulate.a = clampf(_toast_left * 2.0, 0.0, 1.0)
	_stick_view.queue_redraw()


func release_touches() -> void:
	_stick_finger = NO_FINGER
	_camera_finger = NO_FINGER
	stick = Vector2.ZERO


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
	elif event is InputEventScreenDrag:
		if event.index == _stick_finger:
			_move_stick(event.position)
		elif event.index == _camera_finger:
			camera_dragged.emit(event.relative)
	elif event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.keycode - KEY_1
		if n >= 0 and n < BuildingTypes.ORDER.size():
			_build(BuildingTypes.ORDER[n])


func _touch_down(finger: int, pos: Vector2) -> void:
	for b in _touchables:
		if b.is_visible_in_tree() and b.get_global_rect().has_point(pos):
			b.modulate = Color(0.7, 0.7, 0.7)
			create_tween().tween_property(b, "modulate", Color.WHITE, 0.2)
			_touchables[b].call()
			return
	if pos.x < _stick_view.size.x * 0.5:
		if _stick_finger == NO_FINGER:
			_stick_finger = finger
			_stick_origin = pos
	elif _camera_finger == NO_FINGER:
		_camera_finger = finger


func _touch_up(finger: int) -> void:
	if finger == _stick_finger:
		_stick_finger = NO_FINGER
		stick = Vector2.ZERO
	if finger == _camera_finger:
		_camera_finger = NO_FINGER


func _move_stick(pos: Vector2) -> void:
	var v := ((pos - _stick_origin) / STICK_RADIUS).limit_length(1.0)
	stick = Vector2.ZERO if v.length() < STICK_DEAD_ZONE else Vector2(v.x, -v.y)


func _draw_stick() -> void:
	var active := _stick_finger != NO_FINGER
	var rest := Vector2(150 + _margin.get_theme_constant("margin_left"), _stick_view.size.y - 150)
	var c := _stick_origin if active else rest
	_stick_view.draw_circle(c, STICK_RADIUS, Color(1, 1, 1, 0.14))
	_stick_view.draw_arc(c, STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.45), 3.0, true)
	_stick_view.draw_circle(c + Vector2(stick.x, -stick.y) * STICK_RADIUS, 40.0, Color(1, 1, 1, 0.75 if active else 0.4))


func _build(type: StringName) -> void:
	var spot := game.build_spot(game.player)
	var problem := game.build_problem(type, game.player, spot)
	if problem != "":
		Sound.play(&"denied", -8.0)
		_show_message(problem, UIKit.TEXT)
		return
	game.player_build(type, spot)


func _show_message(text: String, color: Color) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color.lightened(0.35))
	_toast_left = 3.0


func _update_island_info() -> void:
	if game.is_waiting:
		_island.text = "Get ready"
		_island_detail.text = "Waiting for all players"
		return
	var p := game.player.vehicle.ground_pos()
	var isl := game.world.island_near(p, 14.0)
	if isl == null and p.length() < game.world.volcano.radius + 14.0:
		_island.text = "Volcano"
		_island_detail.text = "Activity: %s" % Volcano.ACTIVITY_NAMES[game.volcano_activity].to_lower()
		return
	if isl == null:
		_island.text = "Open sea"
		_island_detail.text = "Steer for an island"
		return
	var who := "unclaimed" if isl.faction == null else ("yours" if isl.faction.is_player else isl.faction.name)
	_island.text = "%s (%s)" % [isl.display_name, who]
	_island_detail.text = "Ore level %d of %d  ·  %d of %d built" % [isl.level, Island.MAX_LEVEL, isl.used_slots(), isl.slots]


func _update_build_buttons() -> void:
	var f := game.player
	var spot := game.build_spot(f)
	var isl := game.world.island_at(spot)
	for type in _build_buttons:
		var problem := game.build_problem(type, f, spot)
		var line := problem if problem != "" else _effect(type, isl)
		var b := _build_buttons[type]
		b.text = "%s\n%d ore\n%s" % [BuildingTypes.display_name(type), int(game.cost_for(type, f)), line]
		b.disabled = problem != ""


func _effect(type: StringName, isl: Island) -> String:
	var d := BuildingTypes.DATA[type]
	if d.has("damage"):
		var n := game.targets_from(isl, game.player).size()
		return "%d %s nearby" % [n, "target" if n == 1 else "targets"]
	if d.has("ore_per_level"):
		return "+%.1f per second" % isl.mine_rate()
	if d.has("island_boost"):
		return "+%d%% mine output" % roundi(d.island_boost * 100)
	return "+%d%% truck speed" % roundi(d.speed_boost * 100)


func _update_standings() -> void:
	var rank := game.ranking()
	for i in rank.size():
		var l: Label = _standings.get_child(i)
		var me := " (you)" if rank[i].is_player and rank[i].name != Faction.NAMES[0] else ""
		l.text = "%s%s  %s" % [rank[i].name, me, "out" if rank[i].is_out else str(rank[i].island_count)]
		l.add_theme_color_override("font_color", rank[i].color.lightened(0.35))


func _make_resources() -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size.x = 230
	_margin.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	panel.add_child(col)
	_ore = UIKit.label("", 36, UIKit.ACCENT)
	_income = UIKit.label("", 22, UIKit.MUTED)
	col.add_child(_ore)
	col.add_child(_income)


func _make_island_info() -> void:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_margin.add_child(col)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 400
	col.add_child(panel)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 0)
	panel.add_child(lines)
	_island = UIKit.label("", 26)
	_island_detail = UIKit.label("", 22, UIKit.MUTED)
	_toast = UIKit.label("", 24)
	for l: Label in [_island, _island_detail, _toast]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(_island)
	lines.add_child(_island_detail)
	_toast_panel = PanelContainer.new()
	_toast_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_toast_panel.modulate.a = 0.0
	_toast_panel.add_child(_toast)
	col.add_child(_toast_panel)


func _make_right_column() -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_theme_constant_override("separation", 10)
	_margin.add_child(row)
	var pause := Button.new()
	pause.text = "II"
	pause.custom_minimum_size = Vector2(84, 84)
	pause.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(pause)
	_touchables[pause] = func() -> void:
		Sound.play(&"click", -8.0)
		pause_requested.emit()
	var col := VBoxContainer.new()
	row.add_child(col)
	var map := Minimap.new()
	map.game = game
	map.custom_minimum_size = Vector2(210, 210)
	col.add_child(map)
	var panel := PanelContainer.new()
	col.add_child(panel)
	_standings = VBoxContainer.new()
	_standings.add_theme_constant_override("separation", -2)
	panel.add_child(_standings)
	for f in game.factions:
		_standings.add_child(UIKit.label("", 20))


func _make_build_buttons() -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_theme_constant_override("separation", 12)
	_margin.add_child(row)
	for type in BuildingTypes.ORDER:
		var b := Button.new()
		b.custom_minimum_size = Vector2(196, 124)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 19)
		b.add_theme_color_override("font_disabled_color", UIKit.MUTED)
		row.add_child(b)
		_build_buttons[type] = b
		_touchables[b] = _build.bind(type)


func _ignore_mouse(c: Control) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if c is Button:
		c.focus_mode = Control.FOCUS_NONE
	for child in c.get_children():
		if child is Control:
			_ignore_mouse(child)
