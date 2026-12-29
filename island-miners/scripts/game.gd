class_name Game
extends Node3D
## A single match: world, competitors, economy and the building rules.

signal message(text: String, color: Color)
signal finished
signal fired(gun: Building, target: Building)
signal health_changed(building: Building)
signal erupted(target: Building)
signal eliminated(faction: Faction)
## A building was placed, by anyone.
signal built(type: StringName, faction: Faction, spot: Vector2, facing: float)
## Replica only: the local player wants to build; the host decides.
signal build_requested(type: StringName, spot: Vector2)

const START_RESOURCES := 120.0
const BUILD_AHEAD := 7.0
## Ore per second for someone without a mine who can't afford one, so nobody
## who gets bombed off the map is out for good.
const RELIEF := 2.0
const WARNING_INTERVAL := 12.0
const MAX_STEP := 0.05

var world: World
var factions: Array[Faction] = []
var vehicles: Array[Vehicle] = []
var player: Faction
var is_finished := false
## True on a device that joined someone else's LAN match. It shows what the
## host reports instead of deciding anything itself.
var is_replica := false
## While true nothing moves. A LAN match waits like this until all are loaded.
var is_waiting := false

## Every standing building by its id.
var buildings: Dictionary[int, Building] = {}
## Index into Volcano.ACTIVITY_NAMES.
var volcano_activity := 0

var _ais: Array[AIController] = []
var _next_id := 1
var _shells: Array[Shell] = []
var _warning_left := 0.0
var _eruption_left := INF


## Builds the map and puts every competitor beside its starting island.
## Each roster entry is {"name": String, "human": bool}; `local_index` is the
## competitor steered from this device.
func setup(roster: Array, layout: Dictionary, local_index: int, replica := false) -> void:
	is_replica = replica
	world = World.new()
	add_child(world)
	world.build(layout)
	world.volcano.set_active(volcano_activity > 0)
	_eruption_left = Volcano.next_interval(volcano_activity)
	for i in roster.size():
		var f := Faction.new(i, roster[i].name, roster[i].human, i == local_index)
		f.resources = START_RESOURCES
		factions.append(f)
		var v := Vehicle.new()
		v.setup(f)
		f.vehicle = v
		add_child(v)
		vehicles.append(v)
		var home := world.islands[i]
		v.place(world.landing_spot(home), home.center, world)
		if not f.is_human:
			hand_to_ai(f)
	player = factions[local_index]


## The line-up for playing alone: you and a number of AIs.
static func solo_roster(opponents: int) -> Array:
	var roster := [{"name": Faction.NAMES[0], "human": true}]
	for i in range(1, opponents + 1):
		roster.append({"name": Faction.NAMES[i], "human": false})
	return roster


## An AI drives this truck from now on.
func hand_to_ai(f: Faction) -> void:
	f.is_human = false
	if f.is_out:
		_remove_truck(f)
	elif not is_replica:
		_ais.append(AIController.new(self, f, randi()))


func _process(delta: float) -> void:
	# A long frame is split up so nothing jumps through a building.
	var left := minf(delta, 0.25)
	while left > 0.0:
		var dt := minf(left, MAX_STEP)
		simulate(dt)
		left -= dt


func simulate(dt: float) -> void:
	if is_waiting:
		return
	for ai in _ais:
		ai.step(dt)
	for v in vehicles:
		v.step(dt, world, vehicles)
	for f in factions:
		f.resources += current_income(f) * dt
		f.total_mined += f.income * dt
	_warning_left -= dt
	_step_shells(dt)
	if not is_replica:
		_step_artillery(dt)
		_step_volcano(dt)
		_check_eliminations()


func current_income(f: Faction) -> float:
	if not f.is_out and f.count_of(BuildingTypes.MINE) == 0 and f.resources < cost_for(BuildingTypes.MINE, f):
		return f.income + RELIEF
	return f.income


## Rival buildings that a gun of this faction could hit from this island.
func targets_from(isl: Island, f: Faction) -> Array[Building]:
	var out: Array[Building] = []
	for other in isl.neighbours:
		if other.faction != f:
			out.append_array(other.buildings)
	return out


func _step_artillery(dt: float) -> void:
	for gun: Building in buildings.values():
		if gun.type != BuildingTypes.ARTILLERY:
			continue
		gun.reload_left -= dt
		if gun.reload_left > 0.0:
			continue
		var target := _pick_target(gun)
		if target:
			gun.reload_left = float(BuildingTypes.DATA[gun.type].reload)
			fire(gun, target)


