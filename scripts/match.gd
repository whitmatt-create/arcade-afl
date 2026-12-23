class_name Match
extends Node2D
## Runs a quick-play match: sets up the ground, both teams and the ball,
## reads human input, drives the AI, and keeps the clock and the score.

const HUMAN_COLORS: Array[Color] = [Color(1.0, 0.9, 0.2), Color(0.35, 1.0, 0.55)]
const TEAM_COLORS: Array[Color] = [Color(0.16, 0.36, 0.85), Color(0.82, 0.16, 0.16)]
const TEAM_NAMES: Array[String] = ["BLUES", "REDS"]

enum Phase { TITLE, BOUNCE, PLAY, STOPPAGE, BREAK, FULL_TIME }

var teams: Array[Team] = []
var players: Array[Player] = []
var ball: Ball
var actors: Node2D
var cam: Camera2D
var hud: Hud

var phase: int = Phase.TITLE
var phase_timer := 0.0
var quarter := 1
var clock := Cfg.QUARTER_SECONDS
var paused := false
var human_count := 1

var message := ""
var message_timer := 0.0

## What happens when the current stoppage ends.
enum Restart { NONE, CENTRE_BOUNCE, THROW_IN, KICK_IN }
var pending_restart: int = Restart.NONE
var restart_spot := Vector2.ZERO
var restart_target := Vector2.ZERO
var restart_team: Team = null

var switch_lockout: Array[float] = [0.0, 0.0]
var last_ball_pos := Vector2.ZERO

static func long_kick_power(hold_seconds: float) -> float:
	return clampf(hold_seconds / Cfg.LONG_KICK_RAMP_SECONDS, 0.0, 1.0)

# ---------------------------------------------------------------- setup

func _ready() -> void:
	randomize()
	var field := Node2D.new()
	field.set_script(preload("res://scripts/field.gd"))
	add_child(field)

	actors = Node2D.new()
	actors.y_sort_enabled = true
	add_child(actors)

	for side in [-1.0, 1.0]:
		for y in [-Cfg.BEHIND_POST_Y, -Cfg.GOAL_POST_Y, Cfg.GOAL_POST_Y, Cfg.BEHIND_POST_Y]:
			var post := Node2D.new()
			post.set_script(preload("res://scripts/goal_post.gd"))
			actors.add_child(post)
			post.setup(Vector2(side * Cfg.GOAL_LINE_X, y), absf(y) < Cfg.BEHIND_POST_Y - 0.1)

	for i in 2:
		var t := Team.new(i, TEAM_NAMES[i], TEAM_COLORS[i])
		t.attack_sign = 1.0 if i == 0 else -1.0
		teams.append(t)
	teams[0].opponent = teams[1]
	teams[1].opponent = teams[0]

	# 3 forwards, 2 midfielders, 1 ruck, 3 defenders.
	var lineup := [
		[Cfg.Role.FORWARD, 3], [Cfg.Role.MIDFIELD, 2], [Cfg.Role.RUCK, 1], [Cfg.Role.DEFENDER, 3],
	]
	for t in teams:
		var number := 1
		for entry in lineup:
			for s in int(entry[1]):
				var p := Player.new()
				p.setup(t, int(entry[0]), s, number)
				number += 1
				t.players.append(p)
				players.append(p)
				actors.add_child(p)

	ball = Ball.new()
	actors.add_child(ball)

	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()

	hud = Hud.new()
	hud.match_node = self
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)

	_place_for_centre_bounce()
	ball.state = Ball.State.DEAD
	ball.pos = Vector2.ZERO
	phase = Phase.TITLE

## humans: 1 = P1 vs CPU, 2 = P1 vs P2, 0 = CPU vs CPU (used by the smoke test).
func start_match(humans: int) -> void:
	human_count = humans
	teams[0].human = 1 if humans >= 1 else 0
	teams[1].human = 2 if humans == 2 else 0
	for t in teams:
		t.goals = 0
		t.behinds = 0
	teams[0].attack_sign = 1.0
	teams[1].attack_sign = -1.0
	quarter = 1
	clock = Cfg.QUARTER_SECONDS
	_centre_bounce()
	show_message("QUARTER 1", 1.5)

