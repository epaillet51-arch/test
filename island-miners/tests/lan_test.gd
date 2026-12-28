extends SceneTree
## One device in the LAN test. tests/run_lan_test.sh starts several of these.
##   ann  creates a 4-player game and starts it once two others are in
##   bob  finds it in the list, builds a mine and drives
##   cas  joins by address and drops out during the match
##   dora tries to join after the start and must be refused

const TIMEOUT := 60.0

var role := OS.get_environment("LAN_ROLE")
var dir := OS.get_environment("LAN_DIR")
var main: Node
var failures := 0


func _initialize() -> void:
	create_timer(TIMEOUT).timeout.connect(func() -> void:
		check(false, "finished in time")
		quit(1))
	await process_frame
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(0.5)
	Settings.player_name = role
	await call(role)
	print("%s: %s" % [role, "FAILED" if failures else "ok"])
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("%s FAIL: %s" % [role, what])


func wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func until(condition: Callable, what: String, seconds := 15.0) -> void:
	var left := seconds
	while not condition.call():
		await process_frame
		left -= root.get_process_delta_time()
		if left < 0.0:
			check(false, what)
			return


func press(where: Node, text: String) -> void:
	for b: Button in where.find_children("*", "Button", true, false):
		if b.text.begins_with(text) and b.is_visible_in_tree() and not b.disabled:
			b.pressed.emit()
			return
	check(false, "button '%s'" % text)


func mark(what: String) -> void:
	FileAccess.open(dir.path_join(what), FileAccess.WRITE).store_string("x")


func marked(what: String) -> bool:
	return FileAccess.file_exists(dir.path_join(what))


## Everything all devices must agree on.
func summary() -> Array:
	var out := []
	for isl: Island in main.game.world.islands:
		var row := [isl.display_name, isl.level, isl.faction.name if isl.faction else ""]
		for b in isl.buildings:
			row.append("%s %d %d" % [b.type, roundi(b.position.x), roundi(b.position.z)])
		out.append(row)
	return out


func truck_positions() -> Array:
	return main.game.vehicles.map(func(v: Vehicle) -> Array: return [v.position.x, v.position.z])


func ann() -> void:
	press(main.start_screen, "Create LAN")
	press(main.lobby, "4")
	check(main.lan.capacity == 4, "creator chooses the number of players")
	press(main.lobby, "High")
	check(main.lan.volcano_activity == 3, "creator sets the volcano")
	mark("created")
	await until(func() -> bool: return main.lan.names.size() == 3, "two others join")
	await wait(0.5)
	press(main.lobby, "Start")
	var g: Game = main.game
	check(g.factions.size() == 4 and g.factions[1].is_human and not g.factions[3].is_human, "open spot filled with an AI")
	await until(func() -> bool: return not g.is_waiting, "everyone loaded")
	mark("started")
	await until(func() -> bool: return g.factions.all(func(f: Faction) -> bool: return f.is_human == (f.name in ["ann", "bob"])), "AI takes over from the one who left", 25.0)
	await until(func() -> bool: return g.factions[3].island_count > 0 and g.factions[1].island_count > 0, "AI and guest both claimed", 25.0)
	await until(func() -> bool: return marked("bob_drove"), "guest drove", 25.0)
	# Bomb the guest off their first island.
	var gun_isl: Island = g.world.islands[0]
	g.factions[0].resources = 1000.0
	var rng := RandomNumberGenerator.new()
	check(g.try_build(&"artillery", g.factions[0], g.find_site(gun_isl, rng)), "artillery built")
	var victim: Island = g.buildings.values().filter(func(b: Building) -> bool: return b.faction == g.factions[1])[0].island
	for b in victim.buildings.duplicate():
		g.fire(gun_isl.buildings[-1], b)
		g.set_health(b, 40.0)
		g.set_health(b, 0.0)
	check(victim.faction == null, "bombed island is neutral")
	g.erupt(g.buildings.values()[0])
	await wait(0.5)
	g.eliminate(g.factions[1])
	# Freeze the match and compare what both screens show.
	for i in g.factions.size():
		g.vehicles[i].throttle = 0.0
		g.vehicles[i].speed = 0.0
	g.set_process(false)
	await wait(1.5)
	var f := FileAccess.open(dir.path_join("state.tmp"), FileAccess.WRITE)
	f.store_string(JSON.stringify([summary(), truck_positions()]))
	f.close()
	DirAccess.rename_absolute(dir.path_join("state.tmp"), dir.path_join("state"))
	await until(func() -> bool: return marked("compared"), "guest compared")
	main.pause()
	check(not paused, "the menu does not stop a LAN match")
	press(main._dialog, "Leave")


