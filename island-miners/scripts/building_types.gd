class_name BuildingTypes
## Catalogue of everything that can be built.
##
## To add a building: add an entry to DATA, list it in ORDER (that gives it a
## HUD button), model it in tools/make_models.py and list that model in
## BuildingModel. Optional effect keys:
##   ore_per_level  resources/s produced, multiplied by the island's ore level
##   island_boost   fraction added to the output of all mines on the island
##   speed_boost    fraction added to the owner's vehicle speed
##   damage         shells rival buildings on neighbouring islands, taking this
##                  much health per hit (out of Building.MAX_HEALTH), with
##   reload         seconds between shots
##   max_per_island limit per island (absent = only limited by island space)

const MINE := &"mine"
const REFINERY := &"refinery"
const WORKSHOP := &"workshop"
const ARTILLERY := &"artillery"

const ORDER: Array[StringName] = [MINE, REFINERY, WORKSHOP, ARTILLERY]

const DATA: Dictionary[StringName, Dictionary] = {
	MINE: {
		"name": "Mine",
		"cost": 50.0,
		"cost_growth": 1.1,
		"ore_per_level": 0.5,
	},
	REFINERY: {
		"name": "Refinery",
		"cost": 160.0,
		"cost_growth": 1.25,
		"island_boost": 0.5,
		"max_per_island": 1,
	},
	WORKSHOP: {
		"name": "Workshop",
		"cost": 200.0,
		"cost_growth": 1.6,
		"speed_boost": 0.12,
		"max_per_island": 1,
	},
	ARTILLERY: {
		"name": "Artillery",
		"cost": 220.0,
		"cost_growth": 1.12,
		"damage": 25.0,
		"reload": 5.0,
		"max_per_island": 3,
	},
}


## Price of the next building of this type when `owned` already exist.
static func cost(type: StringName, owned: int) -> float:
	var d := DATA[type]
	return roundf(d.cost * pow(d.cost_growth, owned))


static func display_name(type: StringName) -> String:
	return DATA[type].name
