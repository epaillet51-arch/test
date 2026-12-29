class_name World
extends Node3D
## Lays out and builds the archipelago and answers terrain questions about it.

const SEA_FLOOR := Island.SEA_FLOOR
const MAP_RESOLUTION := 640

var islands: Array[Island] = []
var volcano: Volcano
## Distance from the origin that contains every island.
var bounds: float = 0.0
## The first islands in the list are the competitors' starting islands.
var start_count: int = 0


static func island_total(competitors: int) -> int:
	return 6 + 3 * competitors


## Decides where the islands go. The result holds only plain values, so a LAN
## host can send it to the other players: {"bounds", "starts", "volcano",
## "islands"}, with each island as [center, radius, ore level, terrain seed] and
## the volcano as its terrain seed.
static func make_layout(world_seed: int, competitors: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	var total := island_total(competitors)
	var layout := {"bounds": 150.0 * sqrt(total), "starts": competitors, "volcano": rng.randi(), "islands": []}

	# Equal starting islands, evenly spread on a circle.
	var spin := rng.randf() * TAU
	for i in competitors:
		var c := Vector2.from_angle(spin + TAU * i / competitors) * float(layout.bounds) * 0.62
		layout.islands.append([c, 56.0, 2, rng.randi()])

	# One rich island for certain, then a random mix that leans towards poor.
	var levels: Array[int] = [5]
	while levels.size() < total - competitors:
		levels.append(rng.rand_weighted(PackedFloat32Array([30, 26, 20, 14, 10])) + 1)
	for lvl in levels:
		_place_somewhere(layout, lvl, rng)
	return layout


static func _place_somewhere(layout: Dictionary, lvl: int, rng: RandomNumberGenerator) -> void:
	var r := rng.randf_range(48.0, 76.0)
	while true:
		for attempt in 60:
			var c := Vector2.from_angle(rng.randf() * TAU) * float(layout.bounds) * sqrt(rng.randf())
			if _is_clear(layout, c, r):
				layout.islands.append([c, r, lvl, rng.randi()])
				return
		# Too crowded: widen the map a little and try again.
		layout.bounds *= 1.06


static func _is_clear(layout: Dictionary, c: Vector2, r: float) -> bool:
	if c.length() < (r + Volcano.RADIUS_ON_MAP) * 1.2 + 44.0:
		return false
	for isl: Array in layout.islands:
		if c.distance_to(isl[0]) < (r + float(isl[1])) * 1.3 + 44.0:
			return false
	return true


func build(layout: Dictionary) -> void:
	bounds = layout.bounds
	start_count = layout.starts
	volcano = Volcano.new()
	volcano.setup(0, Vector2.ZERO, Volcano.RADIUS_ON_MAP, 0, layout.volcano)
	add_child(volcano)
	for data: Array in layout.islands:
		var isl := Island.new()
		isl.setup(islands.size(), data[0], data[1], data[2], data[3], islands.size() < start_count)
		add_child(isl)
		islands.append(isl)
	_link_neighbours()
	_make_water()


## Two islands are neighbours when the circle that has them at opposite ends
## holds no other island's centre, and the volcano is not in the way either.
func _link_neighbours() -> void:
	for a in islands:
		for b in islands:
			if a == b:
				continue
			var mid := (a.center + b.center) * 0.5
			var reach := a.center.distance_to(b.center) * 0.5
			if not islands.any(func(o: Island) -> bool: return o != a and o != b and o.center.distance_to(mid) < reach):
				if Geometry2D.get_closest_point_to_segment(Vector2.ZERO, a.center, b.center).length() > volcano.radius:
					a.neighbours.append(b)
	# Whoever is cut off by the volcano gets the closest island.
	for a in islands:
		if a.neighbours.is_empty():
			var closest: Island = null
			for b in islands:
				if b != a and (closest == null or b.center.distance_to(a.center) < closest.center.distance_to(a.center)):
					closest = b
			a.neighbours.append(closest)
			closest.neighbours.append(a)


## Where to steer when going from one place to another: straight ahead, or past
## the volcano if that is in the way.
func waypoint(from: Vector2, to: Vector2) -> Vector2:
	var keep_out := volcano.radius * 1.15
	var closest := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, from, to)
	if closest.length() >= keep_out or from.length() < keep_out:
		return to
	var side := closest.normalized() if closest.length() > 0.5 else (to - from).orthogonal().normalized()
	return side * keep_out * 1.15


func height_at(p: Vector2) -> float:
	var h := volcano.height_at(p)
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


func _make_water() -> void:
	var map_size := (bounds + 140.0) * 2.0
	var img := Image.create_empty(MAP_RESOLUTION, MAP_RESOLUTION, false, Image.FORMAT_R8)
	img.fill(Color.BLACK)
	var px := map_size / MAP_RESOLUTION
	var land: Array[Island] = [volcano]
	land.append_array(islands)
	for isl in land:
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
	plane.size = Vector2.ONE * (map_size + 3000.0)
	# Some subdivision keeps interpolation precise on mobile GPUs.
	plane.subdivide_width = 40
	plane.subdivide_depth = 40
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
