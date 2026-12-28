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
## True for the one competitor steered from this device.
var is_player: bool
## True for any person, on this device or another one.
var is_human: bool
var resources: float = 0.0
var total_mined: float = 0.0
## Resources per second. Kept up to date by Game.refresh_income().
var income: float = 0.0
var building_counts: Dictionary[StringName, int] = {}
var island_count: int = 0
## Has owned an island at some point.
var has_settled := false
## Beaten: can no longer build.
var is_out := false
var vehicle: Vehicle


func _init(i: int, display_name: String, human: bool, local: bool) -> void:
	index = i
	name = display_name
	color = COLORS[i]
	is_human = human
	is_player = local


func count_of(type: StringName) -> int:
	return building_counts.get(type, 0)
