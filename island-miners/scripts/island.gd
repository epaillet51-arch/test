class_name Island
extends Node3D
## One island: terrain grid, ore level, ownership and the buildings on it.

## The lie of the land. Starting islands are always HILLS, to keep it fair.
enum Kind { HILLS, SAND, RIDGE, CLIFF, ATOLL }

const KIND_ODDS: Array[float] = [28.0, 20.0, 20.0, 20.0, 12.0]
const CELL := 3.5
const SEA_FLOOR := -8.0
const MAX_LEVEL := 5
## Ground whose normal points up less than this is rock: no building there.
const STEEP := 0.83

## Beyond this distance plants switch to their simple mesh. The second number is
## for low graphics.
const DETAIL_RANGE: Array[float] = [170.0, 70.0]
## Bushes and boulders aren't drawn beyond this distance.
const SMALL_RANGE := 330.0

const NAMES: Array[String] = [
	"Anchor Rock", "Birch Cay", "Cinder Isle", "Driftwood", "Ember Key", "Foxtail",
	"Gull's Rest", "Harrow", "Ironhead", "Juniper", "Kestrel", "Lantern Isle",
	"Marrow Cay", "Northfall", "Osprey", "Pebble Key", "Quarry Isle", "Redsand",
	"Saltmarsh", "Thistle", "Umber Rock", "Vantage", "Whalebone", "Yarrow",
]

var display_name: String
var center: Vector2
var radius: float
## Richness of the ore, 1 (poor) to 5 (rich). Mines here earn in proportion.
var level: int
var kind: Kind
## How many buildings fit on the island, not counting artillery.
var slots: int
var faction: Faction = null
var buildings: Array[Building] = []
## Islands with no other island in between. Artillery reaches only these.
var neighbours: Array[Island] = []

var _n: int
var _origin: Vector2
var _heights: PackedFloat32Array
var _mixes: PackedColorArray
var _label: Label3D
var _ground: MeshInstance3D
var _wear: Wear
var _flag: Node3D
var _props: Array[MultiMeshInstance3D] = []


## `terrain_seed` alone decides the hills and trees, so every device in a LAN
## match grows the same island.
func setup(i: int, c: Vector2, r: float, lvl: int, terrain_seed: int, is_start := false) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = terrain_seed
	display_name = NAMES[i % NAMES.size()]
	center = c
	radius = r
	level = lvl
	kind = Kind.HILLS if is_start else rng.rand_weighted(PackedFloat32Array(KIND_ODDS)) as Kind
	slots = clampi(roundi(r / 8.5), 6, 9)
	position = Vector3(c.x, 0, c.y)
	_make_heights(rng)
	_make_mesh()
	_make_props(rng)
	_make_label()


## Terrain height at a world position. Matches the rendered triangles exactly.
func height_at(p: Vector2) -> float:
	var g := (p - _origin) / CELL
	var x := floori(g.x)
	var z := floori(g.y)
	if x < 0 or z < 0 or x >= _n - 1 or z >= _n - 1:
		return SEA_FLOOR
	var fx := g.x - x
	var fz := g.y - z
	var i := z * _n + x
	var h00 := _heights[i]
	var h11 := _heights[i + _n + 1]
	if fx > fz:
		var h10 := _heights[i + 1]
		return h00 + (h10 - h00) * fx + (h11 - h10) * fz
	var h01 := _heights[i + _n]
	return h00 + (h11 - h01) * fx + (h01 - h00) * fz


## For the grass: crest and barren as in the ground shader, and the slope.
func ground_info(p: Vector2) -> Color:
	var g := ((p - _origin) / CELL).round()
	var x := clampi(int(g.x), 0, _n - 1)
	var z := clampi(int(g.y), 0, _n - 1)
	var m := _mixes[z * _n + x]
	return Color(m.r, m.g, 1.0 - _normal(x, z).y)


## Trodden ground, paths and craters. Made when something first happens here.
func wear() -> Wear:
	if _wear == null:
		_wear = Wear.new(_origin, (_n - 1) * CELL)
		_ground.material_override = _wear.material
	return _wear


