class_name MeshKit
## Helpers for assembling low-poly models from primitives, with shared materials.

static var _materials: Dictionary = {}


static func material(color: Color, glow := 0.0) -> StandardMaterial3D:
	var key := "%s/%.2f" % [color.to_html(), glow]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.8
		# Dissolve anything right in front of the camera so it can't block the view.
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
		m.distance_fade_min_distance = 8.0
		m.distance_fade_max_distance = 13.0
		if glow > 0.0:
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = glow
		_materials[key] = m
	return _materials[key]


static func add(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material(color)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func box(parent: Node3D, size: Vector3, color: Color, pos: Vector3, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return add(parent, m, color, pos, rot_deg)


static func prism(parent: Node3D, size: Vector3, color: Color, pos: Vector3, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var m := PrismMesh.new()
	m.size = size
	return add(parent, m, color, pos, rot_deg)


static func cylinder(parent: Node3D, bottom: float, top: float, height: float, color: Color, pos: Vector3, rot_deg := Vector3.ZERO, sides := 10) -> MeshInstance3D:
	return add(parent, cylinder_mesh(bottom, top, height, sides), color, pos, rot_deg)


static func cylinder_mesh(bottom: float, top: float, height: float, sides := 10) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.bottom_radius = bottom
	m.top_radius = top
	m.height = height
	m.radial_segments = sides
	m.rings = 1
	return m