# ---------------------------------------------------------------- frame loop

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("pause") and phase != Phase.TITLE and phase != Phase.FULL_TIME:
		paused = not paused
	if phase == Phase.TITLE:
		if Input.is_action_just_pressed("p1_handball") or Input.is_action_just_pressed("p2_kick"):
			start_match(2)
		elif Input.is_action_just_pressed("confirm") or Input.is_action_just_pressed("p1_kick"):
			start_match(1)
	elif phase == Phase.FULL_TIME and Input.is_action_just_pressed("confirm"):
		phase = Phase.TITLE
		for p in players:
			p.human = 0
		_place_for_centre_bounce()
	hud.queue_redraw()

func _physics_process(delta: float) -> void:
	if paused:
		return
	message_timer = maxf(0.0, message_timer - delta)
	for i in 2:
		switch_lockout[i] = maxf(0.0, switch_lockout[i] - delta)

	match phase:
		Phase.BOUNCE, Phase.STOPPAGE:
			_tick_clock(delta)
			phase_timer -= delta
			if phase_timer <= 0.0:
				_do_restart()
		Phase.PLAY:
			_tick_clock(delta)
		Phase.BREAK:
			phase_timer -= delta
			if phase_timer <= 0.0:
				_start_next_quarter()

	if phase != Phase.TITLE and phase != Phase.FULL_TIME:
		for t in teams:
			if t.human != 0:
				_human_input(t, delta)
		for p in players:
			p.pickup_cooldown = maxf(0.0, p.pickup_cooldown - delta)
			if p.human == 0:
				_ai(p, delta)
		_separate_players()
		last_ball_pos = ball.pos
		ball.physics_step(delta)
		if phase == Phase.PLAY:
			_carrier_bounce()
			_ball_touches()
			_check_scoring_and_boundary()
	else:
		ball.physics_step(delta)

	for p in players:
		p.refresh()
	_update_camera(delta)

func _tick_clock(delta: float) -> void:
	clock -= delta
	if clock <= 0.0:
		clock = 0.0
		_end_quarter()

# ---------------------------------------------------------------- humans

func _human_input(t: Team, delta: float) -> void:
	var h := t.human
	var pre := "p%d_" % h
	var p := t.controlled()
	if p == null:
		return
	var move := Input.get_vector(pre + "move_left", pre + "move_right", pre + "move_up", pre + "move_down")
	p.drive(move, Input.is_action_pressed(pre + "sprint"), delta)

	if Input.is_action_just_pressed(pre + "switch") and not p.has_ball:
		var target := _chase_point()
		var options := _sorted_by_distance(t.players, target)
		var pick: Player = options[0]
		# Already the closest? Go to the next closest so the button always does something.
		if pick == p and options.size() > 1:
			pick = options[1]
		set_control(t, pick)

	if phase != Phase.PLAY or not p.has_ball:
		p.charging = false
		return
	if Input.is_action_just_pressed(pre + "kick"):
		p.charging = true
		p.charge_time = 0.0
	if p.charging:
		if Input.is_action_pressed(pre + "kick"):
			p.charge_time += delta
		else:
			p.charging = false
			if p.charge_time * 1000.0 <= Cfg.SHORT_KICK_TAP_MS:
				short_kick(p)
			else:
				long_kick(p, long_kick_power(p.charge_time))
			return
	if Input.is_action_just_pressed(pre + "handball"):
		p.charging = false
		handball(p)

func set_control(t: Team, p: Player) -> void:
	if t.human == 0 or p == null:
		return
	var old := t.controlled()
	if old == p:
		return
	if old:
		old.human = 0
		old.charging = false
		old.sprinting = false
	p.human = t.human
	switch_lockout[t.human - 1] = Cfg.SWITCH_LOCKOUT

## Automatic switching: give each human the teammate best placed for `spot`.
func _auto_switch(spot: Vector2, exclude: Player = null) -> void:
	for t in teams:
		if t.human == 0:
			continue
		var options := _sorted_by_distance(t.players, spot)
		for p in options:
			if p != exclude:
				set_control(t, p)
				break

# ---------------------------------------------------------------- disposals

