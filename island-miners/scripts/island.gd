class_name Island
extends Node3D
## One island: terrain grid, ore level, ownership and the buildings on it.

const CELL := 3.5
const SEA_FLOOR := -8.0
const MAX_LEVEL := 5
## Ground whose normal points up less than this is rock: no building there.
const STEEP := 0.83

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
## How many buildings fit on the island, not counting artillery.
var slots: int
var faction: Faction = null
var buildings: Array[Building] = []
## Islands with no other island in between. Artillery reaches only these.
var neighbours: Array[Island] = []

var _n: int
var _origin: Vector2
var _heights: PackedFloat32Array
var _label: Label3D
var _flag: Node3D
var _props: Array[MultiMeshInstance3D] = []


## `terrain_seed` alone decides the hills and trees, so every device in a LAN
## match grows the same island.
func setup(i: int, c: Vector2, r: float, lvl: int, terrain_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = terrain_seed
	display_name = NAMES[i % NAMES.size()]
	center = c
	radius = r
	level = lvl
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


## Removes trees and crystals that stand where a building goes.
func clear_props(p: Vector2, r: float) -> void:
	for mmi in _props:
		var mm := mmi.multimesh
		for i in mm.instance_count:
			var t := mm.get_instance_transform(i)
			if (Vector2(t.origin.x, t.origin.z) + center).distance_to(p) < r:
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), t.origin - Vector3(0, 50, 0)))


func _make_heights(rng: RandomNumberGenerator) -> void:
	_n = ceili(radius * 1.75 * 2.0 / CELL) + 1
	_origin = center - Vector2.ONE * (_n - 1) * CELL * 0.5
	_heights.resize(_n * _n)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.0175
	noise.fractal_octaves = 3
	var peak := radius * rng.randf_range(0.14, 0.21)
	for z in _n:
		for x in _n:
			var p := _origin + Vector2(x, z) * CELL
			var bump := noise.get_noise_2dv(p)
			var t := 1.0 - (p.distance_to(center) / radius) + bump * 0.3
			var h: float
			if t > 0.0:
				# Gentle beach first, then the hill.
				h = t * 5.0 + peak * smoothstep(0.1, 1.0, t) + bump * 4.0 * smoothstep(0.15, 0.5, t)
			else:
				h = t * 28.0
			_heights[z * _n + x] = maxf(h, SEA_FLOOR)


func _make_mesh() -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for z in _n - 1:
		for x in _n - 1:
			var a := _vertex(x, z)
			var b := _vertex(x + 1, z)
			var c := _vertex(x + 1, z + 1)
			var d := _vertex(x, z + 1)
			_triangle(verts, normals, colors, a, b, c)
			_triangle(verts, normals, colors, a, c, d)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)


func _vertex(x: int, z: int) -> Vector3:
	var p := _origin + Vector2(x, z) * CELL - center
	return Vector3(p.x, _heights[z * _n + x], p.y)


func _triangle(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, a: Vector3, b: Vector3, c: Vector3) -> void:
	# The deep sea floor is hidden by the water, so skip it.
	if maxf(a.y, maxf(b.y, c.y)) < -6.5:
		return
	var n := (c - a).cross(b - a).normalized()
	var h := (a.y + b.y + c.y) / 3.0
	var col := _ground_color(a, h, n)
	# Small per-face variation gives the faceted look.
	col = col.lightened(0.07 * absf(sin(a.x * 12.9 + a.z * 78.2)))
	for v in [a, b, c]:
		verts.append(v)
		normals.append(n)
		colors.append(col)


## Colour of a terrain face with corner `corner`, mean height and normal.
func _ground_color(_corner: Vector3, h: float, n: Vector3) -> Color:
	if h < 1.1:
		return Color("ecd59a")
	if n.y < STEEP:
		return Color("9a8f80")
	return Color("8fc25a").lerp(Color("4c9150"), clampf((h - 1.0) / 7.0, 0, 1))


func _make_props(rng: RandomNumberGenerator) -> void:
	var trunk := MeshKit.cylinder_mesh(0.22, 0.15, 1.6, 5)
	var leaves := MeshKit.cylinder_mesh(1.25, 0.0, 3.0, 6)
	var trees: Array[Transform3D] = []
	for i in int(radius * 1.1):
		_try_prop(trees, rng, 1.6, Vector2(0.8, 1.4))
	_multimesh(trunk, Color("7a5535"), trees, Vector3(0, 0.7, 0))
	_multimesh(leaves, Color("2f7d4a"), trees, Vector3(0, 2.9, 0))
	# The richer the island, the more ore crystals you can see from afar.
	var crystals: Array[Transform3D] = []
	for i in level * 12:
		_try_prop(crystals, rng, 0.9, Vector2(0.6, 1.4))
	_multimesh(MeshKit.cylinder_mesh(0.55, 0.0, 2.2, 5), Color("ffc23a"), crystals, Vector3(0, 0.8, 0), 0.35)


func _try_prop(out: Array[Transform3D], rng: RandomNumberGenerator, min_h: float, size: Vector2) -> void:
	for attempt in 12:
		var p := center + Vector2.from_angle(rng.randf() * TAU) * radius * sqrt(rng.randf())
		var h := height_at(p)
		if h > min_h:
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(size.x, size.y))
			out.append(Transform3D(b, Vector3(p.x - center.x, h, p.y - center.y)))
			return


func _multimesh(mesh: Mesh, color: Color, places: Array[Transform3D], offset: Vector3, glow := 0.0) -> void:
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
	mmi.material_override = MeshKit.material(color, glow)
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
