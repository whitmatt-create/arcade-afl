class_name Hud
extends Control
## Scoreboard, clock, messages, title card and the off-screen arrow that
## points to each human's player when they leave the screen.

var match_node: Match

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var m := match_node
	if m == null:
		return
	var font := ThemeDB.fallback_font
	var vp := get_viewport_rect().size

	if m.phase == Match.Phase.TITLE:
		_title(font, vp)
		return

	_scoreboard(font, vp)
	_offscreen_arrows(vp)
	_prompts(font, vp)

	if m.message_timer > 0.0:
		_center_text(font, m.message, Vector2(vp.x * 0.5, vp.y * 0.3), 44, Color.WHITE)
	if m.phase == Match.Phase.FULL_TIME:
		var a := m.teams[0]
		var b := m.teams[1]
		var result := "DRAW"
		if a.points() != b.points():
			result = ("%s WIN" % (a.name if a.points() > b.points() else b.name))
		_center_text(font, result, Vector2(vp.x * 0.5, vp.y * 0.42), 32, Color(1, 0.9, 0.3))
		_center_text(font, "Press X / Enter for the title screen", Vector2(vp.x * 0.5, vp.y * 0.52), 18, Color.WHITE)
	if m.paused:
		draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, 0.45))
		_center_text(font, "PAUSED", vp * 0.5, 48, Color.WHITE)

func _scoreboard(font: Font, vp: Vector2) -> void:
	var m := match_node
	var w := 560.0
	var r := Rect2(vp.x * 0.5 - w * 0.5, 8, w, 40)
	draw_rect(r, Color(0, 0, 0, 0.6))
	var a := m.teams[0]
	var b := m.teams[1]
	var left := "%s  %s" % [a.name, a.score_text()]
	var right := "%s  %s" % [b.score_text(), b.name]
	draw_string(font, Vector2(r.position.x + 12, 36), left, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, a.color.lightened(0.35))
	draw_string(font, Vector2(r.end.x - 12 - font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x, 36), right, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, b.color.lightened(0.35))
	var secs := int(ceil(m.clock))
	var clock_text := "Q%d  %d:%02d" % [m.quarter, secs / 60, secs % 60]
	_center_text(font, clock_text, Vector2(vp.x * 0.5, 34), 20, Color.WHITE)
	# Which way each team kicks.
	var arrow_a := "-->" if a.attack_sign > 0 else "<--"
	draw_string(font, Vector2(r.position.x + 12, 64), "%s kicks %s" % [a.name, arrow_a], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.7))

## Button prompts for each human: contests, tackles and the mark's shot clock.
func _prompts(font: Font, vp: Vector2) -> void:
	var m := match_node
	var lines: Array[String] = []
	for t in m.teams:
		var p := t.controlled()
		if p == null:
			continue
		var tag := "P%d: " % p.human
		var near := p.pos.distance_to(m.ball.pos) <= Contest.REACH + 3.0
		if p.held_timer > 0.0:
			lines.append(tag + "TACKLED - Triangle to handball!")
		elif p == m.fk_player:
			var left := m.shot_clock_left()
			if left >= 0.0:
				lines.append(tag + "Aim with the stick, then kick or handball - step sideways to play on  (%.1f s)" % left)
			else:
				lines.append(tag + "Running back to take the kick...")
		elif p == m.fk_man:
			lines.append(tag + "On the mark - don't move toward the kicker")
		elif near and (m.ball.is_ruck_ball() or (m.ball.state == Ball.State.CONTEST and m.contest_ruck)):
			lines.append(tag + "Hold Triangle, release on contact to TAP")
		elif near and (m.ball.is_markable() or m.ball.state == Ball.State.CONTEST):
			lines.append(tag + "Hold X to MARK (+R1 for a SPECCIE) or Triangle to SPOIL - release on contact")
	for i in lines.size():
		_center_text(font, lines[i], Vector2(vp.x * 0.5, vp.y - 24 - i * 24), 17, Color(1, 1, 0.75))

func _offscreen_arrows(vp: Vector2) -> void:
	var xf := get_viewport().get_canvas_transform()
	for t in match_node.teams:
		var p := t.controlled()
		if p == null:
			continue
		var sp: Vector2 = xf * p.global_position
		var margin := 28.0
		var inner := Rect2(Vector2(margin, margin), vp - Vector2(margin, margin) * 2.0)
		if inner.has_point(sp):
			continue
		var centre := vp * 0.5
		var dir := (sp - centre).normalized()
		# Walk from the centre to the screen edge along dir.
		var sx := (inner.size.x * 0.5) / maxf(absf(dir.x), 0.0001)
		var sy := (inner.size.y * 0.5) / maxf(absf(dir.y), 0.0001)
		var tip := centre + dir * minf(sx, sy)
		var col: Color = Match.HUMAN_COLORS[p.human - 1]
		var side := dir.orthogonal() * 12.0
		var tri := PackedVector2Array([tip, tip - dir * 24.0 + side, tip - dir * 24.0 - side])
		draw_colored_polygon(tri, col)
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color.BLACK, 2.0)

func _title(font: Font, vp: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, 0.55))
	_center_text(font, "ARCADE AFL", Vector2(vp.x * 0.5, vp.y * 0.28), 64, Color(1, 0.9, 0.3))
	_center_text(font, "first playable prototype", Vector2(vp.x * 0.5, vp.y * 0.28 + 34), 18, Color(1, 1, 1, 0.7))
	_center_text(font, "X / Enter / J  -  1 player vs CPU", Vector2(vp.x * 0.5, vp.y * 0.5), 24, Color.WHITE)
	_center_text(font, "Triangle / K  -  2 players", Vector2(vp.x * 0.5, vp.y * 0.5 + 36), 24, Color.WHITE)
	var lines := [
		"Left stick: run     R1: sprint (3 s, 10 s recharge)     L1: switch to player nearest the ball",
		"With the ball:  tap X = short kick to nearest teammate in view   hold X = long kick   Triangle = handball",
		"Without it:  hold Square = bump   hold Circle = tackle   ball in the air: X = mark (+R1 speccie), Triangle = spoil / tap",
		"Keyboard P1: WASD, Shift, Q switch, J kick/mark, K handball/spoil, L bump, U tackle",
		"Keyboard P2: arrows, Num0 sprint, Num3 switch, Num1 kick/mark, Num2 handball/spoil, Num4 bump, Num5 tackle",
		"Options / Esc: pause",
	]
	for i in lines.size():
		_center_text(font, lines[i], Vector2(vp.x * 0.5, vp.y * 0.66 + i * 24), 15, Color(1, 1, 1, 0.85))

func _center_text(font: Font, text: String, at: Vector2, size: int, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(font, at - Vector2(w * 0.5 + 2, -2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.7))
	draw_string(font, at - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