func short_kick(p: Player) -> void:
	var mate := _nearest_mate_in_view(p)
	var target: Vector2
	if mate:
		var d := minf(p.pos.distance_to(mate.pos), Cfg.SHORT_KICK_MAX)
		var flight := _kick_flight_time(d, true)
		var lead := mate.pos + mate.vel * flight
		target = p.pos + (lead - p.pos).limit_length(Cfg.SHORT_KICK_MAX)
	else:
		target = p.pos + p.facing * Cfg.SHORT_KICK_MAX
	target = _scatter(p.pos, target, Cfg.SHORT_KICK_SCATTER_DEG)
	_release(p, target, _kick_flight_time(p.pos.distance_to(target), true), Ball.Kind.KICK, 0.5)

func long_kick(p: Player, power: float) -> void:
	var dist := lerpf(Cfg.LONG_KICK_MIN, Cfg.max_kick(p.role), power)
	var scatter := lerpf(Cfg.LONG_KICK_SCATTER_MIN_DEG, Cfg.LONG_KICK_SCATTER_MAX_DEG, power)
	var target := _scatter(p.pos, p.pos + p.facing * dist, scatter)
	_release(p, target, _kick_flight_time(dist, false), Ball.Kind.KICK, 0.5)

func handball(p: Player) -> void:
	var mate := _nearest_mate_in_view(p)
	var target: Vector2
	if mate:
		var lead := mate.pos + mate.vel * 0.45
		target = p.pos + (lead - p.pos).limit_length(Cfg.HANDBALL_MAX)
	else:
		target = p.pos + p.facing * Cfg.HANDBALL_MAX
	target = _scatter(p.pos, target, Cfg.HANDBALL_SCATTER_DEG)
	var d := p.pos.distance_to(target)
	_release(p, target, 0.35 + d * 0.03, Ball.Kind.HANDBALL, 1.0)

func _kick_flight_time(dist: float, short: bool) -> float:
	return 0.45 + dist * 0.035 if short else 0.9 + dist * 0.028

func _scatter(from: Vector2, target: Vector2, degrees: float) -> Vector2:
	var off := deg_to_rad(randf_range(-degrees, degrees))
	return from + (target - from).rotated(off)

func _release(p: Player, target: Vector2, flight: float, kind: int, start_z: float) -> void:
	p.has_ball = false
	p.charging = false
	ball.launch(p.pos + p.facing * 0.5, target, flight, p, kind, start_z)
	_auto_switch(target, p)

func _nearest_mate_in_view(p: Player) -> Player:
	var best: Player = null
	var best_d := INF
	for m in p.team.players:
		if m == p or not p.can_see(m.pos):
			continue
		var d := p.pos.distance_to(m.pos)
		if d < best_d:
			best_d = d
			best = m
	return best

# ---------------------------------------------------------------- ball rules

func take_possession(p: Player) -> void:
	for o in players:
		o.has_ball = false
		o.charging = false
	ball.hold(p)
	p.has_ball = true
	p.carry_distance = 0.0
	p.ai_hold_time = 0.0
	if p.team.human != 0:
		set_control(p.team, p)
	var opp := p.team.opponent
	if opp.human != 0:
		var options := _sorted_by_distance(opp.players, p.pos)
		set_control(opp, options[0])

## Auto bounce every 15 m of carry, with a 15% chance the bounce gets away.
func _carrier_bounce() -> void:
	var c := ball.carrier
	if c == null or ball.state != Ball.State.HELD:
		return
	if c.carry_distance >= Cfg.BOUNCE_EVERY_M:
		c.carry_distance -= Cfg.BOUNCE_EVERY_M
		if randf() < Cfg.BOUNCE_FUMBLE_CHANCE:
			var dir := c.vel.normalized() if c.vel.length() > 0.5 else c.facing
			dir = dir.rotated(deg_to_rad(randf_range(-45.0, 45.0)))
			c.has_ball = false
			c.pickup_cooldown = 0.5
			ball.spill(c.pos + dir * 0.6, dir * randf_range(4.5, 7.5), c, Ball.Kind.BOUNCE)
			show_message("FUMBLED THE BOUNCE!", 1.0)
			_auto_switch(ball.landing_spot)

