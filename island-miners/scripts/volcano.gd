class_name Volcano
extends Island
## The mountain in the middle of the map. Nobody can build on it. Game decides
## when it erupts; this class is the terrain, the lava and the smoke.

const RADIUS_ON_MAP := 95.0
const HEIGHT := 92.0
## Size of the crater as a fraction of the radius.
const CRATER := 0.17
const CRATER_DEPTH := 12.0

## Selectable activity levels, and for each the average seconds between
## fireballs (0 = never).
const ACTIVITY_NAMES: Array[String] = ["Off", "Low", "Medium", "High"]
const MEAN_INTERVAL: Array[float] = [0.0, 120.0, 60.0, 30.0]

var _streams: Array[float] = []
var _smoke: CPUParticles3D


## Random waiting time until the next fireball, or INF when it is dormant.
static func next_interval(activity: int) -> float:
	var mean := MEAN_INTERVAL[activity]
	return mean * randf_range(0.4, 1.6) if mean > 0.0 else INF


func set_active(active: bool) -> void:
	_smoke.emitting = active


func crater_position() -> Vector3:
	return position + Vector3(0, _rim_height() - CRATER_DEPTH * 0.5, 0)


func _rim_height() -> float:
	return _cone(CRATER)


static func _cone(c: float) -> float:
	return HEIGHT * pow(maxf(1.0 - c, 0.0), 1.7)


func _make_heights(rng: RandomNumberGenerator) -> void:
	_n = ceili(radius * 1.5 * 2.0 / CELL) + 1
	_origin = center - Vector2.ONE * (_n - 1) * CELL * 0.5
	_heights.resize(_n * _n)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.02
	for i in 5:
		_streams.append(TAU * (i + rng.randf_range(0.1, 0.9)) / 5.0)
	for z in _n:
		for x in _n:
			var p := _origin + Vector2(x, z) * CELL
			# The shore is ragged, the crater is round.
			var c := p.distance_to(center) / radius
			c += noise.get_noise_2dv(p) * 0.22 * smoothstep(CRATER, 0.6, c)
			var h := _cone(c) + (1.0 - c) * 4.0 if c < 1.0 else (1.0 - c) * 28.0
			if c < CRATER:
				h -= CRATER_DEPTH * smoothstep(CRATER, CRATER * 0.55, c)
			_heights[z * _n + x] = maxf(h, SEA_FLOOR)


func _ground_color(corner: Vector3, h: float, _normal: Vector3) -> Color:
	if h < 1.4:
		return Color("6d675f")
	var angle := Vector2(corner.x, corner.z).angle()
	for s in _streams:
		# Lava streams that get thinner on their way down.
		var side := absf(wrapf(angle - s + sin(h * 0.12) * 0.12, -PI, PI)) * Vector2(corner.x, corner.z).length()
		if h > 14.0 and side < 1.2 + h * 0.035:
			return Color("ff7a1f").lerp(Color("c93a12"), clampf(1.0 - h / 70.0, 0, 1))
	return Color("5a5550").lerp(Color("35302f"), clampf(h / 60.0, 0, 1))


func _make_props(_rng: RandomNumberGenerator) -> void:
	var lava := MeshKit.cylinder(self, radius * CRATER, radius * CRATER, 0.5, Color.WHITE, Vector3(0, _rim_height() - CRATER_DEPTH * 0.45, 0), Vector3.ZERO, 16)
	lava.material_override = MeshKit.material(Color("ff6a14"), 1.6)
	_smoke = CPUParticles3D.new()
	_smoke.position = Vector3(0, _rim_height(), 0)
	_smoke.amount = 26
	_smoke.lifetime = 9.0
	_smoke.preprocess = 9.0
	_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_smoke.emission_sphere_radius = 6.0
	_smoke.direction = Vector3(0.25, 1, 0.1)
	_smoke.spread = 10.0
	_smoke.gravity = Vector3(0.5, 0, 0.2)
	_smoke.initial_velocity_min = 6.0
	_smoke.initial_velocity_max = 10.0
	_smoke.scale_amount_min = 0.7
	_smoke.scale_amount_max = 1.5
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(0.6, 1.0))
	grow.add_point(Vector2(1, 0.0))
	_smoke.scale_amount_curve = grow
	var puff := SphereMesh.new()
	puff.radius = 7.0
	puff.height = 12.0
	puff.radial_segments = 7
	puff.rings = 4
	_smoke.mesh = puff
	_smoke.material_override = MeshKit.material(Color("6b6764"))
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_smoke)


func _make_label() -> void:
	pass
