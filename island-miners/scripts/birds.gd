class_name Birds
extends MultiMeshInstance3D
## Gulls above the islands. They move in the shader, so they cost next to nothing.


func setup(islands: Array[Island]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = islands.size()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _gull()
	var places: Array[Vector3] = []
	for isl in islands:
		var spot := isl.center + Vector2.from_angle(rng.randf() * TAU) * isl.radius * 0.6
		for i in rng.randi_range(2, 5):
			places.append(Vector3(spot.x + rng.randfn(0, 7), rng.randf_range(17, 30) + isl.radius * 0.1, spot.y + rng.randfn(0, 7)))
	multimesh.instance_count = places.size()
	for i in places.size():
		var spin := 1.0 if rng.randf() < 0.5 else -1.0
		var ring := rng.randf_range(11, 30)
		multimesh.set_instance_transform(i, Transform3D(Basis(), places[i]))
		multimesh.set_instance_custom_data(i, Color(ring, spin * rng.randf_range(6.0, 8.5) / ring, rng.randf() * TAU, rng.randf_range(1, 3)))
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/bird.gdshader")
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader moves them out of the box that Godot works out by itself.
	extra_cull_margin = 40.0


## Faces -Z, wings along X. Wing span about two metres.
static func _gull() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color(0.93, 0.93, 0.91)
	var grey := Color(0.56, 0.60, 0.65)
	var black := Color(0.09, 0.09, 0.10)
	var tri := func(col: Color, a: Vector3, b: Vector3, c: Vector3) -> void:
		for v: Vector3 in [a, b, c]:
			st.set_color(col.srgb_to_linear())
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	# Body, tail and beak.
	tri.call(white, Vector3(-0.11, 0, -0.1), Vector3(0, 0.05, -0.5), Vector3(0.11, 0, -0.1))
	tri.call(white, Vector3(-0.11, 0, -0.1), Vector3(0.11, 0, -0.1), Vector3(0, 0, 0.45))
	tri.call(white, Vector3(0, 0, 0.3), Vector3(-0.13, 0, 0.6), Vector3(0.13, 0, 0.6))
	tri.call(Color(0.9, 0.62, 0.1), Vector3(-0.03, 0.03, -0.46), Vector3(0, 0.02, -0.62), Vector3(0.03, 0.03, -0.46))
	for s: float in [-1.0, 1.0]:
		var root_a := Vector3(0.08 * s, 0, -0.24)
		var root_b := Vector3(0.08 * s, 0, 0.12)
		var elbow_a := Vector3(0.55 * s, 0, -0.34)
		var elbow_b := Vector3(0.55 * s, 0, -0.04)
		var hand_a := Vector3(0.95 * s, 0, -0.17)
		var hand_b := Vector3(0.90 * s, 0, 0.02)
		tri.call(grey, root_a, elbow_a, elbow_b)
		tri.call(grey, root_a, elbow_b, root_b)
		tri.call(grey, elbow_a, hand_a, hand_b)
		tri.call(grey, elbow_a, hand_b, elbow_b)
		tri.call(black, hand_a, Vector3(1.2 * s, 0, 0.08), hand_b)
	return st.commit()
