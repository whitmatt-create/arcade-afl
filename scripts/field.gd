extends Node2D
## Draws the oval, its markings and the goal posts with placeholder shapes.

const GRASS := Color(0.2, 0.5, 0.24)
const GRASS_STRIPE := Color(0.18, 0.46, 0.22)
const LINE := Color(1, 1, 1, 0.85)
const OUTSIDE := Color(0.12, 0.3, 0.15)

func _ready() -> void:
	z_index = -10

func _draw() -> void:
	var oval := _ellipse_points(Cfg.FIELD_HALF_LENGTH, Cfg.FIELD_HALF_WIDTH, 96)
	# Apron outside the boundary.
	draw_colored_polygon(_ellipse_points(Cfg.FIELD_HALF_LENGTH + 8, Cfg.FIELD_HALF_WIDTH + 8, 96), OUTSIDE)
	draw_colored_polygon(oval, GRASS)
	# Mowing stripes help show movement speed.
	for i in range(-8, 9, 2):
		var x0 := i * 10.0
		var stripe := PackedVector2Array()
		for p in [Vector2(x0, -70), Vector2(x0 + 10, -70), Vector2(x0 + 10, 70), Vector2(x0, 70)]:
			stripe.append(Cfg.to_screen(p))
		var clipped := Geometry2D.intersect_polygons(stripe, oval)
		for poly in clipped:
			draw_colored_polygon(poly, GRASS_STRIPE)

	# Boundary line.
	var closed := oval.duplicate()
	closed.append(oval[0])
	draw_polyline(closed, LINE, 3.0, true)

	# Centre square, circle and line.
	var h := Cfg.CENTRE_SQUARE / 2.0
	_line_loop([Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)])
	var circle := _ellipse_points(Cfg.CENTRE_CIRCLE_RADIUS, Cfg.CENTRE_CIRCLE_RADIUS, 32)
	circle.append(circle[0])
	draw_polyline(circle, LINE, 2.0, true)
	draw_line(Cfg.to_screen(Vector2(-1.5, 0)), Cfg.to_screen(Vector2(1.5, 0)), LINE, 2.0)

	for side in [-1.0, 1.0]:
		var gx: float = side * Cfg.GOAL_LINE_X
		# Goal square.
		_line_loop([
			Vector2(gx, -Cfg.GOAL_POST_Y), Vector2(gx - side * Cfg.GOAL_SQUARE_DEPTH, -Cfg.GOAL_POST_Y),
			Vector2(gx - side * Cfg.GOAL_SQUARE_DEPTH, Cfg.GOAL_POST_Y), Vector2(gx, Cfg.GOAL_POST_Y)])
		# Goal line between the behind posts.
		draw_line(Cfg.to_screen(Vector2(gx, -Cfg.BEHIND_POST_Y)), Cfg.to_screen(Vector2(gx, Cfg.BEHIND_POST_Y)), LINE, 2.0)
		# 50 m arc, clipped to the oval.
		var arc := PackedVector2Array()
		for i in range(0, 121):
			var a := deg_to_rad(90.0 + i * 1.5) if side > 0 else deg_to_rad(-90.0 + i * 1.5)
			var p := Vector2(gx, 0) + Vector2(cos(a), sin(a)) * Cfg.ARC_RADIUS
			if Cfg.in_oval(p):
				arc.append(Cfg.to_screen(p))
			elif arc.size() > 1:
				draw_polyline(arc, LINE, 2.0, true)
				arc = PackedVector2Array()
		if arc.size() > 1:
			draw_polyline(arc, LINE, 2.0, true)

func _ellipse_points(rx: float, ry: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(Cfg.to_screen(Vector2(cos(a) * rx, sin(a) * ry)))
	return pts

func _line_loop(points: Array) -> void:
	var pts := PackedVector2Array()
	for p in points:
		pts.append(Cfg.to_screen(p))
	pts.append(pts[0])
	draw_polyline(pts, LINE, 2.0, true)
