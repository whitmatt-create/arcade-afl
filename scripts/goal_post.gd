extends Node2D
## One goal or behind post. Lives in the y-sorted actor layer so players
## and the ball pass in front of or behind it correctly.

var height_m := 6.0

func setup(field_pos: Vector2, tall: bool) -> void:
	position = Cfg.to_screen(field_pos)
	height_m = 6.0 if tall else 3.5

func _draw() -> void:
	var top := Vector2(0, -height_m * Cfg.HEIGHT_PX_PER_M)
	draw_circle(Vector2.ZERO, 4, Color(0, 0, 0, 0.3))
	draw_line(Vector2.ZERO, top, Color(0.95, 0.95, 0.95), 5.0)
	draw_circle(top, 3.5, Color(0.95, 0.95, 0.95))
