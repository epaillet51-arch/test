class_name ShoreSounds
extends Node3D
## Surf that swells near the coast, and now and then a gull.

const QUIET := -46.0
const LOUD := -11.0

var _surf: AudioStreamPlayer
var _next_gull := 5.0


func _ready() -> void:
	_surf = Sound.make_loop(&"surf", QUIET)
	add_child(_surf)


func follow(p: Vector2, world: World, dt: float) -> void:
	var isl := world.island_near(p, 90.0)
	var level := QUIET
	if isl:
		# Shore distance: at sea from the island's size, on land from the height.
		var h := world.height_at(p)
		var away := maxf(p.distance_to(isl.center) - isl.radius * 0.9, 0.0) if h < 0.0 else h * 6.0
		level = lerpf(LOUD, QUIET, clampf(away / 75.0, 0.0, 1.0))
		_next_gull -= dt
		if _next_gull < 0.0:
			_next_gull = randf_range(7.0, 22.0)
			var angle := randf() * TAU
			position = Vector3(p.x + cos(angle) * 35.0, 25.0, p.y + sin(angle) * 35.0)
			Sound.play_at(self, &"gull", randf_range(-14.0, -6.0), randf_range(0.88, 1.12))
	_surf.volume_db = lerpf(_surf.volume_db, level, 1.0 - exp(-1.5 * dt))
