class_name Vehicle
extends Node3D
## Amphibious truck. Whoever controls it sets `throttle` and `steer` (-1..1);
## Game calls step(). On land it follows the terrain, at sea it floats.

const RADIUS := 2.0
const LAND_SPEED := 17.0
const WATER_SPEED := 14.0
const FLOAT_HEIGHT := -0.55
const ACCELERATION := 16.0
const TURN_RATE := 2.1

var faction: Faction
var throttle := 0.0
var steer := 0.0
var speed := 0.0
var yaw := 0.0
var speed_boost := 1.0
var afloat := false

## Where the host says this truck is. Only used on a LAN replica.
var _net_target := Vector2.INF
var _net_yaw := 0.0
var _net_speed := 0.0

var _normal := Vector3.UP
var _time := 0.0
var _wheels: Array[Node3D] = []
var _wheel_drop := 0.0
var _propeller: Node3D
var _wake: CPUParticles3D
var _engine: AudioStreamPlayer3D
var _revs := 0.0


func setup(f: Faction) -> void:
	faction = f
	_build_model()
	_engine = Sound.make_loop_3d(&"engine")
	add_child(_engine)
	if f.is_human and not f.is_player:
		_make_name_tag()


func ground_pos() -> Vector2:
	return Vector2(position.x, position.z)


func forward() -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


func place(p: Vector2, look_at_point: Vector2, world: World) -> void:
	position = Vector3(p.x, 0, p.y)
	var d := look_at_point - p
	yaw = atan2(-d.x, -d.y)
	step(0.0, world, [])


## Takes in a position report from the host.
func set_net_target(p: Vector2, target_yaw: float, target_speed: float) -> void:
	if _net_target == Vector2.INF or p.distance_to(ground_pos()) > 12.0:
		position = Vector3(p.x, position.y, p.y)
		yaw = target_yaw
		speed = target_speed
	_net_target = p
	_net_yaw = target_yaw
	_net_speed = target_speed


## Eases towards the reported position. The local truck is corrected more
## gently, because it reacts to its driver before the host has heard of it.
func _follow_net(dt: float) -> void:
	if _net_target == Vector2.INF:
		return
	_net_target += forward() * _net_speed * dt
	var k := 1.0 - exp((-2.5 if faction.is_player else -8.0) * dt)
	var p := ground_pos().lerp(_net_target, k)
	position = Vector3(p.x, position.y, p.y)
	yaw = lerp_angle(yaw, _net_yaw, k)
	speed = lerpf(speed, _net_speed, k)


## Takes the truck out of the game.
func retire() -> void:
	visible = false
	_engine.stop()


func step(dt: float, world: World, others: Array[Vehicle]) -> void:
	_time += dt
	_follow_net(dt)
	var p := ground_pos()
	var fwd := forward()
	var ground := world.height_at(p)

	var top := (WATER_SPEED if afloat else LAND_SPEED) * speed_boost
	# Climbing costs speed, but never so much that a hill is impassable.
	var climb := clampf(-_normal.dot(Vector3(fwd.x, 0, fwd.y)) * signf(speed), 0.0, 1.0)
	top *= 1.0 - 0.6 * climb
	var wanted := clampf(throttle, -0.5, 1.0) * top
	speed = move_toward(speed, wanted, ACCELERATION * dt)
	yaw = wrapf(yaw - clampf(steer, -1.0, 1.0) * TURN_RATE * dt, -PI, PI)
	p += forward() * speed * dt

	p = _push_out(p, world, others)
	p = p.limit_length(world.bounds + 130.0)

	ground = world.height_at(p)
	var bob := sin(_time * 1.9) * 0.09
	var was_afloat := afloat
	afloat = ground < FLOAT_HEIGHT
	if afloat and not was_afloat and dt > 0.0 and absf(speed) > 4.0:
		Sound.play_at(self, &"splash", -4.0)
	var y := maxf(ground, FLOAT_HEIGHT + bob)
	var target_normal := world.normal_at(p)
	if afloat:
		target_normal = Vector3(sin(_time * 1.3) * 0.03, 1.0, cos(_time * 1.7) * 0.03).normalized()
	_normal = _normal.lerp(target_normal, 1.0 - exp(-10.0 * dt)).normalized() if dt > 0.0 else target_normal
	position = Vector3(p.x, y, p.y)
	fwd = forward()
	var z_axis := -(Vector3(fwd.x, 0, fwd.y).slide(_normal).normalized())
	# The bow lifts a little when speeding across the water.
	basis = Basis(_normal.cross(z_axis), _normal, z_axis)
	if afloat:
		basis = basis.rotated(basis.x, clampf(speed / WATER_SPEED, 0.0, 1.0) * 0.09)
	_animate(dt)


func _push_out(p: Vector2, world: World, others: Array[Vehicle]) -> Vector2:
	var isl := world.island_near(p, 25.0)
	if isl:
		for b in isl.buildings:
			p = _separate(p, Vector2(b.position.x, b.position.z), RADIUS + Building.RADIUS)
	for v in others:
		if v != self:
			p = _separate(p, v.ground_pos(), RADIUS * 2.0)
	return p


