class_name LobbyScreen
extends CanvasLayer
## Everything before a LAN match: the list of games to join, and the lobby
## where players gather until the creator starts.

signal closed

var _lan: LanSession
var _as_host := false

var _title: Label
var _name: LineEdit
var _status: Label
var _join_part: VBoxContainer
var _game_list: VBoxContainer
var _address: LineEdit
var _lobby_part: VBoxContainer
var _count_row: HBoxContainer
var _count_buttons: Array[Button] = []
var _slots: GridContainer
var _volcano_row: HBoxContainer
var _start: Button


func setup(lan: LanSession, as_host: bool) -> void:
	_lan = lan
	_as_host = as_host


func _ready() -> void:
	var col := UIKit.page(self)
	col.custom_minimum_size.x = 720
	_title = UIKit.centered(col, "", 44, UIKit.ACCENT)

	# Text fields sit at the top so the phone's keyboard doesn't cover them.
	var name_row := HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	name_row.add_theme_constant_override("separation", 12)
	col.add_child(name_row)
	name_row.add_child(UIKit.label("Your name"))
	_name = UIKit.text_field(Settings.player_name, "Your name", Settings.MAX_NAME)
	_name.focus_exited.connect(_save_name)
	_name.text_submitted.connect(func(_t: String) -> void: _name.release_focus())
	name_row.add_child(_name)

	_make_join_part(col)
	_make_lobby_part(col)
	_status = UIKit.centered(col, "", 22, UIKit.MUTED)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	col.add_child(buttons)
	var back := UIKit.button("Back")
	UIKit.on_press(back, _back)
	buttons.add_child(back)
	_start = UIKit.primary_button("Start game")
	UIKit.on_press(_start, func() -> void:
		_save_name()
		_lan.start_match())
	buttons.add_child(_start)

	_lan.lobby_changed.connect(_refresh)
	_lan.games_changed.connect(_refresh_games)
	if _as_host:
		if _lan.create(Settings.player_name):
			_refresh()
		else:
			_show_parts(false)
			_join_part.visible = false
			_status.text = "Could not create a game. Is one already running on this device?"
	else:
		_search()


func show_problem(reason: String) -> void:
	_search()
	_status.text = reason


func _search() -> void:
	_lan.search()
	_show_parts(false)
	_refresh_games()
	_status.text = "Everyone must be on the same Wi-Fi network"


func _back() -> void:
	# From someone's lobby back to the list, otherwise back to the start screen.
	if not _as_host and _lan.state != LanSession.State.SEARCHING:
		_search()
	else:
		_save_name()
		closed.emit()


func _save_name() -> void:
	var n := Settings.clean_name(_name.text)
	_name.text = n
	if n == Settings.player_name:
		return
	Settings.player_name = n
	Settings.save_all()
	if _lan.is_host and _lan.state == LanSession.State.LOBBY:
		_lan.rename_host(n)


func _join(address: String) -> void:
	_save_name()
	if not address.is_valid_ip_address():
		_status.text = "Type an address such as 192.168.1.20"
		return
	if _lan.join(address):
		_status.text = "Connecting..."
	else:
		show_problem("Could not reach that game")


func _show_parts(in_lobby: bool) -> void:
	_title.text = "LAN game" if in_lobby or _as_host else "Join a LAN game"
	_join_part.visible = not in_lobby
	_lobby_part.visible = in_lobby
	_count_row.visible = _lan.is_host
	_volcano_row.visible = _lan.is_host
	_start.visible = _lan.is_host
	# A guest's name is fixed once they have joined.
	_name.editable = _lan.is_host or not in_lobby


func _refresh_games() -> void:
	for c in _game_list.get_children():
		c.queue_free()
	if _lan.games.is_empty():
		UIKit.centered(_game_list, "Looking for games...", 24, UIKit.MUTED)
	for address in _lan.games:
		var g := _lan.games[address]
		var b := UIKit.button("%s's game  ·  %d of %d players" % [g.name, g.players, g.capacity], 520)
		b.disabled = g.players >= g.capacity
		UIKit.on_press(b, _join.bind(address))
		_game_list.add_child(b)


func _refresh() -> void:
	_show_parts(true)
	for i in _count_buttons.size():
		var count := i + LanSession.MIN_PLAYERS
		_count_buttons[i].disabled = count < _lan.names.size()
		_count_buttons[i].set_pressed_no_signal(count == _lan.capacity)
	for c in _slots.get_children():
		c.queue_free()
	for i in _lan.capacity:
		var taken := i < _lan.names.size()
		var text: String = _lan.names[i] if taken else "Open spot (AI)"
		if i == 0:
			text += " (host)"
		var l := UIKit.label("%d.  %s" % [i + 1, text], 24, Faction.COLORS[i].lightened(0.35) if taken else UIKit.MUTED)
		l.custom_minimum_size.x = 320
		_slots.add_child(l)
	if _lan.is_host:
		var addresses := ", ".join(_lan.local_addresses())
		_status.text = "Others choose Join LAN game. Not listed there? Use address %s" % addresses if addresses else "Connect to a Wi-Fi network so others can join"
	else:
		_status.text = "Volcano activity: %s  ·  Waiting for %s to start the game" % [Volcano.ACTIVITY_NAMES[_lan.volcano_activity].to_lower(), _lan.names[0]]


func _make_join_part(col: VBoxContainer) -> void:
	_join_part = VBoxContainer.new()
	_join_part.add_theme_constant_override("separation", 14)
	col.add_child(_join_part)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	_join_part.add_child(row)
	row.add_child(UIKit.label("Or by address"))
	_address = UIKit.text_field(Settings.last_address, "192.168.1.20", 45)
	_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	row.add_child(_address)
	var connect_button := UIKit.button("Connect", 150)
	UIKit.on_press(connect_button, func() -> void:
		Settings.last_address = _address.text.strip_edges()
		Settings.save_all()
		_join(Settings.last_address))
	row.add_child(connect_button)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 180
	_join_part.add_child(scroll)
	_game_list = VBoxContainer.new()
	_game_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_game_list)


func _make_lobby_part(col: VBoxContainer) -> void:
	_lobby_part = VBoxContainer.new()
	_lobby_part.add_theme_constant_override("separation", 14)
	col.add_child(_lobby_part)
	_count_row = HBoxContainer.new()
	_count_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_count_row.add_theme_constant_override("separation", 16)
	_lobby_part.add_child(_count_row)
	_count_row.add_child(UIKit.label("Players"))
	var numbers := UIKit.number_row(LanSession.MIN_PLAYERS, LanSession.MAX_PLAYERS, _lan.capacity, _lan.set_capacity)
	_count_row.add_child(numbers)
	for b in numbers.get_children():
		_count_buttons.append(b)
	_slots = GridContainer.new()
	_slots.columns = 2
	_slots.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_slots.add_theme_constant_override("h_separation", 24)
	_slots.add_theme_constant_override("v_separation", 10)
	_lobby_part.add_child(_slots)
	_volcano_row = HBoxContainer.new()
	_volcano_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_volcano_row.add_theme_constant_override("separation", 16)
	_lobby_part.add_child(_volcano_row)
	_volcano_row.add_child(UIKit.label("Volcano"))
	_volcano_row.add_child(UIKit.option_row(Volcano.ACTIVITY_NAMES, Settings.volcano_activity, func(i: int) -> void:
		Settings.set_volcano(i)
		_lan.set_volcano(i)))
