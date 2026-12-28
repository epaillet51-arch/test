class_name Shell
extends Node3D
## An artillery shell in flight. Game moves it and handles the hit.

const SPEED := 80.0

var target_id: int

var _from: Vector3
var _to: Vector3
var _duration: float
var _age := 0.0


func setup(from: Vector3, to: Vector3, id: int) -> void:
	target_id = id
	_from = from
	_to = to
	_duration = maxf(from.distance_to(to) / SPEED, 0.6)
	position = from
	var ball := SphereMesh.new()
	ball.radius = 0.55
	ball.height = 1.1
	ball.radial_segments = 8
	ball.rings = 4
	MeshKit.add(self, ball, Color("22272b"), Vector3.ZERO)
	var smoke := CPUParticles3D.new()
	smoke.amount = 24
	smoke.lifetime = 0.9
	smoke.local_coords = false
	smoke.gravity = Vector3.ZERO
	smoke.initial_velocity_max = 0.4
	smoke.scale_amount_curve = Explosion.shrink_curve()
	smoke.mesh = ball
	smoke.material_override = MeshKit.material(Color("dfe3e4"))
	add_child(smoke)


## Moves along an arc. Returns true on arrival.
func step(dt: float) -> bool:
	_age += dt
	var part := minf(_age / _duration, 1.0)
	var arc := _from.distance_to(_to) * 0.28
	position = _from.lerp(_to, part) + Vector3.UP * arc * 4.0 * part * (1.0 - part)
	return part >= 1.0