func _separate(p: Vector2, other: Vector2, min_dist: float) -> Vector2:
	var d := p - other
	var dist := d.length()
	if dist >= min_dist:
		return p
	# Dead centre has no direction: pick the side we are facing away from.
	return other + (d / dist if dist > 0.01 else -forward()) * min_dist


func _animate(dt: float) -> void:
	_wheel_drop = move_toward(_wheel_drop, 0.55 if afloat else 0.0, dt * 2.0)
	for w in _wheels:
		w.position.y = 0.6 + _wheel_drop
		w.rotate_object_local(Vector3.RIGHT, -speed * dt / 0.6)
	_propeller.rotate_object_local(Vector3.FORWARD, (speed * dt * 2.0) if afloat else 0.0)
	_wake.emitting = afloat and absf(speed) > 2.0
	# Revs follow both the pedal and the actual speed.
	var effort := clampf(absf(speed) / LAND_SPEED * 0.75 + absf(throttle) * 0.25, 0.0, 1.0)
	_revs = lerpf(_revs, effort, 1.0 - exp(-6.0 * dt))
	_engine.pitch_scale = (0.7 if afloat else 0.8) + _revs * 0.9
	_engine.volume_db = lerpf(-20.0, -9.0, _revs) - (0.0 if faction.is_player else 3.0)


func _build_model() -> void:
	var c := faction.color
	var dark := Color("2b3036")
	# Hull with a pointed bow (front is -Z).
	MeshKit.box(self, Vector3(2.3, 0.9, 3.8), c, Vector3(0, 1.15, 0.5))
	var bow := MeshKit.prism(self, Vector3(2.3, 1.5, 0.9), c, Vector3(0, 1.15, -2.15), Vector3(-90, 0, 0))
	bow.name = "Bow"
	MeshKit.box(self, Vector3(2.6, 0.22, 4.0), Color("f0ede4"), Vector3(0, 1.65, 0.45))
	# Cabin.
	MeshKit.box(self, Vector3(1.8, 1.0, 1.5), c.lightened(0.15), Vector3(0, 2.2, -0.3))
	MeshKit.box(self, Vector3(1.84, 0.5, 1.1), dark, Vector3(0, 2.35, -0.3))
	MeshKit.box(self, Vector3(1.5, 0.5, 1.54), dark, Vector3(0, 2.35, -0.3))
	# Cargo of ore, exhaust and lamps.
	MeshKit.box(self, Vector3(1.7, 0.5, 1.5), dark, Vector3(0, 1.95, 1.45))
	MeshKit.cylinder(self, 0.7, 0.2, 0.5, Color("ffc23a"), Vector3(0, 2.35, 1.45), Vector3.ZERO, 6)
	MeshKit.cylinder(self, 0.09, 0.09, 1.3, dark, Vector3(0.8, 2.5, 0.65))
	for x in [-0.6, 0.6]:
		var lamp := MeshKit.box(self, Vector3(0.3, 0.2, 0.1), Color.WHITE, Vector3(x, 1.88, -1.6))
		lamp.material_override = MeshKit.material(Color("fff3c4"), 1.0)
	for x in [-1.25, 1.25]:
		for z in [-1.2, 0.5, 2.0]:
			var w := Node3D.new()
			w.position = Vector3(x, 0.6, z)
			add_child(w)
			MeshKit.cylinder(w, 0.6, 0.6, 0.45, dark, Vector3.ZERO, Vector3(0, 0, 90), 10)
			MeshKit.box(w, Vector3(0.5, 0.75, 0.2), Color("c9c5bb"), Vector3.ZERO)
			_wheels.append(w)
	_propeller = Node3D.new()
	_propeller.position = Vector3(0, 0.75, 2.6)
	add_child(_propeller)
	MeshKit.box(_propeller, Vector3(1.0, 0.18, 0.08), Color("d8b15a"), Vector3.ZERO)
	MeshKit.box(_propeller, Vector3(0.18, 1.0, 0.08), Color("d8b15a"), Vector3.ZERO)
	_build_wake()


func _make_name_tag() -> void:
	var l := Label3D.new()
	l.text = faction.name
	l.modulate = faction.color.lightened(0.35)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 48
	l.outline_size = 14
	l.pixel_size = 0.03
	l.position.y = 4.6
	add_child(l)


func _build_wake() -> void:
	_wake = CPUParticles3D.new()
	_wake.position = Vector3(0, 0.65, 2.4)
	_wake.amount = 28
	_wake.lifetime = 1.3
	_wake.emitting = false
	_wake.local_coords = false
	_wake.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_wake.emission_box_extents = Vector3(1.0, 0.05, 0.2)
	_wake.direction = Vector3(0, 0.4, 1)
	_wake.spread = 35.0
	_wake.initial_velocity_min = 0.6
	_wake.initial_velocity_max = 2.0
	_wake.gravity = Vector3.ZERO
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(0.4, 1.0))
	curve.add_point(Vector2(1, 0.0))
	_wake.scale_amount_curve = curve
	var m := SphereMesh.new()
	m.radius = 0.4
	m.height = 0.3
	m.radial_segments = 6
	m.rings = 3
	_wake.mesh = m
	_wake.material_override = MeshKit.material(Color("eaf8fb"))
	add_child(_wake)
