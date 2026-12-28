class_name Shell
extends Node3D
## An artillery shell or volcanic fireball in flight. Game moves it and handles
## the hit.

const SPEED := 80.0

var target_id: int
var damage: float
var is_fireball: bool

var _from: Vector3
var _to: Vector3
var _duration: float
var _age := 0.0


func setup(from: Vector3, to: Vector3, id: int, hit: float, fireball := false) -> void:
	target_id = id
	damage = hit
	is_fireball = fireball
	var size := 4.0 if fireball else 1.0
	_from = from
	_to = to
	_duration = maxf(from.distance_to(to) / SPEED, 0.6)
	position = from
	var ball := SphereMesh.new()
	ball.radius = 0.55 * size
	ball.height = 1.1 * size
	ball.radial_segments = 8
	ball.rings = 4
	var body := MeshKit.add(self, ball, Color("22272b"), Vector3.ZERO)
	if fireball:
		body.material_override = MeshKit.material(Color("ff7a1c"), 2.0)
	var smoke := CPUParticles3D.new()
	smoke.amount = 40 if fireball else 24
	smoke.lifetime = 0.9
	smoke.local_coords = false
	smoke.gravity = Vector3.ZERO
	smoke.initial_velocity_max = 0.4
	smoke.scale_amount_curve = Explosion.shrink_curve()
	smoke.mesh = ball
	smoke.material_override = MeshKit.material(Color("e0571a"), 0.8) if fireball else MeshKit.material(Color("dfe3e4"))
	add_child(smoke)


## Moves along an arc. Returns true on arrival.
func step(dt: float) -> bool:
	_age += dt
	var part := minf(_age / _duration, 1.0)
	var arc := _from.distance_to(_to) * 0.28
	position = _from.lerp(_to, part) + Vector3.UP * arc * 4.0 * part * (1.0 - part)
	return part >= 1.0
