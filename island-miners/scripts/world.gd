class_name World
extends Node3D
## Generates the archipelago and answers terrain questions about it.

const SEA_FLOOR := Island.SEA_FLOOR
const MAP_RESOLUTION := 384

var islands: Array[Island] = []
## Distance from the origin that contains every island.
var bounds: float = 0.0
## The first islands in the list are the competitors' starting islands.
var start_count: int = 0

var _rng := RandomNumberGenerator.new()


static func island_total(competitors: int) -> int:
	return 6 + 3 * competitors


func generate(world_seed: int, competitors: int) -> void:
	_rng.seed = world_seed
	start_count = competitors
	var total := island_total(competitors)
	bounds = 75.0 * sqrt(total)

	# Equal starting islands, evenly spread on a circle.
	var spin := _rng.randf() * TAU
	for i in competitors:
		var c := Vector2.from_angle(spin + TAU * i / competitors) * bounds * 0.62
		_add_island(c, 28.0, 2)

	# One rich island for certain, then a random mix that leans towards poor.
	var levels: Array[int] = [5]
	while levels.size() < total - competitors:
		levels.append(_rng.rand_weighted(PackedFloat32Array([30, 26, 20, 14, 10])) + 1)
	for lvl in levels:
		_add_island_somewhere(lvl)

	_make_water()


func height_at(p: Vector2) -> float:
	var h := SEA_FLOOR
	for isl in islands:
		var e := isl.extent()
		if absf(p.x - isl.center.x) < e and absf(p.y - isl.center.y) < e:
			h = maxf(h, isl.height_at(p))
	return h


func normal_at(p: Vector2, step := 1.2) -> Vector3:
	var dx := height_at(p + Vector2(step, 0)) - height_at(p - Vector2(step, 0))
	var dz := height_at(p + Vector2(0, step)) - height_at(p - Vector2(0, step))
	return Vector3(-dx, step * 2.0, -dz).normalized()


## The island whose dry land is at this position, or null at sea.
func island_at(p: Vector2) -> Island:
	for isl in islands:
		if p.distance_to(isl.center) < isl.radius * 1.75 and isl.height_at(p) > 0.0:
			return isl
	return null


## Closest island whose shore is within `reach` of the position, or null.
func island_near(p: Vector2, reach: float) -> Island:
	var best: Island = null
	var best_d := reach
	for isl in islands:
		var d := p.distance_to(isl.center) - isl.radius
		if d < best_d:
			best_d = d
			best = isl
	return best


## A spot in the shallows of an island, on the side facing the map centre.
func landing_spot(isl: Island) -> Vector2:
	var dir := -isl.center.normalized() if isl.center.length() > 1.0 else Vector2.RIGHT
	var p := isl.center
	while height_at(p) > 0.4 and p.distance_to(isl.center) < isl.radius * 1.7:
		p += dir
	return p


func _add_island_somewhere(lvl: int) -> void:
	var r := _rng.randf_range(24.0, 38.0)
	while true:
		for attempt in 60:
			var c := Vector2.from_angle(_rng.randf() * TAU) * bounds * sqrt(_rng.randf())
			if _is_clear(c, r):
				_add_island(c, r, lvl)
				return
		# Too crowded: widen the map a little and try again.
		bounds *= 1.06


func _is_clear(c: Vector2, r: float) -> bool:
	for isl in islands:
		if c.distance_to(isl.center) < (r + isl.radius) * 1.3 + 22.0:
			return false
	return true


func _add_island(c: Vector2, r: float, lvl: int) -> void:
	var isl := Island.new()
	isl.setup(islands.size(), c, r, lvl, _rng)
	add_child(isl)
	islands.append(isl)


func _make_water() -> void:
	var map_size := (bounds + 80.0) * 2.0
	var img := Image.create_empty(MAP_RESOLUTION, MAP_RESOLUTION, false, Image.FORMAT_R8)
	img.fill(Color.BLACK)
	var px := map_size / MAP_RESOLUTION
	for isl in islands:
		var lo := (isl.center - Vector2.ONE * isl.extent()) / px + Vector2.ONE * MAP_RESOLUTION * 0.5
		var span := ceili(isl.extent() * 2.0 / px)
		for y in range(maxi(int(lo.y), 0), mini(int(lo.y) + span, MAP_RESOLUTION)):
			for x in range(maxi(int(lo.x), 0), mini(int(lo.x) + span, MAP_RESOLUTION)):
				var p := (Vector2(x, y) + Vector2.ONE * (0.5 - MAP_RESOLUTION * 0.5)) * px
				var v := clampf((isl.height_at(p) + 8.0) / 10.0, 0.0, 1.0)
				if v > img.get_pixel(x, y).r:
					img.set_pixel(x, y, Color(v, 0, 0))
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/water.gdshader")
	mat.set_shader_parameter("ground_map", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("map_size", map_size)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (map_size + 1600.0)
	# Some subdivision keeps interpolation precise on mobile GPUs.
	plane.subdivide_width = 24
	plane.subdivide_depth = 24
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
