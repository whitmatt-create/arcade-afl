class_name Player
extends Node2D
## One footballer. Position and movement are in field metres; drawing is
## placeholder shapes in the slightly isometric view.

var team: Team
var role: int = Cfg.Role.MIDFIELD
var number := 1
## Index within the role (0..2 for forwards/defenders), used for formations.
var slot := 0

var pos := Vector2.ZERO
var vel := Vector2.ZERO
var facing := Vector2.RIGHT

## 0 = AI. 1 or 2 = controlled by that human.
var human := 0

# Sprint: drains over 3 s, refills over 10 s, can restart only when full.
var sprint_meter := 1.0
var sprinting := false
var sprint_ready := true

# Kick charging (X held).
var charging := false
var charge_time := 0.0

var pickup_cooldown := 0.0
var carry_distance := 0.0
var frozen := false

# AI state.
var ai_target := Vector2.ZERO
var lead_timer := 0.0
var lead_offset := Vector2.ZERO
var ai_hold_time := 0.0

var has_ball := false

func setup(p_team: Team, p_role: int, p_slot: int, p_number: int) -> void:
	team = p_team
	role = p_role
	slot = p_slot
	number = p_number
	facing = Vector2(team.attack_sign, 0)

func max_speed() -> float:
	return Cfg.run_speed(role) * (Cfg.SPRINT_MULT if sprinting else 1.0)

## Moves the player. `input` is a direction with length 0..1 (stick tilt).
func drive(input: Vector2, want_sprint: bool, delta: float) -> void:
	if frozen:
		input = Vector2.ZERO
	_update_sprint(want_sprint and input.length() > 0.2, delta)
	if input.length() > 1.0:
		input = input.normalized()
	if input.length() > 0.15:
		facing = input.normalized()
	var target_vel := input * max_speed()
	if charging:
		target_vel *= 0.85
	vel = vel.move_toward(target_vel, Cfg.ACCEL * delta)
	var step := vel * delta
	pos += step
	# Stay near the ground: players can run a few metres past the boundary.
	var nx := pos.x / (Cfg.FIELD_HALF_LENGTH + 5.0)
	var ny := pos.y / (Cfg.FIELD_HALF_WIDTH + 5.0)
	var r := sqrt(nx * nx + ny * ny)
	if r > 1.0:
		pos /= r
	if has_ball:
		carry_distance += step.length()

func _update_sprint(want: bool, delta: float) -> void:
	if sprinting:
		if not want:
			sprinting = false
		else:
			sprint_meter -= delta / Cfg.SPRINT_SECONDS
			if sprint_meter <= 0.0:
				sprint_meter = 0.0
				sprinting = false
				sprint_ready = false
	elif want and sprint_ready:
		sprinting = true
		sprint_ready = false
	if not sprinting:
		sprint_meter = minf(1.0, sprint_meter + delta / Cfg.SPRINT_RECHARGE_SECONDS)
		if sprint_meter >= 1.0:
			sprint_ready = true

func can_see(point: Vector2) -> bool:
	var to := point - pos
	if to.length() < 0.01:
		return true
	return absf(rad_to_deg(facing.angle_to(to))) <= Cfg.FOV_DEGREES * 0.5

func refresh() -> void:
	position = Cfg.to_screen(pos)
	queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	# FOV cone for a human-controlled player, so it is clear where passes go.
	if human != 0:
		var cone := PackedVector2Array([Vector2.ZERO])
		var reach := Cfg.HANDBALL_MAX
		for i in 13:
			var a := deg_to_rad(-Cfg.FOV_DEGREES * 0.5 + Cfg.FOV_DEGREES * i / 12.0)
			cone.append(Cfg.to_screen(facing.rotated(a) * reach))
		draw_colored_polygon(cone, Color(1, 1, 1, 0.07))
		var ring_col := Match.HUMAN_COLORS[human - 1]
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, Cfg.ISO_SQUASH))
		draw_arc(Vector2.ZERO, 17, 0, TAU, 32, ring_col, 3.0, true)
		draw_set_transform(Vector2.ZERO)
	# Shadow.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 11, Color(0, 0, 0, 0.3))
	draw_set_transform(Vector2.ZERO)
	# Body: a simple upright capsule in the team colour.
	var body := team.color
	if frozen:
		body = body.darkened(0.2)
	draw_rect(Rect2(-8, -30, 16, 22), body)
	draw_circle(Vector2(0, -30), 8, body)
	draw_circle(Vector2(0, -8), 8, body)
	draw_circle(Vector2(0, -38), 6, Color(0.96, 0.8, 0.65))
	# Facing tick at the feet.
	draw_line(Vector2.ZERO, Cfg.to_screen(facing * 1.0), Color(1, 1, 1, 0.8), 2.0)
	# Role letter.
	var label: String = Cfg.ROLE_NAMES[role]
	draw_string(font, Vector2(-5, -14), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
	if human != 0:
		var hcol: Color = Match.HUMAN_COLORS[human - 1]
		draw_string(font, Vector2(-9, -48), "P%d" % human, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, hcol)
		# Sprint meter under the player.
		draw_rect(Rect2(-14, 8, 28, 4), Color(0, 0, 0, 0.5))
		var mcol := Color(0.3, 0.9, 1.0) if sprint_ready or sprinting else Color(0.6, 0.6, 0.6)
		draw_rect(Rect2(-14, 8, 28 * sprint_meter, 4), mcol)
		# Kick power bar while X is held.
		if charging and has_ball:
			var p := Match.long_kick_power(charge_time)
			draw_rect(Rect2(14, -40, 5, 30), Color(0, 0, 0, 0.5))
			var hgt := 30.0 * p
			draw_rect(Rect2(14, -10 - hgt, 5, hgt), Color(1, 0.85, 0.2).lerp(Color(1, 0.2, 0.1), p))
