class_name Player
extends Node2D
## One footballer. Position and movement are in field metres; drawing is
## placeholder shapes in the slightly isometric view.

enum Hit { NONE, BUMP, TACKLE }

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

# Kick charging (X held with the ball).
var charging := false
var charge_time := 0.0

# Bump / tackle: held to build strength, then a lurch on release.
var hit_charge: int = Hit.NONE
var hit_time := 0.0
var lurch_kind: int = Hit.NONE
var lurch_time := 0.0
var lurch_dir := Vector2.ZERO
var lurch_speed := 0.0
var lurch_strength := 0.0
var lurch_target: Player = null

# Being on the ground, or held in a tackle.
var down_timer := 0.0
var held_timer := 0.0
var held_by: Player = null
var holding: Player = null

# Contest attempt (mark, spoil or tap): press and release times in match time.
var attempt: int = Contest.Attempt.NONE
var attempt_press := -1.0
var attempt_release := -1.0
var attempt_speccie := false

## True while taking a mark or free kick, until play on.
var protected := false

var pickup_cooldown := 0.0
var carry_distance := 0.0
var frozen := false

# AI state.
var lead_timer := 0.0
var lead_offset := Vector2.ZERO
var ai_hold_time := 0.0
var ai_cooldown := 0.0
var ai_charge_goal := 0.0
var ai_react := 0.0

var has_ball := false

func setup(p_team: Team, p_role: int, p_slot: int, p_number: int) -> void:
	team = p_team
	role = p_role
	slot = p_slot
	number = p_number
	facing = Vector2(team.attack_sign, 0)

func max_speed() -> float:
	return Cfg.run_speed(role) * (Cfg.SPRINT_MULT if sprinting else 1.0)

func is_down() -> bool:
	return down_timer > 0.0

## Can't run: on the ground, held in a tackle, holding someone, or frozen.
func is_stuck() -> bool:
	return frozen or down_timer > 0.0 or held_timer > 0.0 or holding != null

func hit_strength() -> float:
	return Match.hit_strength(hit_time)

func clear_actions() -> void:
	charging = false
	hit_charge = Hit.NONE
	hit_time = 0.0
	lurch_kind = Hit.NONE
	lurch_time = 0.0
	lurch_target = null
	attempt = Contest.Attempt.NONE
	attempt_speccie = false

func release_hold() -> void:
	if holding:
		holding.held_timer = 0.0
		holding.held_by = null
	holding = null
	if held_by:
		held_by.holding = null
	held_by = null
	held_timer = 0.0

## Moves the player. `input` is a direction with length 0..1 (stick tilt).
func drive(input: Vector2, want_sprint: bool, delta: float) -> void:
	if is_stuck():
		input = Vector2.ZERO
		want_sprint = false
	# Holding X for a mark uses R1 for the Speccie, not sprint.
	if attempt == Contest.Attempt.MARK:
		want_sprint = false
	_update_sprint(want_sprint and input.length() > 0.2, delta)
	if input.length() > 1.0:
		input = input.normalized()
	if lurch_kind != Hit.NONE:
		# Committed to the lurch: no steering.
		vel = lurch_dir * lurch_speed
	else:
		if input.length() > 0.15:
			facing = input.normalized()
		var target_vel := input * max_speed()
		if charging:
			target_vel *= 0.85
		if hit_charge != Hit.NONE:
			target_vel *= Cfg.HIT_CHARGE_SPEED_MULT
		vel = vel.move_toward(target_vel, Cfg.ACCEL * delta)
	if is_stuck():
		vel = Vector2.ZERO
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
	if human != 0 and not is_down():
		var cone := PackedVector2Array([Vector2.ZERO])
		var reach := Cfg.HANDBALL_MAX
		for i in 13:
			var a := deg_to_rad(-Cfg.FOV_DEGREES * 0.5 + Cfg.FOV_DEGREES * i / 12.0)
			cone.append(Cfg.to_screen(facing.rotated(a) * reach))
		draw_colored_polygon(cone, Color(1, 1, 1, 0.07))
	if human != 0:
		var ring_col: Color = Match.HUMAN_COLORS[human - 1]
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, Cfg.ISO_SQUASH))
		draw_arc(Vector2.ZERO, 17, 0, TAU, 32, ring_col, 3.0, true)
		draw_set_transform(Vector2.ZERO)
	# Shadow.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 11, Color(0, 0, 0, 0.3))
	draw_set_transform(Vector2.ZERO)
	var body := team.color
	if frozen:
		body = body.darkened(0.2)
	if is_down():
		# Flat on the ground.
		var side := -1.0 if facing.x < 0 else 1.0
		draw_rect(Rect2(-14, -10, 28, 12), body)
		draw_circle(Vector2(side * 16, -4), 6, Color(0.96, 0.8, 0.65))
		draw_string(font, Vector2(-14, -16), "DOWN", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.8))
	else:
		# Upright capsule, leaning into a lurch.
		var lean := Vector2.ZERO
		if lurch_kind != Hit.NONE:
			lean = Cfg.to_screen(lurch_dir * 0.4)
		draw_rect(Rect2(Vector2(-8, -30) + lean, Vector2(16, 22)), body)
		draw_circle(Vector2(0, -30) + lean, 8, body)
		draw_circle(Vector2(0, -8), 8, body)
		draw_circle(Vector2(0, -38) + lean * 1.4, 6, Color(0.96, 0.8, 0.65))
		draw_line(Vector2.ZERO, Cfg.to_screen(facing * 1.0), Color(1, 1, 1, 0.8), 2.0)
		var label: String = Cfg.ROLE_NAMES[role]
		draw_string(font, Vector2(-5, -14) + lean, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
	if held_timer > 0.0:
		# Time left to get a handball away in a tackle.
		draw_rect(Rect2(-14, -56, 28, 4), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(-14, -56, 28 * held_timer / Cfg.TACKLE_HOLD_SECONDS, 4), Color(1, 0.4, 0.2))
	if protected:
		draw_string(font, Vector2(-16, -60), "MARK", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 0.6))
	if human != 0:
		var hcol: Color = Match.HUMAN_COLORS[human - 1]
		draw_string(font, Vector2(-9, -48), "P%d" % human, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, hcol)
		# Sprint meter under the player.
		draw_rect(Rect2(-14, 8, 28, 4), Color(0, 0, 0, 0.5))
		var mcol := Color(0.3, 0.9, 1.0) if sprint_ready or sprinting else Color(0.6, 0.6, 0.6)
		draw_rect(Rect2(-14, 8, 28 * sprint_meter, 4), mcol)
		# Kick power bar while X is held; hit strength while Square/Circle is held.
		if charging and has_ball:
			_bar(Match.long_kick_power(charge_time), Color(1, 0.85, 0.2), Color(1, 0.2, 0.1))
		elif hit_charge != Hit.NONE:
			_bar(hit_strength(), Color(0.6, 0.8, 1.0), Color(1.0, 0.3, 0.9))
		if attempt != Contest.Attempt.NONE:
			var txt := "MARK"
			if attempt == Contest.Attempt.SPOIL:
				txt = "SPOIL"
			elif attempt == Contest.Attempt.TAP:
				txt = "TAP"
			if attempt_speccie:
				txt = "SPECCIE"
			draw_string(font, Vector2(16, -30), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, hcol)

func _bar(p: float, low: Color, high: Color) -> void:
	draw_rect(Rect2(14, -40, 5, 30), Color(0, 0, 0, 0.5))
	var hgt := 30.0 * p
	draw_rect(Rect2(14, -10 - hgt, 5, hgt), low.lerp(high, p))