## Losing your last island is only final once a rival owns more than a third of
## them. Before that you may come back.
func _check_eliminations() -> void:
	if not factions.any(func(f: Faction) -> bool: return f.island_count * 3 > world.islands.size()):
		return
	for f in factions:
		if f.has_settled and f.island_count == 0 and not f.is_out:
			eliminate(f)


func eliminate(f: Faction) -> void:
	f.is_out = true
	# People may keep driving around to watch.
	if not f.is_human:
		_remove_truck(f)
	message.emit("%s %s out of the game" % [f.name, "are" if f.name == Faction.NAMES[0] else "is"], f.color)
	eliminated.emit(f)


func _remove_truck(f: Faction) -> void:
	vehicles.erase(f.vehicle)
	f.vehicle.retire()


func _step_volcano(dt: float) -> void:
	_eruption_left -= dt
	if _eruption_left <= 0.0:
		_eruption_left = Volcano.next_interval(volcano_activity)
		if not buildings.is_empty():
			erupt(buildings.values().pick_random())


## Throws a fireball that destroys the target. On a replica it is only for show.
func erupt(target: Building) -> void:
	var from := world.volcano.crater_position()
	Explosion.spawn(self, from + Vector3(0, 8, 0), 5.0)
	Sound.play(&"eruption", -4.0)
	_launch(from, target, INF, true)
	erupted.emit(target)
	var whose := "your" if target.faction == player else "%s's" % target.faction.name
	message.emit("Volcano! Fireball heading for %s %s" % [whose, BuildingTypes.display_name(target.type).to_lower()], Color("ff7a1c"))


func _launch(from: Vector3, target: Building, damage: float, fireball := false) -> void:
	var s := Shell.new()
	s.setup(from, target.position + Vector3(0, 1.5, 0), target.id, damage, fireball)
	add_child(s)
	_shells.append(s)


## Other guns first, then whatever is closest.
func _pick_target(gun: Building) -> Building:
	var best: Building = null
	var best_score := INF
	for b in targets_from(gun.island, gun.faction):
		var score := b.ground_pos().distance_to(gun.ground_pos())
		if b.type != BuildingTypes.ARTILLERY:
			score += 1000.0
		if score < best_score:
			best_score = score
			best = b
	return best


## Launches a shell. On a replica it is only for show.
func fire(gun: Building, target: Building) -> void:
	gun.aim_at(target.ground_pos())
	Sound.play_at(gun, &"cannon", 2.0)
	_launch(gun.position + Vector3(0, 5, 0), target, float(BuildingTypes.DATA[gun.type].damage))
	fired.emit(gun, target)
	if target.faction == player and _warning_left <= 0.0:
		_warning_left = WARNING_INTERVAL
		message.emit("%s is shelling %s" % [gun.faction.name, target.island.display_name], gun.faction.color)


func _step_shells(dt: float) -> void:
	for s: Shell in _shells.duplicate():
		if not s.step(dt):
			continue
		_shells.erase(s)
		Explosion.spawn(self, s.position, 3.0 if s.is_fireball else 1.0)
		s.queue_free()
		var target: Building = buildings.get(s.target_id)
		if target and not is_replica:
			set_health(target, maxf(target.health - s.damage, 0.0))


## At zero the building is destroyed; an island without buildings is neutral.
func set_health(b: Building, value: float) -> void:
	# One hit that destroys a whole building leaves a bigger hole.
	var hole := 9.0 if b.health == Building.MAX_HEALTH else 7.0
	b.set_health(value)
	health_changed.emit(b)
	var marks := b.island.wear()
	if value > 0.0:
		marks.crater(b.ground_pos() + Vector2.from_angle(randf() * TAU) * randf_range(4.0, 6.5), randf_range(2.8, 3.8), 0.6)
		marks.upload()
		return
	marks.crater(b.ground_pos(), hole)
	marks.upload()
	var f := b.faction
	var isl := b.island
	buildings.erase(b.id)
	isl.buildings.erase(b)
	f.building_counts[b.type] = f.count_of(b.type) - 1
	Explosion.spawn(self, b.position + Vector3(0, 2, 0), 2.2)
	b.queue_free()
	if isl.buildings.is_empty():
		isl.make_neutral()
		message.emit("%s is neutral again" % isl.display_name, UIKit.TEXT)
	elif f == player:
		message.emit("%s lost on %s" % [BuildingTypes.display_name(b.type), isl.display_name], UIKit.TEXT)
	refresh_income(f)


func cost_for(type: StringName, f: Faction) -> float:
	return BuildingTypes.cost(type, f.count_of(type))


