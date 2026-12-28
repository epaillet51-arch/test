class_name Minimap
extends Control
## North-up map: island size, ore level, owner colour and every truck.

var game: Game


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_style_box(UIKit.box(UIKit.PANEL), Rect2(Vector2.ZERO, size))
	if game == null:
		return
	var k := (size.x * 0.5 - 6.0) / (game.world.bounds + 85.0)
	var mid := size * 0.5
	var font := get_theme_default_font()
	# Lines to the neighbours that your guns reach, and to those of the island
	# you are at, to show what a gun there would reach.
	draw_circle(mid, game.world.volcano.radius * k, Color("4a4340"))
	draw_circle(mid, game.world.volcano.radius * k * 0.4, Color("ff7a1c"))
	var here := game.world.island_near(game.player.vehicle.ground_pos(), 14.0)
	for isl in game.world.islands:
		var armed := isl.faction == game.player and isl.count_of(BuildingTypes.ARTILLERY) > 0
		if armed or isl == here:
			var ink := Color(game.player.color.lightened(0.4), 0.9) if armed else Color(1, 1, 1, 0.3)
			for other in isl.neighbours:
				draw_line(mid + isl.center * k, mid + other.center * k, ink, 2.0, true)
	for isl in game.world.islands:
		var p := mid + isl.center * k
		var r := maxf(isl.radius * k * 1.15, 8.0)
		var col := isl.faction.color if isl.faction else Color("7f9a86")
		draw_circle(p, r, col)
		var ink := Color("10202a") if col.get_luminance() > 0.35 else Color.WHITE
		draw_string(font, p + Vector2(-10, 6), str(isl.level), HORIZONTAL_ALIGNMENT_CENTER, 20, 16, ink)
	for v in game.vehicles:
		_arrow(mid + v.ground_pos().limit_length(game.world.bounds + 80.0) * k, v.yaw, v.faction)


func _arrow(p: Vector2, yaw: float, f: Faction) -> void:
	var s := 9.0 if f.is_player else 6.0
	var pts := PackedVector2Array([Vector2(0, -s), Vector2(s * 0.7, s * 0.8), Vector2(-s * 0.7, s * 0.8)])
	pts = Transform2D(-yaw, p) * pts
	draw_colored_polygon(pts, f.color)
	pts.append(pts[0])
	draw_polyline(pts, Color.WHITE if f.is_player else Color("10202a"), 2.0, true)