## Catches from the air (a placeholder until contests and marks land) and
## automatic ground-ball pickups with a fumble chance by position.
func _ball_touches() -> void:
	if not ball.is_loose():
		return
	var best: Player = null
	var best_d := INF
	for p in players:
		if p.pickup_cooldown > 0.0 or p.frozen:
			continue
		if p == ball.last_touch and ball.air_time < Cfg.KICKER_IGNORE_SECONDS:
			continue
		# A kick has to get off the boot before anyone can take it.
		if ball.last_kind == Ball.Kind.KICK and ball.state == Ball.State.AIR and ball.air_time < Cfg.KICK_UNCATCHABLE_SECONDS:
			continue
		var d := p.pos.distance_to(ball.pos)
		var ok := false
		if ball.state == Ball.State.AIR:
			var falling_enough := ball.last_kind != Ball.Kind.UMPIRE or ball.vz < 0.0
			ok = ball.z <= Cfg.CATCH_HEIGHT and d <= Cfg.CATCH_RADIUS and falling_enough
		else:
			ok = ball.z <= 1.0 and d <= Cfg.PICKUP_RADIUS
		if ok and d < best_d:
			best_d = d
			best = p
	if best == null:
		return
	if ball.state == Ball.State.GROUND and randf() < Cfg.ground_fumble_chance(best.role):
		best.pickup_cooldown = Cfg.PICKUP_COOLDOWN
		var dir := Vector2.from_angle(randf() * TAU)
		ball.spill(ball.pos, dir * randf_range(2.0, 4.0), best)
		return
	take_possession(best)

func _check_scoring_and_boundary() -> void:
	var prev := last_ball_pos
	var now := ball.pos
	# Through the goals: the ball crosses a goal line between the behind posts.
	if absf(now.x) >= Cfg.GOAL_LINE_X and absf(prev.x) < Cfg.GOAL_LINE_X:
		var t := (Cfg.GOAL_LINE_X - absf(prev.x)) / maxf(absf(now.x) - absf(prev.x), 0.0001)
		var cross_y := lerpf(prev.y, now.y, t)
		if absf(cross_y) <= Cfg.BEHIND_POST_Y:
			_score(signf(now.x), cross_y)
			return
	var inside := Cfg.in_oval(now)
	var behind_goal := absf(now.x) >= Cfg.GOAL_LINE_X and absf(now.y) <= Cfg.BEHIND_POST_Y
	if not inside and not behind_goal:
		_out_of_bounds(now)

func _score(end_sign: float, cross_y: float) -> void:
	var scorer: Team = teams[0] if teams[0].attack_sign == end_sign else teams[1]
	var defenders := scorer.opponent
	var kicked_by_attacker := ball.last_touch != null and ball.last_touch.team == scorer \
		and ball.last_kind == Ball.Kind.KICK and ball.state != Ball.State.HELD
	if absf(cross_y) <= Cfg.GOAL_POST_Y and kicked_by_attacker:
		scorer.goals += 1
		show_message("GOAL!  " + scorer.name, 2.5)
		_stoppage(2.5, Restart.CENTRE_BOUNCE)
	else:
		scorer.behinds += 1
		show_message("BEHIND  " + scorer.name, 1.8)
		restart_team = defenders
		_stoppage(1.8, Restart.KICK_IN)

func _out_of_bounds(at: Vector2) -> void:
	# Pull the spot back onto the boundary line.
	var nx := at.x / Cfg.FIELD_HALF_LENGTH
	var ny := at.y / Cfg.FIELD_HALF_WIDTH
	var spot := at / sqrt(nx * nx + ny * ny) * 0.99
	restart_spot = spot
	var to_centre := (-spot).normalized().rotated(deg_to_rad(randf_range(-15.0, 15.0)))
	restart_target = spot + to_centre * randf_range(15.0, 25.0)
	show_message("OUT OF BOUNDS", 1.5)
	_stoppage(2.0, Restart.THROW_IN)
	ball.pos = spot

func _stoppage(seconds: float, restart: int) -> void:
	for p in players:
		p.has_ball = false
		p.charging = false
	ball.state = Ball.State.DEAD
	ball.carrier = null
	pending_restart = restart
	phase = Phase.STOPPAGE
	phase_timer = seconds
	if restart == Restart.THROW_IN:
		_auto_switch(restart_target)