func bob() -> void:
	await until(func() -> bool: return marked("created"), "game created")
	press(main.start_screen, "Join LAN")
	await until(func() -> bool: return not main.lan.games.is_empty(), "game shows up in the list")
	check(main.lan.games.size() == 1, "listed once")
	await wait(0.3)
	press(main.lobby, "ann's game")
	await until(func() -> bool: return main.hud != null, "match starts")
	mark("bob_in")
	var g: Game = main.game
	check(g.is_replica and g.player.name == role, "guest steers own truck")
	await until(func() -> bool: return not g.is_waiting, "match runs")
	main.hud.stick = Vector2(0, 1)
	await until(func() -> bool: return g.build_problem(&"mine", g.player, g.build_spot(g.player)) == "", "reaches a building place")
	main.hud._build(&"mine")
	await until(func() -> bool: return g.player.island_count == 1, "host confirms the mine")
	check(g.player.resources < 100.0 or g.player.income > 0.0, "paid")
	await wait(4.0)
	main.hud.stick = Vector2.ZERO
	var shots := []
	g.fired.connect(func(_a: Building, _b: Building) -> void: shots.append(1))
	check(g.volcano_activity == 3, "volcano setting reached the guest")
	var eruptions := []
	g.erupted.connect(func(_b: Building) -> void: eruptions.append(1))
	mark("bob_drove")
	await until(func() -> bool: return marked("state"), "host state")
	var host: Array = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("state")))
	check(g.player.is_out and main._dialog != null, "told about being out")
	press(main._dialog, "Keep watching")
	check(main._dialog == null, "can stay to watch")
	check(not eruptions.is_empty(), "sees the eruption")
	check(not shots.is_empty(), "sees the shelling")
	# Same detour through JSON, which turns whole numbers into floats.
	var here: Array = JSON.parse_string(JSON.stringify(summary()))
	for i in here.size():
		check(host[0][i] == here[i], "same island on both devices: %s / %s" % [host[0][i], here[i]])
	var mine := truck_positions()
	for i in mine.size():
		var d := Vector2(mine[i][0], mine[i][1]).distance_to(Vector2(host[1][i][0], host[1][i][1]))
		print("  truck %d differs %.2f m" % [i, d])
		check(d < 2.5, "truck %d in the same place" % i)
	mark("compared")
	await until(func() -> bool: return main._dialog != null, "notices the host leaving")
	press(main._dialog, "Main menu")
	check(main.start_screen != null, "back at the start screen")


func cas() -> void:
	await until(func() -> bool: return marked("created"), "game created")
	await wait(1.0)
	press(main.start_screen, "Join LAN")
	main.lobby._address.text = "127.0.0.1"
	press(main.lobby, "Connect")
	await until(func() -> bool: return main.hud != null, "match starts")
	await until(func() -> bool: return marked("started"), "started")
	await wait(3.0)
	# Leaves like someone who picks "Leave game".
	main.pause()
	press(main._dialog, "Leave")
	await wait(0.5)


func dora() -> void:
	await until(func() -> bool: return marked("started"), "started", 40.0)
	press(main.start_screen, "Join LAN")
	main.lobby._address.text = "127.0.0.1"
	press(main.lobby, "Connect")
	await until(func() -> bool: return "already started" in main.lobby._status.text, "told that the game has started")
	check(main.hud == null, "stays out")
