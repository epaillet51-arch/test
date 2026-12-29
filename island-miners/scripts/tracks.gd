class_name Tracks
extends MultiMeshInstance3D
## Tyre marks behind the trucks on land. The oldest marks are reused.

const COUNT := 900
const STEP := 0.9
const LIFE := 90.0

var _world: World
var _material := ShaderMaterial.new()
var _now := 0.0
var _next := 0
var _last: Dictionary[Vehicle, Vector2] = {}


func setup(world: World) -> void:
	_world = world
	_material.shader = preload("res://shaders/tracks.gdshader")
	_material.set_shader_parameter("tracks_tex", preload("res://textures/tracks.png"))
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := PlaneMesh.new()
	quad.size = Vector2(2.9, STEP * 1.04)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = COUNT
	for i in COUNT:
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -50, 0)))
		multimesh.set_instance_custom_data(i, Color(0, 0, 1))
	var far := world.bounds + 150.0
	custom_aabb = AABB(Vector3(-far, -50, -far), Vector3(far * 2, 200, far * 2))


func follow(vehicles: Array[Vehicle], dt: float) -> void:
	_now += dt
	_material.set_shader_parameter("now", _now)
	for v in vehicles:
		var p := v.ground_pos()
		var last: Vector2 = _last.get(v, Vector2.INF)
		var gone := p.distance_to(last)
		if gone < STEP:
			continue
		# After a jump, or at sea, a new trail starts.
		if gone > STEP * 6.0 or v.afloat:
			_last[v] = p
			continue
		# Marks of a fixed length, so that they join up at any speed.
		var dir := (p - last) / gone
		while last.distance_to(p) >= STEP:
			_stamp(last + dir * STEP * 0.5, dir)
			last += dir * STEP
		_last[v] = last


func _stamp(p: Vector2, dir: Vector2) -> void:
	var h := _world.height_at(p)
	var up := _world.normal_at(p)
	if h < 0.0 or up.y < Island.STEEP:
		return
	var back := -Vector3(dir.x, 0, dir.y).slide(up).normalized()
	multimesh.set_instance_transform(_next, Transform3D(Basis(up.cross(back), up, back), Vector3(p.x, h + 0.03, p.y)))
	# Waves wash them away; sand takes a deeper print than grass.
	multimesh.set_instance_custom_data(_next, Color(_now, 0.95 if h < 1.8 else 0.8, 7.0 if h < 0.35 else LIFE))
	_next = (_next + 1) % COUNT
