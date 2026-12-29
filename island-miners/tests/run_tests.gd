extends SceneTree
## Rule and AI tests. Run from the project folder:
##   godot --headless --script tests/run_tests.gd

var _failures := 0


func _initialize() -> void:
	# Nodes only count as inside the tree once the first frame has started.
	await process_frame
	_test_costs()
	_test_worlds()
	_test_vehicle_is_amphibious()
	_test_build_rules()
	_test_income_follows_ore_level()
	_test_same_layout_same_world()
	_test_replica_leaves_decisions_to_host()
	_test_names()
	_test_artillery()
	_test_relief()
	_test_volcano()
	_test_winning_and_losing()
	_test_wear()
	_test_ai_matches()
	print("FAILED: %d" % _failures if _failures else "All tests passed")
	quit(1 if _failures else 0)


func check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("  FAIL: ", what)


func new_game(opponents: int, s: int) -> Game:
	var g := Game.new()
	g.set_process(false)
	root.add_child(g)
	seed(s)
	g.setup(Game.solo_roster(opponents), World.make_layout(s, opponents + 1), 0)
	return g


func site(g: Game, isl: Island) -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	return g.find_site(isl, rng)


func _test_costs() -> void:
	print("costs")
	check(BuildingTypes.cost(&"mine", 0) == 50.0, "first mine costs 50")
	check(BuildingTypes.cost(&"mine", 3) > BuildingTypes.cost(&"mine", 2), "price rises")
	check(Game.START_RESOURCES >= BuildingTypes.cost(&"mine", 0), "first mine is affordable")
	for t in BuildingTypes.ORDER:
		if t != &"mine":
			check(BuildingTypes.cost(t, 0) > Game.START_RESOURCES, "%s can't use up the start money before a mine exists" % t)


func _test_worlds() -> void:
	print("worlds")
	var kinds := {}
	for opponents in 6:
		for s in 4:
			var g := new_game(opponents, 100 + s)
			var w := g.world
			check(w.islands.size() == World.island_total(opponents + 1), "island count")
			var levels := {}
			for i in w.islands.size():
				var isl := w.islands[i]
				check(isl.center.length() > isl.radius + w.volcano.radius + 20.0, "water around the volcano")
				levels[isl.level] = true
				kinds[isl.kind] = true
				if i < w.start_count:
					check(isl.kind == Island.Kind.HILLS, "fair starting islands")
				check(not isl.neighbours.is_empty() and not isl.neighbours.has(isl), "has neighbours")
				check(isl.neighbours.all(func(o: Island) -> bool: return o.neighbours.has(isl)), "neighbours are mutual")
				check(isl.level >= 1 and isl.level <= 5, "level in range")
				check(site(g, isl) != Vector2.INF, "%s has building room (seed %d)" % [isl.display_name, s])
				for j in i:
					var o := w.islands[j]
					check(isl.center.distance_to(o.center) > isl.radius + o.radius + 10.0, "water between islands")
			check(levels.size() >= 2, "ore levels differ")
			g.free()
	check(kinds.size() == Island.Kind.size(), "every kind of island occurs")
	var g := new_game(2, 130)
	for isl in g.world.islands:
		var fits := 0
		while fits < isl.slots + 3 and site(g, isl) != Vector2.INF:
			g.place_building(&"mine", g.player, site(g, isl), 0.0)
			fits += 1
		check(fits == isl.slots + 3, "%s has room for all its buildings and guns" % isl.display_name)
	g.free()


func _test_vehicle_is_amphibious() -> void:
	print("vehicle")
	var g := new_game(1, 5)
	var v := g.player.vehicle
	var target := g.world.islands[1]
	v.place(g.world.islands[0].center, target.center, g.world)
	check(not v.afloat, "starts on land")
	v.throttle = 1.0
	var swam := false
	var landed := false
	for i in 4000:
		var to := target.center - v.ground_pos()
		v.steer = clampf(-wrapf(atan2(-to.x, -to.y) - v.yaw, -PI, PI) * 2.0, -1, 1)
		v.step(0.03, g.world, g.vehicles)
		swam = swam or v.afloat
		if v.afloat:
			check(absf(v.position.y - Vehicle.FLOAT_HEIGHT) < 0.2, "floats at the surface")
		if g.world.island_at(v.ground_pos()) == target:
			landed = true
			break
	check(swam, "crossed water")
	check(landed, "drove from island to island")
	g.free()


