class_name Foliage
## Builds the plants from cards that show part of textures/foliage.png. Each
## plant has a detailed mesh for close by and a simple one for far away.

const FROND := Rect2(0.004, 0.004, 0.49, 0.49)
const LEAVES := Rect2(0.506, 0.006, 0.488, 0.488)
const TUFT := Rect2(0.006, 0.51, 0.488, 0.486)
const BARK := Rect2(0.52, 0.52, 0.46, 0.46)

static var _meshes: Dictionary[StringName, ArrayMesh] = {}
static var _material: ShaderMaterial


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = preload("res://shaders/foliage.gdshader")
		_material.set_shader_parameter("atlas", preload("res://textures/foliage.png"))
	return _material


## `kind` is palm, tree or bush.
static func mesh(kind: StringName, detailed: bool) -> ArrayMesh:
	var key := StringName("%s%d" % [kind, int(detailed)])
	if not _meshes.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		match kind:
			&"palm":
				_palm(st, rng, detailed)
			&"tree":
				_tree(st, rng, detailed)
			&"bush":
				_crown(st, rng, Vector3(0, 0.55, 0), Vector3(0.9, 0.55, 0.9), 9 if detailed else 3, 1.7 if detailed else 2.3, 0.35)
		_meshes[key] = st.commit()
	return _meshes[key]


## Three crossed cards of grass.
static func tuft() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var side := Vector3.RIGHT.rotated(Vector3.UP, PI * i / 3.0) * 0.85
		var shift := side.rotated(Vector3.UP, PI / 2) * 0.25
		var quad: Array[Vector3] = [shift - side, shift + side, shift + side + Vector3.UP * 0.75, shift - side + Vector3.UP * 0.75]
		var uvs: Array[Vector2] = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(TUFT.position + uvs[k] * TUFT.size)
			# UV2 is the height on the card, for the wind.
			st.set_uv2(uvs[k])
			st.add_vertex(quad[k])
	return st.commit()


static func _palm(st: SurfaceTool, rng: RandomNumberGenerator, detailed: bool) -> void:
	# The trunk leans and bends up again.
	var spine := func(t: float) -> Vector3: return Vector3(1.5 * sin(t * 1.9), 6.4 * t, 0.0)
	_trunk(st, spine, 0.27, 0.15, 6 if detailed else 2, 6 if detailed else 3, 0.8)
	var top: Vector3 = spine.call(1.0)
	var fronds := 11 if detailed else 6
	for i in fronds:
		var angle := TAU * i / fronds + rng.randf_range(-0.2, 0.2)
		var out := Vector3(cos(angle), 0, sin(angle))
		var aside := out.cross(Vector3.UP)
		var lift := rng.randf_range(0.1, 1.1)
		var length := rng.randf_range(3.2, 4.0)
		var steps := 5 if detailed else 2
		var width := 0.95 if detailed else 1.2
		var rows: Array[Array] = []
		for s in steps + 1:
			var t := float(s) / steps
			# Rises first, then hangs down under its own weight.
			var mid := top + out * length * (t - 0.18 * t * t) + Vector3.UP * (lift * 2.0 * t - (2.3 + lift) * t * t)
			var droop := Vector3.DOWN * width * 0.35
			rows.append([mid - aside * width + droop, mid, mid + aside * width + droop, t])
		for s in steps:
			var a := rows[s]
			var b := rows[s + 1]
			for half in 2:
				var pts: Array[Vector3] = [a[half], b[half], b[half + 1], a[half + 1]]
				var uvs: Array[Vector2] = [Vector2(a[3], half * 0.5), Vector2(b[3], half * 0.5), Vector2(b[3], half * 0.5 + 0.5), Vector2(a[3], half * 0.5 + 0.5)]
				for k: int in [0, 1, 2, 0, 2, 3]:
					var t: float = uvs[k].x
					var shade := lerpf(0.75, 1.15, t)
					st.set_color(Color(shade, 0, 0, 0.8 + t * 1.2))
					st.set_normal((Vector3.UP + out * 0.5 * t + aside * (half - 0.5) * 0.5).normalized())
					st.set_uv(FROND.position + uvs[k] * FROND.size)
					st.add_vertex(pts[k])


static func _tree(st: SurfaceTool, rng: RandomNumberGenerator, detailed: bool) -> void:
	var spine := func(t: float) -> Vector3: return Vector3(0.25 * sin(t * 3.0), 3.6 * t, 0.2 * t)
	_trunk(st, spine, 0.34, 0.16, 3 if detailed else 1, 6 if detailed else 3, 0.3)
	if detailed:
		_crown(st, rng, Vector3(0, 4.5, 0.1), Vector3(1.7, 1.0, 1.7), 15, 2.5, 0.5)
		_crown(st, rng, Vector3(0.3, 5.5, 0.2), Vector3(0.9, 0.6, 0.9), 6, 2.2, 0.7)
	else:
		_crown(st, rng, Vector3(0.1, 4.8, 0.1), Vector3(1.1, 0.8, 1.1), 6, 3.7, 0.5)


static func _trunk(st: SurfaceTool, spine: Callable, bottom: float, top: float, rings: int, sides: int, sway: float) -> void:
	for r in rings:
		for s in sides:
			for k: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var t := float(r + k.y) / rings
				var angle := TAU * (s + k.x) / sides
				var out := Vector3(cos(angle), 0, sin(angle))
				st.set_color(Color(1.0, 0, 0, sway * t * t))
				st.set_normal(out)
				st.set_uv(BARK.position + Vector2(float(s + k.x) / sides, t) * BARK.size)
				# Starts below the ground, for when it stands on a slope.
				st.add_vertex((spine.call(t) as Vector3) + out * lerpf(bottom, top, t) + (Vector3.DOWN * 0.5 if t == 0.0 else Vector3.ZERO))


## Leaf cards spread over an ellipsoid and lit as if it were a solid ball.
static func _crown(st: SurfaceTool, rng: RandomNumberGenerator, middle: Vector3, size: Vector3, cards: int, width: float, sway: float) -> void:
	for i in cards:
		# Golden-angle spiral: evenly spread without looking regular.
		var y := 1.0 - 2.0 * (i + 0.5) / cards
		var angle := i * 2.39996
		var out := Vector3(cos(angle) * sqrt(1.0 - y * y), y, sin(angle) * sqrt(1.0 - y * y))
		var at := middle + out * size
		var facing := (out + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.2, 0.6), rng.randf_range(-0.5, 0.5))).normalized()
		var right := facing.cross(Vector3.UP if absf(facing.y) < 0.9 else Vector3.RIGHT).normalized().rotated(facing, rng.randf() * TAU)
		var up := right.cross(facing)
		var half := width * rng.randf_range(0.42, 0.55)
		for k: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			var v := at + (right * (k.x * 2.0 - 1.0) + up * (k.y * 2.0 - 1.0)) * half
			var from_middle := ((v - middle) / size).normalized()
			# Less light reaches the underside.
			st.set_color(Color(clampf(0.95 + from_middle.y * 0.3, 0.6, 1.25), 0, 0, sway))
			st.set_normal((from_middle + Vector3.UP * 0.4).normalized())
			st.set_uv(LEAVES.position + k * LEAVES.size)
			st.add_vertex(v)