## Where the player's next building would go: just ahead of the truck.
func build_spot(f: Faction) -> Vector2:
	return f.vehicle.ground_pos() + f.vehicle.forward() * BUILD_AHEAD


## Why this place is unsuitable, or "" if it is fine. Ignores the price.
func site_problem(type: StringName, f: Faction, p: Vector2) -> String:
	if f.is_out:
		return "You are out"
	var isl := world.island_at(p)
	if isl == null:
		return "Go to an island" if world.volcano.height_at(p) < 0.0 else "Not on a volcano"
	if isl.faction != null and isl.faction != f:
		return "Owned by %s" % isl.faction.name
	if not isl.has_free_slot(type):
		return "Island is full"
	var data := BuildingTypes.DATA[type]
	if data.has("max_per_island") and isl.count_of(type) >= data.max_per_island:
		return "Island limit reached"
	return _ground_problem(isl, p)


## Why this faction cannot build here right now, or "" if it can.
func build_problem(type: StringName, f: Faction, p: Vector2) -> String:
	var problem := site_problem(type, f, p)
	if problem == "" and f.resources < cost_for(type, f):
		return "Need more ore"
	return problem


func try_build(type: StringName, f: Faction, p: Vector2) -> bool:
	if build_problem(type, f, p) != "":
		return false
	f.resources -= cost_for(type, f)
	# Turn the front towards the truck that built it.
	var d := f.vehicle.ground_pos() - p
	place_building(type, f, p, atan2(d.x, d.y))
	return true


## The build button. The host of a LAN match has the last word.
func player_build(type: StringName, p: Vector2) -> void:
	if is_replica:
		build_requested.emit(type, p)
	else:
		try_build(type, player, p)


## Puts the building in the world without checking rules or taking payment.
func place_building(type: StringName, f: Faction, p: Vector2, facing: float) -> void:
	var isl := world.island_at(p)
	if isl == null:
		# Terrain can differ by a hair between devices, right at the shore.
		isl = world.island_near(p, 100.0)
	var b := Building.new()
	b.setup(type, f, isl)
	b.id = _next_id
	_next_id += 1
	buildings[b.id] = b
	b.position = Vector3(p.x, world.height_at(p), p.y)
	b.rotation.y = facing
	add_child(b)
	Sound.play_at(b, &"build", 2.0)
	isl.clear_props(p, Building.RADIUS + 1.6)
	isl.buildings.append(b)
	isl.wear_in(b, world)
	f.building_counts[type] = f.count_of(type) + 1
	if isl.faction == null:
		isl.claim(f)
		Sound.play(&"claim" if f.is_player else &"rival_claim", -6.0 if f.is_player else -14.0)
		message.emit("%s claimed %s" % [f.name, isl.display_name], f.color)
	refresh_income(f)
	built.emit(type, f, p, facing)
	_check_finished()


## A random valid building place on the island, or Vector2.INF if none is found.
func find_site(isl: Island, rng: RandomNumberGenerator) -> Vector2:
	for attempt in 60:
		var p := isl.center + Vector2.from_angle(rng.randf() * TAU) * isl.radius * sqrt(rng.randf())
		if world.island_at(p) == isl and _ground_problem(isl, p) == "":
			return p
	return Vector2.INF


func refresh_income(f: Faction) -> void:
	f.income = 0.0
	var boost := 1.0
	for isl in world.islands:
		if isl.faction == f:
			f.income += isl.output()
			for b in isl.buildings:
				boost += float(BuildingTypes.DATA[b.type].get("speed_boost", 0.0))
	f.vehicle.speed_boost = minf(boost, 1.6)


## Best first: most islands, then most ore mined.
func ranking() -> Array[Faction]:
	var list := factions.duplicate()
	list.sort_custom(func(a: Faction, b: Faction) -> bool:
		if a.island_count != b.island_count:
			return a.island_count > b.island_count
		return a.total_mined > b.total_mined)
	return list


func _ground_problem(isl: Island, p: Vector2) -> String:
	if world.height_at(p) < 0.8:
		return "Too close to water"
	if world.normal_at(p, 2.0).y < Island.STEEP:
		return "Too steep"
	for b in isl.buildings:
		if p.distance_to(Vector2(b.position.x, b.position.z)) < Building.RADIUS * 2.0 + 1.0:
			return "No space here"
	return ""


## Won by whoever owns every island at the same time.
func _check_finished() -> void:
	if is_finished:
		return
	for f in factions:
		if f.island_count == world.islands.size():
			is_finished = true
			finished.emit()
			return