func _do_restart() -> void:
	match pending_restart:
		Restart.CENTRE_BOUNCE:
			_centre_bounce()
			return
		Restart.THROW_IN:
			ball.launch(restart_spot, restart_target, 1.4, null, Ball.Kind.UMPIRE, 1.8)
			_auto_switch(restart_target)
		Restart.KICK_IN:
			# Simplified kick-in: the nearest defender takes it in the goal square, play on.
			var gs := restart_team.defend_goal() + Vector2(restart_team.attack_sign * 4.0, 0)
			var taker: Player = _sorted_by_distance(restart_team.players, gs)[0]
			taker.pos = gs
			taker.facing = Vector2(restart_team.attack_sign, 0)
			ball.pos = gs
			take_possession(taker)
	pending_restart = Restart.NONE
	for p in players:
		p.frozen = false
	if phase == Phase.BOUNCE:
		# The umpire bounces the ball; it peaks about 0.8 s later.
		ball.launch(Vector2.ZERO, Vector2(randf_range(-1, 1), randf_range(-1, 1)), 1.6, null, Ball.Kind.UMPIRE, 0.3)
	phase = Phase.PLAY

func _centre_bounce() -> void:
	_place_for_centre_bounce()
	for p in players:
		p.frozen = true
		p.has_ball = false
	ball.state = Ball.State.DEAD
	ball.carrier = null
	ball.pos = Vector2.ZERO
	ball.z = 0.0
	ball.last_touch = null
	pending_restart = Restart.NONE
	phase = Phase.BOUNCE
	phase_timer = Cfg.BOUNCE_HOLD_SECONDS
	# Humans start on their first midfielder.
	for t in teams:
		if t.human != 0:
			for p in t.players:
				if p.role == Cfg.Role.MIDFIELD:
					set_control(t, p)
					break

func _place_for_centre_bounce() -> void:
	for p in players:
		p.pos = to_world(p.team, _bounce_spot(p))
		p.vel = Vector2.ZERO
		p.facing = Vector2(p.team.attack_sign, 0)
		p.sprint_meter = 1.0
		p.sprinting = false
		p.sprint_ready = true
		p.refresh()
	last_ball_pos = Vector2.ZERO

func _bounce_spot(p: Player) -> Vector2:
	var g := Cfg.GOAL_LINE_X
	match p.role:
		Cfg.Role.FORWARD:
			return [Vector2(g - 12, 0), Vector2(g - 28, -16), Vector2(g - 28, 16)][p.slot]
		Cfg.Role.MIDFIELD:
			return [Vector2(-6, -9), Vector2(-6, 9)][p.slot]
		Cfg.Role.RUCK:
			return Vector2(-2.0, 0)
	return [Vector2(-(g - 14), 0), Vector2(-(g - 30), -16), Vector2(-(g - 30), 16)][p.slot]

func _end_quarter() -> void:
	ball.state = Ball.State.DEAD
	for p in players:
		p.has_ball = false
		p.charging = false
	if quarter >= Cfg.QUARTERS:
		phase = Phase.FULL_TIME
		show_message("FULL TIME", 9999.0)
		return
	phase = Phase.BREAK
	phase_timer = Cfg.QUARTER_BREAK_SECONDS
	show_message("END OF QUARTER %d" % quarter, Cfg.QUARTER_BREAK_SECONDS)

func _start_next_quarter() -> void:
	quarter += 1
	clock = Cfg.QUARTER_SECONDS
	for t in teams:
		t.attack_sign = -t.attack_sign   # change ends each quarter
	_centre_bounce()
	show_message("QUARTER %d" % quarter, 1.5)

# ---------------------------------------------------------------- AI

## Field position in a team's own frame (+x always towards the goal it attacks).
static func to_world(t: Team, v: Vector2) -> Vector2:
	return Vector2(v.x * t.attack_sign, v.y)

static func to_frame(t: Team, w: Vector2) -> Vector2:
	return Vector2(w.x * t.attack_sign, w.y)

func attacking_team() -> Team:
	if ball.carrier:
		return ball.carrier.team
	if ball.last_touch:
		return ball.last_touch.team
	return null

## Where players should run to get to the ball.
func _chase_point() -> Vector2:
	if phase == Phase.STOPPAGE and pending_restart == Restart.THROW_IN:
		return restart_target
	match ball.state:
		Ball.State.AIR:
			return ball.landing_spot
		Ball.State.GROUND:
			return ball.pos + ball.vel * 0.3
	return ball.pos

