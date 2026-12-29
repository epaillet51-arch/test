class_name Grass
extends MultiMeshInstance3D
## A patch of grass that travels along with the player's truck. Every tuft has a
## fixed place in the world: when the truck moves on, only the tufts that fall
## out of the patch are moved to the other side.

const STEP := 1.15
const SIDE := 52
const REACH := STEP * SIDE * 0.5

var _world: World
var _island: Island
var _first := Vector2i.MAX
var _cells: Array[Vector2i] = []
var _material := ShaderMaterial.new()


func setup(world: World) -> void:
	_world = world
	_material.shader = preload("res://shaders/grass.gdshader")
	_material.set_shader_parameter("atlas", preload("res://textures/foliage.png"))
	_material.set_shader_parameter("variation_tex", preload("res://textures/variation.png"))
	_material.set_shader_parameter("reach", REACH)
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = Foliage.tuft()
	multimesh.instance_count = SIDE * SIDE
	refresh()


## Looks at every tuft again, for when a building came or went.
func refresh() -> void:
	_cells.resize(SIDE * SIDE)
	_cells.fill(Vector2i.MAX)
	_first = Vector2i.MAX


func follow(p: Vector2) -> void:
	_material.set_shader_parameter("middle", Vector3(p.x, 0, p.y))
	custom_aabb = AABB(Vector3(p.x - REACH, -5, p.y - REACH), Vector3(REACH * 2, 60, REACH * 2))
	var isl := _world.island_near(p, REACH + 25.0)
	visible = isl != null
	if isl == null:
		return
	if isl != _island:
		_island = isl
		refresh()
	var first := Vector2i((p / STEP).floor()) - Vector2i.ONE * (SIDE >> 1)
	if first == _first:
		return
	_first = first
	for z in SIDE:
		for x in SIDE:
			var cell := first + Vector2i(x, z)
			var i := posmod(cell.y, SIDE) * SIDE + posmod(cell.x, SIDE)
			if _cells[i] != cell:
				_cells[i] = cell
				_plant(i, cell, isl)


func _plant(i: int, cell: Vector2i, isl: Island) -> void:
	# The cell decides the place, so a tuft returns exactly where it was.
	var dice := hash(cell)
	var p := (Vector2(cell) + Vector2(dice % 101, (dice / 101) % 101) / 101.0) * STEP
	var h := isl.height_at(p)
	var place := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(p.x, -20, p.y))
	if h > 0.9 and _is_free(p, isl):
		var size := 0.75 + (dice / 10201 % 100) * 0.006
		place = Transform3D(Basis(Vector3.UP, (dice / 7 % 628) * 0.01).scaled(Vector3(1.0, size, 1.0)), Vector3(p.x, h - 0.05, p.y))
		multimesh.set_instance_custom_data(i, isl.ground_info(p))
	multimesh.set_instance_transform(i, place)


func _is_free(p: Vector2, isl: Island) -> bool:
	if isl.is_worn(p):
		return false
	for b in isl.buildings:
		if p.distance_squared_to(Vector2(b.position.x, b.position.z)) < 16.0:
			return false
	return true