func _test_build_rules() -> void:
	print("build rules")
	var g := new_game(1, 11)
	var me := g.player
	var rival := g.factions[1]
	var isl := g.world.islands[0]
	var p := site(g, isl)
	check(not g.try_build(&"mine", me, Vector2(g.world.bounds + 60, 0)), "no building at sea")
	check(isl.faction == null, "island starts unclaimed")
	check(g.try_build(&"mine", me, p), "mine built")
	check(isl.faction == me and me.island_count == 1, "building claims the island")
	check(is_equal_approx(me.resources, 70.0), "price paid")
	check(not g.try_build(&"mine", me, p), "no overlap")
	check(not g.try_build(&"mine", rival, site(g, isl)), "rival can't build on my island")
	me.resources = 10.0
	check(not g.try_build(&"mine", me, site(g, isl)), "needs money")
	me.resources = 1e6
	check(g.try_build(&"refinery", me, site(g, isl)), "refinery built")
	check(g.site_problem(&"refinery", me, site(g, isl)) == "Island limit reached", "one refinery per island")
	while isl.has_free_slot(&"mine"):
		var s := site(g, isl)
		check(s != Vector2.INF, "room for every slot")
		if s == Vector2.INF or not g.try_build(&"mine", me, s):
			break
	check(not isl.has_free_slot(&"mine"), "island fills up")
	check(g.try_build(&"artillery", me, site(g, isl)), "a full island still takes a gun")
	g.free()


func _test_income_follows_ore_level() -> void:
	print("income")
	var g := new_game(3, 21)
	var me := g.player
	me.resources = 1e6
	var expected := 0.0
	for isl in g.world.islands:
		check(g.try_build(&"mine", me, site(g, isl)), "mine on %s" % isl.display_name)
		expected += isl.level * 0.5
		check(is_equal_approx(me.income, expected), "income grows with ore level")
	check(g.is_finished, "owning every island wins")
	var before := me.resources
	g.simulate(1.0)
	check(is_equal_approx(me.resources - before, expected), "income is paid per second")
	var rich := g.world.islands[0]
	g.try_build(&"refinery", me, site(g, rich))
	check(is_equal_approx(me.income, expected + rich.level * 0.25), "refinery adds 50% on its island")
	g.free()


func _test_ai_matches() -> void:
	print("AI matches")
	for opponents: int in [1, 2]:
		for s in 2:
			var g := new_game(opponents, 300 + s)
			g.hand_to_ai(g.player)
			# Low, medium and high activity.
			g.volcano_activity = s + 1
			g._eruption_left = 10.0
			var fireballs := [0]
			g.erupted.connect(func(_b: Building) -> void: fireballs[0] += 1)
			var t := 0.0
			var lost := [0]
			g.health_changed.connect(func(b: Building) -> void: lost[0] += int(b.health <= 0.0))
			while not g.is_finished and t < 3600.0:
				g.simulate(0.05)
				t += 0.05
			check(g.is_finished, "match with %d opponents finishes" % opponents)
			for f in g.factions:
				check(f.count_of(&"mine") >= 0, "counts stay valid")
				check(f.island_count in [0, g.world.islands.size()], "one owner for all islands")
				check(f.resources >= 0.0, "no debt")
			print("  %d opponents, seed %d: %.0f s, %d fireballs, %d buildings lost, islands %s" % [opponents, s, t, fireballs[0], lost[0], g.factions.map(func(f: Faction) -> int: return f.island_count)])
			g.free()


func _test_same_layout_same_world() -> void:
	print("same layout, same world")
	var layout := World.make_layout(77, 3)
	# What a joining device gets is the layout after a trip over the network.
	var copy: Dictionary = bytes_to_var(var_to_bytes(layout))
	var a := World.new()
	var b := World.new()
	a.build(layout)
	b.build(copy)
	for i in 400:
		var p := Vector2.from_angle(i * 0.7) * i * 0.6
		check(is_equal_approx(a.height_at(p), b.height_at(p)), "equal terrain")
	a.free()
	b.free()