func _is_chaser(p: Player, spot: Vector2) -> bool:
	var closer := 0
	var d := p.pos.distance_to(spot)
	for m in p.team.players:
		if m != p and m.pos.distance_to(spot) < d:
			closer += 1
	return closer < 2

func _ai(p: Player, delta: float) -> void:
	if p.frozen:
		p.drive(Vector2.ZERO, false, delta)
		return
	if p.has_ball and phase == Phase.PLAY:
		_carrier_ai(p, delta)
		return
	var target: Vector2
	var urgent := false
	var loose := ball.is_loose() or (phase == Phase.STOPPAGE and pending_restart == Restart.THROW_IN)
	var spot := _chase_point()
	if loose and _is_chaser(p, spot):
		target = spot
		urgent = true
	else:
		target = _formation_target(p, delta)
	_ai_move_to(p, target, urgent, delta)

func _ai_move_to(p: Player, target: Vector2, urgent: bool, delta: float) -> void:
	var to := target - p.pos
	var d := to.length()
	var input := Vector2.ZERO
	if d > 0.6:
		input = to.normalized() * clampf(d / 4.0, 0.25, 1.0)
	p.drive(input, urgent and d > 12.0, delta)
	if input == Vector2.ZERO and ball.pos.distance_to(p.pos) > 0.5:
		p.facing = (ball.pos - p.pos).normalized()

func _formation_target(p: Player, delta: float) -> Vector2:
	var t := p.team
	var atk := attacking_team()
	var ours := atk == t
	var b := to_frame(t, ball.pos)
	var g := Cfg.GOAL_LINE_X
	var f := Vector2.ZERO
	match p.role:
		Cfg.Role.FORWARD:
			var zones := [Vector2(g - 10, 0), Vector2(g - 28, -17), Vector2(g - 28, 17)]
			f = zones[p.slot]
			if ours:
				# Lead into space every few seconds, generally towards the ball.
				p.lead_timer -= delta
				if p.lead_timer <= 0.0:
					p.lead_timer = randf_range(1.8, 3.5)
					var towards := (b - f).normalized()
					p.lead_offset = towards * randf_range(3.0, 10.0) + Vector2(randf_range(-6, 6), randf_range(-6, 6))
				f += p.lead_offset
			else:
				f.x -= 6.0
			# Stay within 50 m of the goal being attacked.
			var gp := Vector2(g, 0)
			if f.distance_to(gp) > 50.0:
				f = gp + (f - gp).normalized() * 50.0
		Cfg.Role.DEFENDER:
			var opp_fwd := _opponent_in_role(t, Cfg.Role.FORWARD, p.slot)
			if not ours and opp_fwd:
				# Man up, goal side of the forward.
				var w := opp_fwd.pos + (t.defend_goal() - opp_fwd.pos).normalized() * 1.8
				return _clamp_to_field(w)
			var bases := [Vector2(-(g - 22), 0), Vector2(-(g - 34), -18), Vector2(-(g - 34), 18)]
			f = bases[p.slot]
			f.x = clampf(f.x + (b.x + 20.0) * 0.35, -g + 8, 10.0)
		Cfg.Role.MIDFIELD:
			var side := -1.0 if p.slot == 0 else 1.0
			f = b + (Vector2(10, side * 12) if ours else Vector2(-7, side * 8))
		Cfg.Role.RUCK:
			f = b + (Vector2(6, 4) if ours else Vector2(-4, 0))
	return _clamp_to_field(to_world(t, f))

func _opponent_in_role(t: Team, role: int, slot: int) -> Player:
	for o in t.opponent.players:
		if o.role == role and o.slot == slot:
			return o
	return null

func _clamp_to_field(w: Vector2) -> Vector2:
	var nx := w.x / (Cfg.FIELD_HALF_LENGTH - 2.0)
	var ny := w.y / (Cfg.FIELD_HALF_WIDTH - 2.0)
	var r := sqrt(nx * nx + ny * ny)
	return w / r if r > 1.0 else w