func is_worn(p: Vector2) -> bool:
	return _wear != null and _wear.at(p) > 0.3


## Bare ground at a new building, and a path to the closest other one.
func wear_in(b: Building, world: World) -> void:
	wear().clear(b.ground_pos(), 8.5 if b.type == BuildingTypes.MINE else 6.0)
	var closest: Building = null
	for o in buildings:
		if o != b and (closest == null or o.ground_pos().distance_to(b.ground_pos()) < closest.ground_pos().distance_to(b.ground_pos())):
			closest = o
	if closest:
		_wear.path(b.ground_pos(), closest.ground_pos(), world)
	_wear.upload()


## Half the side of the square covered by the terrain grid.
func extent() -> float:
	return _n * CELL * 0.5


func count_of(type: StringName) -> int:
	var n := 0
	for b in buildings:
		if b.type == type:
			n += 1
	return n


## Buildings that take up room. Guns don't, so a full island can still attack.
func used_slots() -> int:
	return buildings.size() - count_of(BuildingTypes.ARTILLERY)


func has_free_slot(type: StringName) -> bool:
	return type == BuildingTypes.ARTILLERY or used_slots() < slots


## What one mine earns here per second, including the island's boosts.
func mine_rate() -> float:
	return level * float(BuildingTypes.DATA[BuildingTypes.MINE].ore_per_level) * boost()


func boost() -> float:
	var b := 1.0
	for bld in buildings:
		b += float(BuildingTypes.DATA[bld.type].get("island_boost", 0.0))
	return b


## Total resources per second from this island.
func output() -> float:
	return count_of(BuildingTypes.MINE) * mine_rate()


func claim(f: Faction) -> void:
	faction = f
	f.island_count += 1
	f.has_settled = true
	_label.text = "%s\n%s  ·  Ore %d" % [display_name, f.name, level]
	_label.modulate = f.color.lightened(0.35)
	_flag = Node3D.new()
	var peak := _peak()
	_flag.position = Vector3(peak.x - center.x, height_at(peak), peak.y - center.y)
	add_child(_flag)
	MeshKit.cylinder(_flag, 0.2, 0.14, 15.0, Color("e8e4da"), Vector3(0, 7.5, 0))
	MeshKit.box(_flag, Vector3(5.4, 3.0, 0.16), f.color, Vector3(2.9, 13.2, 0))


## Everything on the island is gone: anyone may claim it again.
func make_neutral() -> void:
	faction.island_count -= 1
	faction = null
	_show_unclaimed()
	_flag.queue_free()
	_flag = null


## Removes trees and ore that stand where a building goes.
func clear_props(p: Vector2, r: float) -> void:
	for mmi in _props:
		var mm := mmi.multimesh
		for i in mm.instance_count:
			var t := mm.get_instance_transform(i)
			if (Vector2(t.origin.x, t.origin.z) + center).distance_to(p) < r:
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), t.origin - Vector3(0, 50, 0)))