func _test_replica_leaves_decisions_to_host() -> void:
	print("replica")
	var layout := World.make_layout(5, 2)
	var g := Game.new()
	g.set_process(false)
	root.add_child(g)
	g.setup([{"name": "Ann", "human": true}, {"name": "Bob", "human": true}], layout, 1, true)
	check(g.player.name == "Bob" and g.player.is_player and not g.factions[0].is_player, "local player")
	var asked := []
	g.build_requested.connect(func(t: StringName, p: Vector2) -> void: asked.append([t, p]))
	var p := site(g, g.world.islands[1])
	g.player_build(&"mine", p)
	check(asked.size() == 1 and g.world.islands[1].faction == null, "asks instead of building")
	g.place_building(&"mine", g.player, p, 0.0)
	check(g.world.islands[1].faction == g.player and g.player.income == 1.0, "shows what the host decided")
	g.player.vehicle.set_net_target(Vector2(50, 60), 1.0, 0.0)
	for i in 100:
		g.simulate(0.05)
	check(g.player.vehicle.ground_pos().distance_to(Vector2(50, 60)) < 1.0, "follows the host's position")
	g.free()


func _test_names() -> void:
	print("names")
	check(Settings.clean_name("  ") == "Player", "empty name")
	check(Settings.clean_name("a\nb").find("\n") < 0, "no line breaks")
	check(Settings.clean_name("x".repeat(100)).length() == Settings.MAX_NAME, "length limit")


func _test_artillery() -> void:
	print("artillery")
	var g := new_game(1, 31)
	var me := g.player
	var rival := g.factions[1]
	for v in g.vehicles:
		v.place(Vector2(g.world.bounds, 0), Vector2.ZERO, g.world)
	g._ais.clear()
	me.resources = 1e6
	rival.resources = 1e6
	# A neighbour of the first island, and the closest one that is not.
	var a := g.world.islands[0]
	var others := g.world.islands.slice(1)
	others.sort_custom(func(x: Island, y: Island) -> bool: return x.center.distance_to(a.center) < y.center.distance_to(a.center))
	var near: Island = a.neighbours[0]
	var far: Island = others.filter(func(i: Island) -> bool: return not a.neighbours.has(i))[0]
	g.try_build(&"mine", me, site(g, a))
	g.try_build(&"mine", rival, site(g, near))
	g.try_build(&"workshop", rival, site(g, near))
	g.try_build(&"mine", rival, site(g, far))
	for i in 400:
		g.simulate(0.05)
	check(near.buildings.size() == 2, "peace without artillery")
	check(g.try_build(&"artillery", me, site(g, a)), "artillery built")
	check(rival.vehicle.speed_boost > 1.0, "workshop works")
	var neutral_after := 0.0
	while near.faction != null and neutral_after < 200.0:
		g.simulate(0.05)
		neutral_after += 0.05
	check(neutral_after > 35.0 and neutral_after < 60.0, "two buildings fall in about 45 s (%.0f s)" % neutral_after)
	check(near.faction == null and near.buildings.is_empty(), "island is neutral again")
	check(rival.island_count == 1 and rival.count_of(&"mine") == 1 and rival.count_of(&"workshop") == 0, "loser's counts are right")
	check(is_equal_approx(rival.income, far.level * 0.5), "loser's income drops")
	check(rival.vehicle.speed_boost == 1.0, "workshop bonus is gone")
	check(far.buildings.size() == 1 and far.buildings[0].health == Building.MAX_HEALTH, "only neighbours can be hit")
	check(a.buildings.all(func(b: Building) -> bool: return b.health == Building.MAX_HEALTH), "never hits its owner")
	check(g.try_build(&"mine", me, site(g, near)) and near.faction == me, "neutral island can be claimed again")
	g.free()


func _test_relief() -> void:
	print("relief")
	var g := new_game(0, 3)
	var me := g.player
	check(g.current_income(me) == 0.0, "none while a mine is affordable")
	me.resources = 0.0
	for i in 1000:
		g.simulate(0.05)
	check(me.resources >= 50.0 and me.resources < 51.0, "just enough for a mine")
	g.free()


