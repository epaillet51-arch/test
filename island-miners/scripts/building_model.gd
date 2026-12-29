class_name BuildingModel
## Puts together the building models made in Blender by tools/make_models.py.
## Each includes its foundation, which reaches below ground so that it also
## looks right on a slope.

const PARTS: Dictionary[StringName, StringName] = {
	BuildingTypes.MINE: &"Mine",
	BuildingTypes.REFINERY: &"Refinery",
	BuildingTypes.WORKSHOP: &"Workshop",
	BuildingTypes.ARTILLERY: &"Artillery",
}


## Adds the model to `parent`. Returns the part that should spin, or null.
static func build(parent: Node3D, type: StringName, color: Color) -> Node3D:
	_add(parent, PARTS[type], color, Vector3.ZERO)
	match type:
		BuildingTypes.MINE:
			MeshKit.ore(parent, Vector3(0.75, 0.2, 2.1), 0.72, 0.6)
			return _add(parent, &"MineWheel", color, Vector3(-0.30, 6.55, 0))
		BuildingTypes.ARTILLERY:
			# Building turns this part towards its target. The gun points along -Z.
			_add(parent, &"Turret", color, Vector3(0, 1.40, 0)).name = "Turret"
	return null


static func _add(parent: Node3D, id: StringName, color: Color, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.part(id)
	mi.material_override = MeshKit.building_material(color)
	mi.position = pos
	parent.add_child(mi)
	return mi
