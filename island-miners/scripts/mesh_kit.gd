class_name MeshKit
## Helpers for assembling low-poly models from primitives, with shared materials.

static var _materials: Dictionary = {}
static var _grounds: Array[ShaderMaterial] = []
static var _worn: Array[WeakRef] = []
static var _rock: ArrayMesh
static var _parts: Dictionary[StringName, Mesh] = {}
static var _ores: Array[ShaderMaterial] = []
static var _paints: Dictionary[Color, ShaderMaterial] = {}
static var _building_paints: Dictionary[Color, ShaderMaterial] = {}
static var _rock_material: StandardMaterial3D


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


static func ground_material(volcanic: bool) -> ShaderMaterial:
	if _grounds.is_empty():
		for i in 2:
			var m := ShaderMaterial.new()
			m.set_shader_parameter("sand_tex", preload("res://textures/sand.png"))
			m.set_shader_parameter("grass_tex", preload("res://textures/grass.png"))
			m.set_shader_parameter("dirt_tex", preload("res://textures/dirt.png"))
			m.set_shader_parameter("rock_tex", preload("res://textures/rock.png"))
			m.set_shader_parameter("rock_normal_tex", preload("res://textures/rock_normal.png"))
			m.set_shader_parameter("variation_tex", preload("res://textures/variation.png"))
			m.set_shader_parameter("volcanic", i == 1)
			_grounds.append(m)
		apply_graphics()
	return _grounds[int(volcanic)]


## A copy for one island, which adds its own wear.
static func worn_ground_material() -> ShaderMaterial:
	var m: ShaderMaterial = ground_material(false).duplicate()
	# Islands come and go with each match; forget the ones that are gone.
	_worn = _worn.filter(func(w: WeakRef) -> bool: return w.get_ref() != null)
	_worn.append(weakref(m))
	return m


## Switches the ground to the chosen graphics setting, also while in use.
static func apply_graphics() -> void:
	var shader: Shader = preload("res://shaders/ground_high.gdshader") if Settings.high_graphics else preload("res://shaders/ground_low.gdshader")
	for m in _grounds:
		m.shader = shader
	for w in _worn:
		if w.get_ref():
			w.get_ref().shader = shader


static func rock_material() -> StandardMaterial3D:
	if _rock_material == null:
		_rock_material = StandardMaterial3D.new()
		_rock_material.albedo_texture = preload("res://textures/rock.png")
		_rock_material.albedo_color = Color(0.8, 0.78, 0.75)
		_rock_material.uv1_triplanar = true
		_rock_material.uv1_scale = Vector3.ONE * 0.3
		_rock_material.roughness = 0.9
		_rock_material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
		_rock_material.distance_fade_min_distance = 8.0
		_rock_material.distance_fade_max_distance = 13.0
	return _rock_material


## A boulder: a sphere pushed in and out by noise.
static func rock_mesh() -> ArrayMesh:
	if _rock == null:
		var ball := SphereMesh.new()
		ball.radial_segments = 10
		ball.rings = 6
		var noise := FastNoiseLite.new()
		noise.seed = 5
		noise.frequency = 1.1
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		var arrays := ball.get_mesh_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			var v := verts[i] * 2.0
			st.add_vertex(v * (1.0 + noise.get_noise_3dv(v) * 0.9))
		st.generate_normals()
		_rock = st.commit()
	return _rock


## A mesh made in Blender by tools/make_models.py: Body, Wheel or Propeller of
## the truck, a part of a building (see BuildingModel), Ore or OreFar.
static func part(id: StringName) -> Mesh:
	if _parts.is_empty():
		for scene: PackedScene in [preload("res://models/truck.glb"), preload("res://models/buildings.glb"), preload("res://models/ore.glb")]:
			var root := scene.instantiate()
			for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
				_parts[mi.name] = mi.mesh
			root.free()
	return _parts[id]


static func truck_material(color: Color) -> ShaderMaterial:
	if not _paints.has(color):
		_paints[color] = _painted(preload("res://shaders/painted.gdshader"), color,
			preload("res://models/truck_albedo.png"), preload("res://models/truck_orm.png"), preload("res://models/truck_normal.png"))
	return _paints[color]


static func building_material(color: Color) -> ShaderMaterial:
	if not _building_paints.has(color):
		_building_paints[color] = _painted(preload("res://shaders/painted_dissolve.gdshader"), color,
			preload("res://models/buildings_albedo.png"), preload("res://models/buildings_orm.png"), preload("res://models/buildings_normal.png"))
	return _building_paints[color]


static func _painted(shader: Shader, color: Color, albedo: Texture2D, orm: Texture2D, normal: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("albedo_tex", albedo)
	m.set_shader_parameter("orm_tex", orm)
	m.set_shader_parameter("normal_tex", normal)
	m.set_shader_parameter("paint", color)
	return m


static func ore_material(detailed := true) -> ShaderMaterial:
	if _ores.is_empty():
		for textures: Array in [
			[preload("res://models/ore_far_albedo.png"), preload("res://models/ore_far_orm.png"), preload("res://models/ore_far_normal.png")],
			[preload("res://models/ore_albedo.png"), preload("res://models/ore_orm.png"), preload("res://models/ore_normal.png")]]:
			var m := ShaderMaterial.new()
			m.shader = preload("res://shaders/ore.gdshader")
			m.set_shader_parameter("albedo_tex", textures[0])
			m.set_shader_parameter("orm_tex", textures[1])
			m.set_shader_parameter("normal_tex", textures[2])
			_ores.append(m)
	return _ores[int(detailed)]


static func ore(parent: Node3D, pos: Vector3, size: float, turn := 0.0) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = part(&"Ore")
	mi.material_override = ore_material()
	mi.position = pos
	mi.rotation.y = turn
	mi.scale = Vector3.ONE * size
	parent.add_child(mi)
