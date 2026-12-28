class_name BuildingModel
## Low-poly shapes for each building type.

const CONCRETE := Color("a9a59b")
const STEEL := Color("5b6670")
const DARK := Color("2f363c")
const WOOD := Color("8a5f3c")
const ORE := Color("ffc23a")


## Adds the model to `parent`. Returns the part that should spin, or null.
static func build(parent: Node3D, type: StringName, color: Color) -> Node3D:
	# The foundation reaches below ground so it also looks right on a slope.
	MeshKit.cylinder(parent, 3.2, 3.0, 3.0, CONCRETE, Vector3(0, -1.2, 0), Vector3.ZERO, 8)
	match type:
		BuildingTypes.MINE:
			return _mine(parent, color)
		BuildingTypes.REFINERY:
			_refinery(parent, color)
		BuildingTypes.WORKSHOP:
			_workshop(parent, color)
		BuildingTypes.ARTILLERY:
			_artillery(parent, color)
	return null


static func _mine(p: Node3D, color: Color) -> Node3D:
	# Head-frame tower with a winding wheel, a shed and an ore pile.
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			MeshKit.box(p, Vector3(0.28, 5.4, 0.28), WOOD, Vector3(x * 0.85 - 0.6, 2.9, z * 0.85), Vector3(z * -5.0, 0, x * 5.0))
	MeshKit.box(p, Vector3(2.2, 0.3, 2.2), WOOD, Vector3(-0.6, 3.2, 0))
	MeshKit.box(p, Vector3(1.9, 0.35, 1.9), color, Vector3(-0.6, 5.5, 0))
	var wheel := Node3D.new()
	wheel.position = Vector3(-0.6, 6.5, 0)
	p.add_child(wheel)
	MeshKit.cylinder(wheel, 1.0, 1.0, 0.25, STEEL, Vector3.ZERO, Vector3(90, 0, 0), 10)
	MeshKit.box(wheel, Vector3(2.3, 0.3, 0.4), color, Vector3.ZERO)
	MeshKit.box(wheel, Vector3(0.3, 2.3, 0.4), color, Vector3.ZERO)
	MeshKit.box(p, Vector3(1.8, 1.7, 2.6), CONCRETE.darkened(0.15), Vector3(1.5, 1.1, -0.4))
	MeshKit.prism(p, Vector3(2.2, 1.0, 3.0), color, Vector3(1.5, 2.45, -0.4))
	MeshKit.cylinder(p, 0.9, 0.1, 0.9, ORE, Vector3(1.2, 0.7, 1.9), Vector3.ZERO, 6)
	return wheel


static func _refinery(p: Node3D, color: Color) -> void:
	MeshKit.box(p, Vector3(3.6, 2.4, 2.4), CONCRETE.lightened(0.15), Vector3(0, 1.5, 0.7))
	MeshKit.box(p, Vector3(3.8, 0.4, 2.6), color, Vector3(0, 2.8, 0.7))
	MeshKit.cylinder(p, 0.55, 0.4, 6.0, STEEL, Vector3(-1.2, 3.2, -1.3))
	MeshKit.cylinder(p, 0.47, 0.44, 0.7, color, Vector3(-1.2, 5.6, -1.3))
	MeshKit.cylinder(p, 0.55, 0.4, 4.8, STEEL, Vector3(0.1, 2.6, -1.5))
	MeshKit.cylinder(p, 0.47, 0.44, 0.7, color, Vector3(0.1, 4.4, -1.5))
	MeshKit.cylinder(p, 0.9, 0.9, 2.6, ORE, Vector3(1.6, 1.5, -1.2))


static func _workshop(p: Node3D, color: Color) -> void:
	MeshKit.box(p, Vector3(4.2, 2.4, 3.4), CONCRETE.lightened(0.05), Vector3(0, 1.5, 0))
	MeshKit.prism(p, Vector3(4.6, 1.4, 3.8), color, Vector3(0, 3.4, 0))
	MeshKit.box(p, Vector3(2.2, 1.8, 0.2), DARK, Vector3(0, 1.2, 1.7))
	MeshKit.cylinder(p, 0.12, 0.12, 5.5, STEEL, Vector3(2.3, 3.0, -1.3))
	MeshKit.box(p, Vector3(3.2, 0.22, 0.22), STEEL, Vector3(1.2, 5.6, -1.3))


static func _artillery(p: Node3D, color: Color) -> void:
	MeshKit.cylinder(p, 2.5, 2.3, 1.2, STEEL, Vector3(0, 0.8, 0), Vector3.ZERO, 8)
	for i in 6:
		var a := TAU * i / 6.0
		MeshKit.box(p, Vector3(1.3, 0.7, 0.6), Color("b59a6a"), Vector3(sin(a) * 2.6, 0.6, cos(a) * 2.6), Vector3(0, rad_to_deg(a), 0))
	# Building turns this part towards its target. The gun points along -Z.
	var turret := Node3D.new()
	turret.name = "Turret"
	turret.position.y = 1.4
	p.add_child(turret)
	MeshKit.box(turret, Vector3(2.2, 1.3, 2.4), color, Vector3(0, 0.65, 0.2))
	MeshKit.cylinder(turret, 0.32, 0.24, 4.6, DARK, Vector3(0, 2.0, -2.0), Vector3(-50, 0, 0), 8)
	MeshKit.cylinder(turret, 0.36, 0.36, 0.6, STEEL, Vector3(0, 3.35, -3.6), Vector3(-50, 0, 0), 8)
