class_name Faction
extends RefCounted
## One competitor (the player or an AI): its money, buildings and vehicle.

const NAMES: Array[String] = ["You", "Coral Co.", "Amber Inc.", "Violet Ltd.", "Copper Corp.", "Pearl & Sons"]
const COLORS: Array[Color] = [
	Color("2f7df6"), Color("e8403a"), Color("f7c325"),
	Color("9b4de0"), Color("f27a1a"), Color("f2f2f2"),
]

var index: int
var name: String
var color: Color
var is_player: bool
var resources: float = 0.0
var total_mined: float = 0.0
## Resources per second. Kept up to date by Game.refresh_income().
var income: float = 0.0
var building_counts: Dictionary[StringName, int] = {}
var island_count: int = 0
var vehicle: Vehicle


func _init(i: int) -> void:
	index = i
	name = NAMES[i]
	color = COLORS[i]
	is_player = i == 0


func count_of(type: StringName) -> int:
	return building_counts.get(type, 0)