func _make_heights(rng: RandomNumberGenerator) -> void:
	_n = ceili(radius * 1.75 * 2.0 / CELL) + 1
	_origin = _grid_origin()
	_heights.resize(_n * _n)
	var broad := _noise(rng, 0.0125, 2)
	var fine := _noise(rng, 0.05, 2)
	var gullies := _noise(rng, 0.021, 2)
	var tall := rng.randf_range(0.85, 1.15)
	var axis := Vector2.from_angle(rng.randf() * TAU)
	for z in _n:
		for x in _n:
			var p := _origin + Vector2(x, z) * CELL
			var b := broad.get_noise_2dv(p)
			var f := fine.get_noise_2dv(p)
			# Position from -1 to 1 along and across the axis of the island.
			var u := (p - center).dot(axis) / radius
			var v := (p - center).dot(axis.orthogonal()) / radius
			var d := Vector2(u, v * 1.3).length() if kind == Kind.RIDGE else Vector2(u, v).length()
			# How far inland this is, as a fraction of the radius. The broad
			# noise cuts bays and headlands into the coast.
			var coast := clampf(b * 0.95 + f * 0.13, -0.5, 0.3)
			var t := 1.0 - d + coast
			# Rain has washed gullies into the slopes, down to the shore.
			var crease := 1.0 - smoothstep(0.0, 0.2, absf(gullies.get_noise_2dv(p + Vector2(f, b) * 14.0)))
			var worn := 1.0 - 0.5 * crease * smoothstep(0.12, 0.35, t)
			var h: float
			match kind:
				Kind.SAND:
					h = 1.3 * smoothstep(0.08, 0.4, t) + (1.0 - crease) * 1.1 * smoothstep(0.15, 0.4, t) + f * 0.9 * smoothstep(0.1, 0.3, t)
				Kind.RIDGE:
					var crest := exp(-pow((v + b * 0.35) / 0.3, 2.0)) * (1.0 - smoothstep(0.45, 1.05, absf(u)))
					h = radius * 0.3 * tall * crest * worn * smoothstep(0.06, 0.45, t) + f * 2.5 * smoothstep(0.2, 0.5, t)
				Kind.CLIFF:
					# A tableland: sheer on one side, sloping to a beach on the other.
					var sheer := smoothstep(-0.25, 0.3, u + b * 0.6)
					var rise := lerpf(smoothstep(0.12, 0.95, t), smoothstep(0.0, 0.1, t), sheer)
					h = radius * 0.16 * tall * rise * lerpf(worn, 1.0, sheer * 0.6) + f * 2.0 * smoothstep(0.1, 0.4, t)
				Kind.ATOLL:
					# A ring of low land with one way into the lagoon.
					var gap := 1.0 - smoothstep(0.18, 0.5, absf(Vector2(u, v).angle()))
					t = 0.31 - absf(d - 0.7) + coast * 0.4 - gap * 0.6
					h = 1.4 * smoothstep(0.05, 0.25, t) + f * 0.8 * smoothstep(0.05, 0.2, t)
				_:
					h = radius * 0.2 * tall * smoothstep(0.1, 1.0, t) * worn + b * 5.0 * smoothstep(0.15, 0.5, t) + f * 1.5 * smoothstep(0.2, 0.5, t)
			if t > 0.0:
				# The beach.
				h += minf(t * radius * 0.1, 1.6) + maxf(t - 0.3, 0.0) * 2.0
			else:
				h = _sea_bed(-t / 0.44)
				if kind == Kind.ATOLL and d < 0.7:
					h = maxf(h, -2.2 + f)
			_heights[z * _n + x] = maxf(h, SEA_FLOOR)


## Depth of the bottom, from the shore (0) to where the deep sea begins (1). It
## slopes down ever steeper, without an edge that would show through the water.
static func _sea_bed(out: float) -> float:
	return (SEA_FLOOR - 0.5) * (0.3 * out + 0.7 * out * out)


## Grid corners lie on whole multiples of CELL, for every island alike. So the
## water's depth map can hold exactly these corners.
func _grid_origin() -> Vector2:
	return ((center - Vector2.ONE * (_n - 1) * CELL * 0.5) / CELL).round() * CELL


## Writes the heights into a map of `size` x `size` corners around the origin.
func add_to_map(map: PackedFloat32Array, size: int) -> void:
	var first := Vector2i((_origin / CELL).round()) + Vector2i.ONE * (size >> 1)
	for z in _n:
		var row := (first.y + z) * size + first.x
		for x in _n:
			var h := _heights[z * _n + x]
			if h > SEA_FLOOR and h > map[row + x]:
				map[row + x] = h


static func _noise(rng: RandomNumberGenerator, frequency: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = rng.randi()
	n.frequency = frequency
	n.fractal_octaves = octaves
	return n


func _make_mesh() -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for z in _n:
		for x in _n:
			var v := _vertex(x, z)
			verts.append(v)
			normals.append(_normal(x, z))
			colors.append(_ground_mix(x, z, v))
	for z in _n - 1:
		for x in _n - 1:
			var a := z * _n + x
			var b := a + 1
			var c := a + _n + 1
			var d := a + _n
			# The deep sea floor is hidden by the water, so skip it.
			if maxf(_heights[a], maxf(_heights[b], _heights[c])) > -6.5:
				indices.append_array([a, b, c])
			if maxf(_heights[a], maxf(_heights[c], _heights[d])) > -6.5:
				indices.append_array([a, c, d])
	_mixes = colors
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _ground_material())
	_ground = MeshInstance3D.new()
	_ground.mesh = mesh
	add_child(_ground)


