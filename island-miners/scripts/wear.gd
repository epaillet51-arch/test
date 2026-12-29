class_name Wear
## What the players leave behind on one island: bare ground, paths and craters.
## Drawn into a picture of the island that the ground shader reads:
## red = trodden, green = scorched, blue = height of a crater (half is level).

const SIZE := 256

var material: ShaderMaterial
var _origin: Vector2
var _scale: float
var _image: Image
var _texture: ImageTexture
var _changed := false


func _init(origin: Vector2, span: float) -> void:
	_origin = origin
	_scale = SIZE / span
	_image = Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGB8)
	_image.fill(Color(0, 0, 0.5))
	_texture = ImageTexture.create_from_image(_image)
	material = MeshKit.worn_ground_material()
	material.set_shader_parameter("wear_tex", _texture)
	material.set_shader_parameter("wear_origin", origin)
	material.set_shader_parameter("wear_span", span)
	material.set_shader_parameter("worn", true)


## How trodden or scorched the ground is, 0 to 1.
func at(p: Vector2) -> float:
	var g := Vector2i((p - _origin) * _scale)
	if g.x < 0 or g.y < 0 or g.x >= SIZE or g.y >= SIZE:
		return 0.0
	var c := _image.get_pixelv(g)
	return maxf(c.r, c.g)


## Bare ground around a building. It also levels an old crater.
func clear(p: Vector2, r: float) -> void:
	_each(p, r, func(c: Color, d: float) -> Color:
		var k := clampf((1.0 - d) * 2.2, 0.0, 1.0)
		return Color(maxf(c.r, k), c.g * (1.0 - k), lerpf(c.b, 0.5, k)))


func path(from: Vector2, to: Vector2, world: World) -> void:
	var length := from.distance_to(to)
	var side := (to - from).orthogonal().normalized() * minf(length * 0.09, 4.0)
	var steps := ceili(length / 0.8)
	for i in steps + 1:
		var t := float(i) / steps
		# Nobody walks in a perfectly straight line.
		var p := from.lerp(to, t) + side * sin(t * PI) * sin(t * 5.0 + length)
		if world.height_at(p) > 0.5:
			_each(p, 1.9, func(c: Color, d: float) -> Color: return Color(maxf(c.r, minf((1.0 - d) * 2.0, 0.85)), c.g, c.b))


func crater(p: Vector2, r: float, depth := 1.0) -> void:
	_each(p, r, func(c: Color, d: float) -> Color:
		# A pit with a raised rim at half the radius, and soot around it.
		var pit := -(1.0 - smoothstep(0.0, 0.42, d)) + 0.55 * smoothstep(0.28, 0.48, d) * (1.0 - smoothstep(0.5, 0.75, d))
		return Color(maxf(c.r, 1.0 - smoothstep(0.35, 0.75, d)), maxf(c.g, maxf(1.0 - smoothstep(0.22, 0.42, d), 0.55 * smoothstep(0.55, 0.65, d) * (1.0 - smoothstep(0.65, 1.0, d)))), clampf(c.b + pit * 0.5 * depth, 0.0, 1.0)))


## Hands the picture to the graphics card, if there is something new in it.
func upload() -> void:
	if _changed:
		_texture.update(_image)
		_changed = false


func _each(p: Vector2, r: float, change: Callable) -> void:
	_changed = true
	var mid := (p - _origin) * _scale
	var reach := r * _scale
	for y in range(maxi(int(mid.y - reach), 0), mini(int(mid.y + reach) + 2, SIZE)):
		for x in range(maxi(int(mid.x - reach), 0), mini(int(mid.x + reach) + 2, SIZE)):
			var d := (Vector2(x + 0.5, y + 0.5) - mid).length() / reach
			if d < 1.0:
				_image.set_pixel(x, y, change.call(_image.get_pixel(x, y), d))