func _test_volcano() -> void:
	print("volcano")
	var g := new_game(1, 41)
	var me := g.player
	g._ais.clear()
	for f in g.factions:
		f.resources = 1e6
		f.vehicle.place(Vector2(g.world.bounds, 0), Vector2.ZERO, g.world)
	check(g.world.height_at(Vector2(25, 0)) > 40.0, "a tall mountain in the middle")
	check(not g.try_build(&"mine", me, Vector2(70, 0)), "nobody builds on it")
	for i in 3:
		g.try_build(&"mine", g.factions[i % 2], site(g, g.world.islands[i]))
	for i in 4000:
		g.simulate(0.05)
	check(g.buildings.size() == 3, "activity off: nothing happens")
	g.volcano_activity = 3
	g._eruption_left = 5.0
	var hits: Array[float] = []
	# In an array, because a lambda gets a copy of a plain number.
	var t := [0.0]
	g.erupted.connect(func(_b: Building) -> void: hits.append(t[0]))
	while not g.buildings.is_empty() and t[0] < 300.0:
		g.simulate(0.05)
		t[0] += 0.05
	check(g.buildings.is_empty() and me.island_count == 0, "fireballs destroy buildings and free islands")
	check(hits.size() >= 3 and hits.size() <= 6, "one hit is enough (%d fireballs)" % hits.size())
	check(not is_equal_approx(hits[1] - hits[0], hits[2] - hits[1]), "random times")
	for activity in 4:
		for i in 50:
			var wait := Volcano.next_interval(activity)
			check(wait > 5.0 and (activity > 0 or wait == INF), "waiting time")
	# Trucks are led around the mountain.
	var from := Vector2(-300, 5)
	check(g.world.waypoint(from, Vector2(300, 0)).length() > g.world.volcano.radius, "detour")
	check(g.world.waypoint(from, Vector2(-300, 300)) == Vector2(-300, 300), "no needless detour")
	g.free()


func _test_winning_and_losing() -> void:
	print("winning and losing")
	var g := new_game(1, 51)
	g._ais.clear()
	var me := g.player
	var rival := g.factions[1]
	me.resources = 1e6
	rival.resources = 1e6
	var all := g.world.islands
	var out := []
	g.eliminated.connect(func(f: Faction) -> void: out.append(f))
	for i in all.size():
		g.try_build(&"mine", rival if i == 1 else me, site(g, all[i]))
	check(not g.is_finished, "all claimed, but not by one player")
	g.simulate(0.05)
	check(out.is_empty(), "nobody is out while they own an island")
	g.set_health(all[1].buildings[0], 0.0)
	g.simulate(0.05)
	check(out == [rival] and rival.is_out, "out without islands against a strong rival")
	check(not g.try_build(&"mine", rival, site(g, all[1])), "out means no more building")
	check(not g.is_finished, "a neutral island still has to be taken")
	g.try_build(&"mine", me, site(g, all[1]))
	check(g.is_finished, "owning every island wins")
	g.free()
	g = new_game(1, 52)
	g._ais.clear()
	g.try_build(&"mine", g.player, site(g, g.world.islands[0]))
	g.set_health(g.buildings.values()[0], 0.0)
	for i in 100:
		g.simulate(0.05)
	check(not g.player.is_out, "early bad luck is not the end")
	g.free()


func _test_wear() -> void:
	print("wear")
	var g := new_game(0, 61)
	var isl := g.world.islands[0]
	g.player.resources = 1e6
	var first := site(g, isl)
	check(not isl.is_worn(first), "untouched ground")
	g.try_build(&"mine", g.player, first)
	check(isl.is_worn(first), "bare ground at a building")
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var second := g.find_site(isl, rng)
	g.try_build(&"refinery", g.player, second)
	var on_path := 0
	for i in 21:
		var p := first.lerp(second, i / 20.0)
		var side := (second - first).orthogonal().normalized()
		for k in range(-5, 6):
			if isl.is_worn(p + side * k):
				on_path += 1
				break
	check(on_path >= 14, "a path joins the buildings (%d of 21)" % on_path)
	var before := g.world.height_at(second)
	g.set_health(isl.buildings[1], 0.0)
	check(isl.is_worn(second), "a crater remains")
	check(g.world.height_at(second) == before and g.site_problem(&"mine", g.player, second) == "", "craters can be built on")
	g.free()
