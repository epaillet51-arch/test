class_name Game
extends Node3D
## A single match: world, competitors, economy and the building rules.

signal message(text: String, color: Color)
signal finished

const START_RESOURCES := 120.0
const BUILD_AHEAD := 7.0
const MAX_STEP := 0.05

var world: World
var factions: Array[Faction] = []
var vehicles: Array[Vehicle] = []
var player: Faction
var is_finished := false

var _ais: Array[AIController] = []


## Builds the map and puts every competitor beside its starting island.
func setup(opponents: int, world_seed: int) -> void:
	world = World.new()
	add_child(world)
	world.generate(world_seed, opponents + 1)
	for i in opponents + 1:
		var f := Faction.new(i)
		f.resources = START_RESOURCES
		factions.append(f)
		var v := Vehicle.new()
		v.setup(f)
		f.vehicle = v
		add_child(v)
		vehicles.append(v)
		var home := world.islands[i]
		v.place(world.landing_spot(home), home.center, world)
		if i > 0:
			_ais.append(AIController.new(self, f, world_seed + i))
	player = factions[0]


## Hands the player's truck to an AI too. Used by the tests.
func automate_player() -> void:
	_ais.append(AIController.new(self, player, 12345))


func _process(delta: float) -> void:
	# A long frame is split up so nothing jumps through a building.
	var left := minf(delta, 0.25)
	while left > 0.0:
		var dt := minf(left, MAX_STEP)
		simulate(dt)
		left -= dt


func simulate(dt: float) -> void:
	for ai in _ais:
		ai.step(dt)
	for v in vehicles:
		v.step(dt, world, vehicles)
	for f in factions:
		f.resources += f.income * dt
		f.total_mined += f.income * dt


func cost_for(type: StringName, f: Faction) -> float:
	return BuildingTypes.cost(type, f.count_of(type))


## Where the player's next building would go: just ahead of the truck.
func build_spot(f: Faction) -> Vector2:
	return f.vehicle.ground_pos() + f.vehicle.forward() * BUILD_AHEAD


## Why this place is unsuitable, or "" if it is fine. Ignores the price.
func site_problem(type: StringName, f: Faction, p: Vector2) -> String:
	var isl := world.island_at(p)
	if isl == null:
		return "Go to an island"
	if isl.faction != null and isl.faction != f:
		return "Owned by %s" % isl.faction.name
	if not isl.has_free_slot():
		return "Island is full"
	var data := BuildingTypes.DATA[type]
	if data.has("max_per_island") and isl.count_of(type) >= data.max_per_island:
		return "Already built"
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
	var isl := world.island_at(p)
	var b := Building.new()
	b.setup(type, f, isl)
	b.position = Vector3(p.x, world.height_at(p), p.y)
	# Turn the front towards the truck that built it.
	var d := f.vehicle.ground_pos() - p
	b.rotation.y = atan2(d.x, d.y)
	add_child(b)
	isl.clear_props(p, Building.RADIUS + 1.6)
	isl.buildings.append(b)
	f.building_counts[type] = f.count_of(type) + 1
	if isl.faction == null:
		isl.claim(f)
		message.emit("%s claimed %s" % [f.name, isl.display_name], f.color)
	refresh_income(f)
	_check_finished()
	return true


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


func _check_finished() -> void:
	if is_finished:
		return
	for isl in world.islands:
		if isl.faction == null:
			return
	is_finished = true
	finished.emit()