func _ground_material() -> Material:
	return MeshKit.ground_material(false)


func _vertex(x: int, z: int) -> Vector3:
	var p := _origin + Vector2(x, z) * CELL - center
	return Vector3(p.x, _heights[z * _n + x], p.y)


func _normal(x: int, z: int) -> Vector3:
	var west := _heights[z * _n + maxi(x - 1, 0)]
	var east := _heights[z * _n + mini(x + 1, _n - 1)]
	var north := _heights[maxi(z - 1, 0) * _n + x]
	var south := _heights[mini(z + 1, _n - 1) * _n + x]
	return Vector3(west - east, CELL * 2.0, north - south).normalized()


func _normal_at_cell(p: Vector2) -> Vector3:
	var g := ((p - _origin) / CELL).round()
	return _normal(clampi(int(g.x), 0, _n - 1), clampi(int(g.y), 0, _n - 1))


## What the ground shader should know about a vertex, see ground.gdshaderinc.
func _ground_mix(x: int, z: int, v: Vector3) -> Color:
	var around := 0.0
	for o: Vector2i in [Vector2i(-2, 0), Vector2i(2, 0), Vector2i(0, -2), Vector2i(0, 2)]:
		around += _heights[clampi(z + o.y, 0, _n - 1) * _n + clampi(x + o.x, 0, _n - 1)]
	var crest := clampf(0.5 + (v.y - around * 0.25) * 0.3, 0.0, 1.0) if v.y > 0.0 else 0.5
	return Color(crest, 1.0 if kind == Kind.SAND or kind == Kind.ATOLL else 0.0, 0.0)


func _make_props(rng: RandomNumberGenerator) -> void:
	# Woods and clearings instead of an even spread.
	var woods := _noise(rng, 0.022, 2)
	var sandy := kind == Kind.SAND or kind == Kind.ATOLL
	var area := radius * radius / 3600.0
	var palms: Array[Transform3D] = []
	for i in int((55 if sandy else 32) * area):
		_try_prop(palms, rng, Vector2(1.1, 4.0 if sandy else 2.8), Vector2(0.75, 1.25), func(p: Vector2) -> bool: return woods.get_noise_2dv(p * 1.6) > 0.02)
	_plants(&"palm", palms)
	var trees: Array[Transform3D] = []
	for i in int((8 if sandy else 85) * area):
		_try_prop(trees, rng, Vector2(2.7, 99.0), Vector2(0.7, 1.4), func(p: Vector2) -> bool: return woods.get_noise_2dv(p) > 0.0)
	_plants(&"tree", trees)
	var bushes: Array[Transform3D] = []
	for i in int((35 if sandy else 75) * area):
		# Mostly along the edge of the woods.
		_try_prop(bushes, rng, Vector2(2.0, 99.0), Vector2(0.6, 1.5), func(p: Vector2) -> bool: return absf(woods.get_noise_2dv(p)) < 0.13)
	_plants(&"bush", bushes)
	var boulders: Array[Transform3D] = []
	for i in int(26 * area):
		_try_prop(boulders, rng, Vector2(1.5, 99.0), Vector2(0.4, 1.6), func(p: Vector2) -> bool: return _normal_at_cell(p).y < 0.95, 0.72)
	if not boulders.is_empty():
		_multimesh(MeshKit.rock_mesh(), MeshKit.rock_material(), boulders, Vector3.ZERO, SMALL_RANGE)
	# The richer the island, the more ore you can see from afar.
	var ores: Array[Transform3D] = []
	for i in level * 9:
		_try_prop(ores, rng, Vector2(0.9, 99.0), Vector2(0.8, 1.7), func(_p: Vector2) -> bool: return true)
	var near := DETAIL_RANGE[0 if Settings.high_graphics else 1]
	_multimesh(MeshKit.part(&"Ore"), MeshKit.ore_material(), ores, Vector3.DOWN * 0.2, near)
	_multimesh(MeshKit.part(&"OreFar"), MeshKit.ore_material(false), ores, Vector3.DOWN * 0.2, 0.0, near)
	_make_rocks(rng)


