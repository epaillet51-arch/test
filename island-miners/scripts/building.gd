class_name Building
extends Node3D
## A placed building. Pure data plus its model; the rules live in Game.

const RADIUS := 3.2

var type: StringName
var faction: Faction
var island: Island
var _spinner: Node3D


func setup(t: StringName, f: Faction, i: Island) -> void:
	type = t
	faction = f
	island = i
	_spinner = BuildingModel.build(self, type, f.color)


func _ready() -> void:
	scale = Vector3.ONE * 0.05
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if _spinner:
		_spinner.rotate_object_local(Vector3.FORWARD, delta * 1.6)
