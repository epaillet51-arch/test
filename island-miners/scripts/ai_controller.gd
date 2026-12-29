class_name AIController
extends RefCounted
## Plays by the same rules as the player: drives its truck to a spot, waits
## until it can afford the building, places it, then picks the next target.

const REACH := 9.0

var _game: Game
var _me: Faction
var _rng := RandomNumberGenerator.new()

var _island: Island = null
var _type: StringName
var _spot: Vector2
var _pause := 0.0
var _best_dist := INF
var _stuck_time := 0.0
var _dodge_time := 0.0
var _dodge_side := 1.0


func _init(game: Game, faction: Faction, rng_seed: int) -> void:
	_game = game
	_me = faction
	_rng.seed = rng_seed
	_pause = _rng.randf_range(2.0, 4.0)


func step(dt: float) -> void:
	var v := _me.vehicle
	v.throttle = 0.0
	v.steer = 0.0
	if _me.is_out:
		return
	if _pause > 0.0:
		_pause -= dt
		return
	if _island == null or _game.site_problem(_type, _me, _spot) != "":
		if not _choose_target():
			_pause = 2.0
			return
	var dist := v.ground_pos().distance_to(_spot)
	if dist < REACH:
		if _game.try_build(_type, _me, _spot):
			_island = null
			_pause = _rng.randf_range(2.0, 4.0)
		return
	_drive(dt, dist)


func _choose_target() -> bool:
	_island = null
	var best := 0.0
	for isl in _game.world.islands:
		if isl.faction != null and isl.faction != _me:
			continue
		for type in BuildingTypes.ORDER:
			var value := _value_of(type, isl) * _rng.randf_range(0.85, 1.15)
			if value > best:
				var spot := _game.find_site(isl, _rng)
				if spot != Vector2.INF:
					best = value
					_island = isl
					_type = type
					_spot = spot
	_best_dist = INF
	_stuck_time = 0.0
	return _island != null


## Income gained (plus a bonus for taking new land) per second of effort.
func _value_of(type: StringName, isl: Island) -> float:
	var data := BuildingTypes.DATA[type]
	if not isl.has_free_slot(type):
		return 0.0
	if data.has("max_per_island") and isl.count_of(type) >= data.max_per_island:
		return 0.0
	var gain := 0.0
	match type:
		BuildingTypes.MINE:
			gain = isl.mine_rate()
		BuildingTypes.REFINERY:
			gain = isl.output() / isl.boost() * float(data.island_boost)
		BuildingTypes.WORKSHOP:
			gain = 0.8 if isl.faction == _me and _me.count_of(type) < 2 else 0.0
		BuildingTypes.ARTILLERY:
			# Only worth it with an economy behind it and somebody to shoot at.
			if _me.count_of(BuildingTypes.MINE) >= 3:
				gain = mini(_game.targets_from(isl, _me).size(), 5)
	if isl.faction == null:
		# Any building claims the island, so the cheapest one will do.
		gain += 3.0
	var missing := _game.cost_for(type, _me) - _me.resources
	var wait := 0.0
	if missing > 0.0:
		wait = missing / maxf(_game.current_income(_me), 0.1)
	var travel := _me.vehicle.ground_pos().distance_to(isl.center) / Vehicle.WATER_SPEED
	return gain / (maxf(wait, travel) + 6.0)


func _drive(dt: float, dist: float) -> void:
	var v := _me.vehicle
	if _dodge_time > 0.0:
		_dodge_time -= dt
		v.throttle = 0.7
		v.steer = _dodge_side
		return
	var goal := _game.world.waypoint(v.ground_pos(), _spot)
	var to := goal - v.ground_pos()
	var error := wrapf(atan2(-to.x, -to.y) - v.yaw, -PI, PI)
	v.steer = clampf(-error * 2.5, -1.0, 1.0)
	v.throttle = clampf(1.2 - absf(error), 0.15, 1.0)
	# If something blocks the way, swerve for a moment and try again.
	if goal != _spot:
		# On a detour the distance can grow for a while.
		dist = to.length()
		_best_dist = minf(_best_dist, dist + 10.0)
	if dist < _best_dist - 0.5:
		_best_dist = dist
		_stuck_time = 0.0
	else:
		_stuck_time += dt
		if _stuck_time > 3.0:
			_stuck_time = 0.0
			_best_dist = INF
			_dodge_time = 0.9
			_dodge_side = -1.0 if _rng.randf() < 0.5 else 1.0
