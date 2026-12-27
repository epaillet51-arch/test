class_name Explosion
## A burst of fire and smoke with a bang, which cleans up after itself.


static func spawn(parent: Node3D, at: Vector3, size: float) -> void:
	if not parent.is_inside_tree():
		return
	_burst(parent, at, size, Color("ffb02e"), 14, 7.0, 0.6, 1.5)
	_burst(parent, at, size, Color("4a4d50"), 16, 4.0, 1.4, 0.0)
	var marker := Node3D.new()
	marker.position = at
	parent.add_child(marker)
	Sound.play_at(marker, &"explosion", 0.0 if size < 1.5 else 5.0)
	marker.queue_free()


static func shrink_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0))
	return c


static func _burst(parent: Node3D, at: Vector3, size: float, color: Color, amount: int, speed: float, life: float, glow: float) -> void:
	var p := CPUParticles3D.new()
	var m := SphereMesh.new()
	m.radius = 0.8 * size
	m.height = 1.6 * size
	m.radial_segments = 6
	m.rings = 3
	p.mesh = m
	p.material_override = MeshKit.material(color, glow)
	p.position = at
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = speed * 0.4 * size
	p.initial_velocity_max = speed * size
	p.gravity = Vector3(0, -3, 0)
	p.scale_amount_min = 0.4
	p.scale_amount_curve = shrink_curve()
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
