class_name Building
extends Node3D
## A placed building. Pure data plus its model; the rules live in Game.

const RADIUS := 3.2
const MAX_HEALTH := 100.0

var type: StringName
var faction: Faction
var island: Island
## Same number on every device in a LAN match.
var id := 0
var health := MAX_HEALTH
## Artillery only: seconds until the next shot.
var reload_left := 0.0

var _spinner: Node3D
var _turret: Node3D
var _health_bar: MeshInstance3D


func setup(t: StringName, f: Faction, i: Island) -> void:
	type = t
	faction = f
	island = i
	_spinner = BuildingModel.build(self, type, f.color)
	_turret = get_node_or_null("Turret")
	reload_left = float(BuildingTypes.DATA[type].get("reload", 0.0))


func ground_pos() -> Vector2:
	return Vector2(position.x, position.z)


func set_health(value: float) -> void:
	health = value
	if _health_bar == null:
		_make_health_bar()
	var part := clampf(health / MAX_HEALTH, 0.02, 1.0)
	_health_bar.scale.x = part
	(_health_bar.material_override as StandardMaterial3D).albedo_color = Color(1, 0.25, 0.2).lerp(Color(0.35, 0.95, 0.4), part)


func aim_at(p: Vector2) -> void:
	if _turret == null or not is_inside_tree():
		return
	var d := p - ground_pos()
	var angle := atan2(-d.x, -d.y) - rotation.y
	var tw := create_tween()
	tw.tween_property(_turret, "rotation:y", lerp_angle(_turret.rotation.y, angle, 1.0), 0.35)


func _make_health_bar() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(5.0, 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	_health_bar = MeshInstance3D.new()
	_health_bar.mesh = quad
	_health_bar.material_override = m
	_health_bar.position.y = 8.6
	_health_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_health_bar)


func _ready() -> void:
	scale = Vector3.ONE * 0.05
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if _spinner:
		_spinner.rotate_object_local(Vector3.FORWARD, delta * 1.6)