## A CPU ball carrier: run at goal, shoot when in range, otherwise look for a lead.
func _carrier_ai(p: Player, delta: float) -> void:
	p.ai_hold_time += delta
	var goal := p.team.attack_goal()
	var to_goal := goal - p.pos
	var dist_goal := to_goal.length()
	var nearest_opp := INF
	for o in p.team.opponent.players:
		nearest_opp = minf(nearest_opp, o.pos.distance_to(p.pos))

	var in_range := dist_goal <= Cfg.max_kick(p.role) * 0.8
	var fair_angle := absf(p.pos.y) < absf(to_goal.x) * 1.2
	if in_range and fair_angle and p.ai_hold_time > 0.35:
		p.facing = to_goal.normalized()
		var power := clampf((dist_goal + 3.0 - Cfg.LONG_KICK_MIN) / (Cfg.max_kick(p.role) - Cfg.LONG_KICK_MIN), 0.0, 1.0)
		long_kick(p, power)
		return

	if p.ai_hold_time > 1.0 + randf() * 0.8 or (nearest_opp < 3.0 and p.ai_hold_time > 0.4):
		var mate := _best_lead(p)
		if mate:
			var d := p.pos.distance_to(mate.pos)
			p.facing = (mate.pos - p.pos).normalized()
			if d <= Cfg.HANDBALL_MAX and nearest_opp < 4.0:
				handball(p)
			elif d <= Cfg.SHORT_KICK_MAX:
				short_kick(p)
			else:
				var power := clampf((d - Cfg.LONG_KICK_MIN) / (Cfg.max_kick(p.role) - Cfg.LONG_KICK_MIN), 0.0, 1.0)
				long_kick(p, power)
			return

	var run_to := goal + Vector2(-p.team.attack_sign * 15.0, -p.pos.y * 0.3)
	var dir := (run_to - p.pos).normalized()
	p.drive(dir, nearest_opp < 6.0, delta)

func _best_lead(p: Player) -> Player:
	var best: Player = null
	var best_score := -INF
	var my_x := to_frame(p.team, p.pos).x
	for m in p.team.players:
		if m == p:
			continue
		var d := p.pos.distance_to(m.pos)
		if d < 6.0 or d > Cfg.max_kick(p.role) * 0.85:
			continue
		var mx := to_frame(p.team, m.pos).x
		if mx < my_x - 5.0:
			continue
		var space := INF
		for o in p.team.opponent.players:
			space = minf(space, o.pos.distance_to(m.pos))
		var score := (mx - my_x) * 0.5 + minf(space, 10.0) * 2.0 - d * 0.1
		if score > best_score:
			best_score = score
			best = m
	return best

func _separate_players() -> void:
	var min_d := Cfg.PLAYER_RADIUS * 2.0
	for i in players.size():
		for j in range(i + 1, players.size()):
			var a := players[i]
			var b := players[j]
			var off := b.pos - a.pos
			var d := off.length()
			if d < min_d and d > 0.0001:
				var push := off / d * (min_d - d) * 0.5
				a.pos -= push
				b.pos += push

func _sorted_by_distance(list: Array[Player], spot: Vector2) -> Array[Player]:
	var out: Array[Player] = list.duplicate()
	out.sort_custom(func(x: Player, y: Player) -> bool: return x.pos.distance_squared_to(spot) < y.pos.distance_squared_to(spot))
	return out

# ---------------------------------------------------------------- camera & messages

func _update_camera(delta: float) -> void:
	var focus := Cfg.to_screen(ball.pos, ball.z * 0.5)
	if ball.is_loose():
		focus += Cfg.to_screen(ball.vel * 0.5)
	elif ball.carrier:
		focus += Cfg.to_screen(ball.carrier.vel * 0.4)
	var vp := get_viewport_rect().size
	var half := vp * 0.5
	var lo := Cfg.to_screen(Vector2(-Cfg.FIELD_HALF_LENGTH - 6, -Cfg.FIELD_HALF_WIDTH - 6)) + half
	var hi := Cfg.to_screen(Vector2(Cfg.FIELD_HALF_LENGTH + 6, Cfg.FIELD_HALF_WIDTH + 6)) - half
	focus.x = clampf(focus.x, lo.x, hi.x)
	focus.y = clampf(focus.y, lo.y, hi.y)
	cam.position = cam.position.lerp(focus, clampf(delta * 4.0, 0.0, 1.0))

func show_message(text: String, seconds: float) -> void:
	message = text
	message_timer = seconds