func _plants(type: StringName, places: Array[Transform3D]) -> void:
	if places.is_empty():
		return
	var near := DETAIL_RANGE[0 if Settings.high_graphics else 1]
	var far := SMALL_RANGE if type == &"bush" else 0.0
	_multimesh(Foliage.mesh(type, true), Foliage.material(), places, Vector3.ZERO, near)
	_multimesh(Foliage.mesh(type, false), Foliage.material(), places, Vector3.ZERO, far, near)
	# Shadows don't reach that far anyway.
	_props[-1].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Boulders in the surf and on the beach, in loose groups.
func _make_rocks(rng: RandomNumberGenerator) -> void:
	var rocks: Array[Transform3D] = []
	var groups := 10 if kind == Kind.CLIFF or kind == Kind.RIDGE else 5
	for i in groups:
		# Walk inland until the water gets shallow.
		var dir := Vector2.from_angle(rng.randf() * TAU)
		var from := radius * 1.6
		while from > 0.0 and height_at(center + dir * from) < -1.6:
			from -= 1.5
		for k in rng.randi_range(2, 5):
			var p := dir * from + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 7.0)
			var h := height_at(p + center)
			if h < -3.0 or h > 1.0:
				continue
			var size := rng.randf_range(0.5, 1.9)
			var turn := Basis.from_euler(Vector3(rng.randf(), rng.randf() * TAU, rng.randf()) * 0.6)
			var b := Basis(Vector3.UP, rng.randf() * TAU) * turn * Basis.from_scale(Vector3(1.0, rng.randf_range(0.6, 1.1), 0.8) * size)
			rocks.append(Transform3D(b, Vector3(p.x, maxf(h, -0.9) + size * 0.15, p.y)))
	_multimesh(MeshKit.rock_mesh(), MeshKit.rock_material(), rocks, Vector3.ZERO, SMALL_RANGE)


## Tries to find a place with its height within `heights` that `suits`.
func _try_prop(out: Array[Transform3D], rng: RandomNumberGenerator, heights: Vector2, size: Vector2, suits: Callable, steepest := STEEP) -> void:
	for attempt in 12:
		var p := center + Vector2.from_angle(rng.randf() * TAU) * radius * 1.15 * sqrt(rng.randf())
		var h := height_at(p)
		if h > heights.x and h < heights.y and _normal_at_cell(p).y > steepest and suits.call(p):
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(size.x, size.y))
			out.append(Transform3D(b, Vector3(p.x - center.x, h, p.y - center.y)))
			return


## Draws a mesh at all places, from `begin` to `end` metres away (0 = no limit).
func _multimesh(mesh: Mesh, mat: Material, places: Array[Transform3D], offset: Vector3, end := 0.0, begin := 0.0) -> void:
	if places.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = places.size()
	for i in places.size():
		mm.set_instance_transform(i, places[i].translated_local(offset))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.visibility_range_end = end
	mmi.visibility_range_begin = begin
	add_child(mmi)
	_props.append(mmi)


func _make_label() -> void:
	_label = Label3D.new()
	_show_unclaimed()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 64
	_label.outline_size = 18
	_label.pixel_size = 0.075
	_label.position = Vector3(0, height_at(_peak()) + 24.0, 0)
	add_child(_label)


func _peak() -> Vector2:
	var best := 0
	for i in _heights.size():
		if _heights[i] > _heights[best]:
			best = i
	return _origin + Vector2(best % _n, floori(best / float(_n))) * CELL


func _show_unclaimed() -> void:
	_label.text = "%s\nUnclaimed  ·  Ore %d" % [display_name, level]
	_label.modulate = Color.WHITE
