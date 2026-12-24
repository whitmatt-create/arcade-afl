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
## Match time in seconds since the scene started (used for contest timing).
var sim_time := 0.0

# Contest in progress: the ball hangs at the contact point for the timing window.
var contest_t0 := 0.0
var contest_ruck := false
var contest_dir := Vector2.ZERO
var contest_saved_vel := Vector2.ZERO
var contest_saved_vz := 0.0

# Mark / free kick procedure.
enum FkStage { NONE, RUN_BACK, READY }
var fk_player: Player = null
var fk_man: Player = null
var fk_stage: int = FkStage.NONE
var fk_spot := Vector2.ZERO
var fk_run_to := Vector2.ZERO
var fk_origin := Vector2.ZERO
var fk_timer := 0.0
var fk_warned := false
var fk_long := false
var fk_kick_in := false
## The man has reached the mark; until then he is walked onto it.
var fk_man_set := false
## A human on the mark has let go of the stick (or turned it away from the
## kicker) since taking over, so moving forward is now their own choice.
var fk_man_armed := false
var ai_reverse := false

## Counters for the smoke test and tuning.
var stats := {
	"marks": 0, "speccies": 0, "spoils": 0, "dropped": 0, "taps": 0,
	"tackles": 0, "bumps": 0, "frees": 0, "penalties": 0, "play_ons": 0,
}

static func long_kick_power(hold_seconds: float) -> float:
	return clampf(hold_seconds / Cfg.LONG_KICK_RAMP_SECONDS, 0.0, 1.0)

## Bump/tackle strength from hold time: 10% at a tap, 100% after a full second.
static func hit_strength(hold_seconds: float) -> float:
	return lerpf(Cfg.HIT_MIN_STRENGTH, 1.0, clampf(hold_seconds / Cfg.HIT_FULL_SECONDS, 0.0, 1.0))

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
	for k in stats:
		stats[k] = 0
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
	sim_time += delta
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
		_update_timers(delta)
		if phase == Phase.PLAY:
			_update_free_kick(delta)
		for t in teams:
			if t.human != 0:
				_human_input(t, delta)
		# Whoever acts second sees fresher positions, so take turns: the teams
		# swap order every tick to keep it fair.
		ai_reverse = not ai_reverse
		for i in players.size():
			var p := players[players.size() - 1 - i] if ai_reverse else players[i]
			if p.human == 0:
				_ai(p, delta)
		_update_lurches(delta)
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
	var running_back := p == fk_player and fk_stage == FkStage.RUN_BACK
	if p == fk_player and fk_stage == FkStage.READY:
		move = _mark_aim_or_move(p, move)
	if p == fk_man:
		move = _man_on_mark_move(p, move)
	if not running_back:
		p.drive(move, Input.is_action_pressed(pre + "sprint"), delta)

	if Input.is_action_just_pressed(pre + "switch") and not p.has_ball and p.lurch_kind == Player.Hit.NONE:
		var target := _chase_point()
		var options := _sorted_by_distance(t.players, target)
		var pick: Player = options[0]
		# Already the closest? Go to the next closest so the button always does something.
		if pick == p and options.size() > 1:
			pick = options[1]
		set_control(t, pick)
		return

	if phase != Phase.PLAY:
		p.clear_actions()
		return
	if p.has_ball:
		p.hit_charge = Player.Hit.NONE
		if running_back:
			p.charging = false
			return
		_human_disposal(p, pre, delta)
	else:
		p.charging = false
		_human_contest_input(p, pre)
		_human_hit_input(p, pre, delta)

func _human_disposal(p: Player, pre: String, delta: float) -> void:
	# Held in a tackle: handball only.
	if p.held_timer <= 0.0:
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

## X = mark attempt, Triangle = spoil (or tap in a ruck contest). Press and
## hold as the ball comes, release as it reaches the hands.
func _human_contest_input(p: Player, pre: String) -> void:
	if p.is_down():
		return
	var ruck := ball.is_ruck_ball() or (ball.state == Ball.State.CONTEST and contest_ruck)
	var markable := ball.is_markable() or (ball.state == Ball.State.CONTEST and not contest_ruck)
	var close := p.pos.distance_to(ball.pos) <= Contest.REACH + 3.0
	if p.attempt == Contest.Attempt.NONE and close:
		# Holding the button as the ball comes into range counts as pressing it.
		if markable and Input.is_action_pressed(pre + "kick"):
			_begin_attempt(p, Contest.Attempt.MARK)
		elif (markable or ruck) and Input.is_action_pressed(pre + "handball"):
			_begin_attempt(p, Contest.Attempt.TAP if ruck else Contest.Attempt.SPOIL)
	if p.attempt != Contest.Attempt.NONE and p.attempt_release < 0.0:
		var action := pre + ("kick" if p.attempt == Contest.Attempt.MARK else "handball")
		if p.attempt == Contest.Attempt.MARK:
			p.attempt_speccie = Input.is_action_pressed(pre + "sprint")
		if not Input.is_action_pressed(action):
			p.attempt_release = sim_time

func _begin_attempt(p: Player, kind: int) -> void:
	p.attempt = kind
	p.attempt_press = sim_time
	p.attempt_release = -1.0
	p.attempt_speccie = false

## Square = bump, Circle = tackle. Hold to build strength, release to lurch.
func _human_hit_input(p: Player, pre: String, delta: float) -> void:
	if p.is_stuck() or p.lurch_kind != Player.Hit.NONE or p.attempt != Contest.Attempt.NONE:
		return
	if p.hit_charge == Player.Hit.NONE:
		if Input.is_action_just_pressed(pre + "bump"):
			p.hit_charge = Player.Hit.BUMP
			p.hit_time = 0.0
		elif Input.is_action_just_pressed(pre + "tackle"):
			p.hit_charge = Player.Hit.TACKLE
			p.hit_time = 0.0
		return
	var action := pre + ("bump" if p.hit_charge == Player.Hit.BUMP else "tackle")
	if Input.is_action_pressed(action):
		p.hit_time += delta
	else:
		_start_lurch(p, p.hit_charge, p.hit_strength(), _pick_hit_target(p))

## The direction from the free kick taker over the mark, towards goal.
func _mark_axis() -> Vector2:
	var axis := (fk_spot - fk_run_to).normalized()
	return axis if axis != Vector2.ZERO else Vector2(fk_player.team.attack_sign, 0)

## On the mark, pushing the stick broadly forward turns the kicker to aim
## without moving. Pushing it out to the side steps off the line to play on.
## They can never walk forward over the mark.
func _mark_aim_or_move(p: Player, move: Vector2) -> Vector2:
	if move.length() <= 0.15:
		return Vector2.ZERO
	var axis := _mark_axis()
	if absf(rad_to_deg(axis.angle_to(move))) <= Cfg.MARK_AIM_DEGREES:
		p.facing = move.normalized()
		return Vector2.ZERO
	var fwd := move.dot(axis)
	if fwd > 0.0:
		move -= axis * fwd
	return move

## Walks a human's player onto the mark, then hands over. A stick still held
## toward the kicker from the chase is ignored until it is released once, so
## a 15 m penalty is only given for a deliberate step forward.
func _man_on_mark_move(p: Player, move: Vector2) -> Vector2:
	if not fk_man_set:
		var to := fk_spot - p.pos
		return to.normalized() if to.length() > 0.4 else Vector2.ZERO
	if fk_man_armed:
		return move
	var toward := (fk_player.pos - p.pos).normalized()
	if move.dot(toward) > 0.15:
		return Vector2.ZERO
	fk_man_armed = fk_stage == FkStage.READY
	return move

func set_control(t: Team, p: Player) -> void:
	if t.human == 0 or p == null:
		return
	var old := t.controlled()
	if old == p:
		return
	if old:
		old.human = 0
		old.sprinting = false
		if old.lurch_kind == Player.Hit.NONE:
			old.clear_actions()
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
	if p.held_timer > 0.0:
		p.release_hold()   # got the handball away in the tackle: play on
	if p == fk_player:
		_end_free_kick()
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
		if o.held_timer > 0.0:
			o.release_hold()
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

## Contests for kicks and umpire balls, first-touch catches for everything
## else, and automatic ground-ball pickups with a fumble chance by position.
func _ball_touches() -> void:
	if ball.state == Ball.State.CONTEST:
		if sim_time >= contest_t0 + Contest.WINDOW:
			_resolve_contest()
		return
	if not ball.is_loose():
		return
	if ball.is_markable() or ball.is_ruck_ball():
		_check_contest_start()
		return
	# A contested kick or umpire ball that nobody went for drops to the ground.
	var no_air_catch := ball.state == Ball.State.AIR and ball.contest_done \
		and (ball.last_kind == Ball.Kind.KICK or ball.last_kind == Ball.Kind.UMPIRE)
	var best: Player = null
	var best_d := INF
	for p in players:
		if p.pickup_cooldown > 0.0 or p.is_stuck():
			continue
		if p == ball.last_touch and ball.air_time < Cfg.KICKER_IGNORE_SECONDS:
			continue
		# A kick has to get off the boot before anyone can take it.
		if ball.last_kind == Ball.Kind.KICK and ball.state == Ball.State.AIR and ball.air_time < Cfg.KICK_UNCATCHABLE_SECONDS:
			continue
		var d := p.pos.distance_to(ball.pos)
		var ok := false
		if ball.state == Ball.State.AIR:
			ok = not no_air_catch and ball.z <= Cfg.CATCH_HEIGHT and d <= Cfg.CATCH_RADIUS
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
	_end_free_kick()
	for p in players:
		p.has_ball = false
		p.release_hold()
		p.clear_actions()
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
			# The nearest defender kicks in from the goal square under free kick conditions.
			var gs := restart_team.defend_goal() + Vector2(restart_team.attack_sign * 4.0, 0)
			var taker: Player = _sorted_by_distance(restart_team.players, gs)[0]
			taker.pos = gs
			taker.facing = Vector2(restart_team.attack_sign, 0)
			ball.pos = gs
			award_free(taker, gs, "KICK IN", true)
	pending_restart = Restart.NONE
	for p in players:
		p.frozen = false
	if phase == Phase.BOUNCE:
		# The umpire bounces the ball; it peaks about 0.8 s later.
		ball.launch(Vector2.ZERO, Vector2(randf_range(-1, 1), randf_range(-1, 1)), 1.6, null, Ball.Kind.UMPIRE, 0.3)
	phase = Phase.PLAY

func _centre_bounce() -> void:
	_end_free_kick()
	_place_for_centre_bounce()
	for p in players:
		p.frozen = true
		p.has_ball = false
		p.release_hold()
		p.clear_actions()
		p.down_timer = 0.0
	ball.state = Ball.State.DEAD
	ball.carrier = null
	ball.pos = Vector2.ZERO
	ball.z = 0.0
	ball.last_touch = null
	pending_restart = Restart.NONE
	phase = Phase.BOUNCE
	phase_timer = Cfg.BOUNCE_HOLD_SECONDS
	# Humans start on their ruckman, to contest the bounce.
	for t in teams:
		if t.human != 0:
			for p in t.players:
				if p.role == Cfg.Role.RUCK:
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
	_end_free_kick()
	for p in players:
		p.has_ball = false
		p.release_hold()
		p.clear_actions()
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

# ---------------------------------------------------------------- timers

func _update_timers(delta: float) -> void:
	for p in players:
		p.pickup_cooldown = maxf(0.0, p.pickup_cooldown - delta)
		p.ai_cooldown = maxf(0.0, p.ai_cooldown - delta)
		if p.down_timer > 0.0:
			p.down_timer = maxf(0.0, p.down_timer - delta)
		if p.held_timer > 0.0:
			p.held_timer -= delta
			if p.held_timer <= 0.0:
				var tackler := p.held_by
				p.release_hold()
				if tackler and p.has_ball and phase == Phase.PLAY:
					stats["frees"] += 1
					award_free(tackler, p.pos, "HOLDING THE BALL!")
		# An attempt only lives while a ball is in flight or being contested.
		if p.attempt != Contest.Attempt.NONE and ball.state != Ball.State.AIR and ball.state != Ball.State.CONTEST:
			p.attempt = Contest.Attempt.NONE
			p.attempt_speccie = false

# ---------------------------------------------------------------- bump & tackle

## The opponent a bump or tackle goes at: nearest in front, else nearest close by.
func _pick_hit_target(p: Player) -> Player:
	var best: Player = null
	var best_d := INF
	for o in p.team.opponent.players:
		if o.is_down():
			continue
		var d := o.pos.distance_to(p.pos)
		if d > Cfg.HIT_TARGET_RANGE:
			continue
		# Prefer players in front; anyone within 1.5 m counts.
		if not p.can_see(o.pos) and d > 1.5:
			continue
		if d < best_d:
			best_d = d
			best = o
	return best

func _start_lurch(p: Player, kind: int, strength: float, target: Player) -> void:
	p.hit_charge = Player.Hit.NONE
	p.hit_time = 0.0
	if phase != Phase.PLAY:
		return
	var dir := p.facing
	if target:
		dir = (target.pos - p.pos).normalized()
	var dist := lerpf(Cfg.LURCH_MIN, Cfg.LURCH_MAX, strength)
	var speed := lerpf(Cfg.LURCH_SPEED_MIN, Cfg.LURCH_SPEED_MAX, strength)
	p.lurch_kind = kind
	p.lurch_dir = dir
	p.lurch_speed = speed
	p.lurch_time = dist / speed
	p.lurch_strength = strength
	p.lurch_target = target
	p.facing = dir
	if target and p.pos.distance_to(target.pos) <= Cfg.HIT_CONTACT:
		_resolve_hit(p)

func _update_lurches(delta: float) -> void:
	for p in players:
		if p.lurch_kind == Player.Hit.NONE:
			continue
		p.lurch_time -= delta
		var t := p.lurch_target
		if t and p.pos.distance_to(t.pos) <= Cfg.HIT_CONTACT:
			_resolve_hit(p)
		elif p.lurch_time <= 0.0:
			p.lurch_kind = Player.Hit.NONE
			p.lurch_target = null
			p.vel = Vector2.ZERO

func _knock_down(p: Player) -> void:
	p.release_hold()
	p.clear_actions()
	p.down_timer = Cfg.DOWN_SECONDS
	p.vel = Vector2.ZERO

func _resolve_hit(p: Player) -> void:
	var t := p.lurch_target
	var kind := p.lurch_kind
	var s := p.lurch_strength
	var dir := p.lurch_dir
	p.lurch_kind = Player.Hit.NONE
	p.lurch_target = null
	p.vel = Vector2.ZERO
	if t == null or t.is_down() or phase != Phase.PLAY:
		return
	# The player taking a mark or free kick is protected until play on.
	if t.protected and t == fk_player:
		_penalty()
		return
	if kind == Player.Hit.BUMP:
		stats["bumps"] += 1
		var legal := t.has_ball or t.pos.distance_to(ball.pos) <= Cfg.BUMP_LEGAL_RANGE
		if not legal and randf() < s:
			stats["frees"] += 1
			award_free(t, t.pos, "FREE KICK - LATE BUMP")
			return
		var falls := randf() < s
		if falls:
			_knock_down(t)
		if t.has_ball and (falls or randf() < s * 0.5):
			t.has_ball = false
			t.pickup_cooldown = 0.5
			ball.spill(t.pos + dir * 0.6, dir.rotated(randf_range(-0.6, 0.6)) * randf_range(4.0, 7.0), t)
			show_message("BUMPED IT LOOSE!", 1.2)
			_auto_switch(ball.landing_spot)
		elif falls:
			show_message("BUMP!", 0.8)
		return
	# Tackle: never knocks the ball loose.
	stats["tackles"] += 1
	if t.held_by != null:
		return
	if not t.has_ball:
		stats["frees"] += 1
		award_free(t, t.pos, "FREE KICK - TACKLED WITHOUT THE BALL")
		return
	if randf() < s:
		_knock_down(t)
		stats["frees"] += 1
		award_free(p, t.pos, "FREE KICK - TACKLE!")
		return
	# Held: a moment to get a handball away.
	t.charging = false
	t.held_timer = Cfg.TACKLE_HOLD_SECONDS
	t.held_by = p
	t.ai_react = randf_range(Cfg.AI_HANDBALL_REACT_MIN, Cfg.AI_HANDBALL_REACT_MAX)
	p.holding = t
	show_message("TACKLED! HANDBALL IT!", 1.0)

## AI pressure on the ball carrier: run at them, wind up, and hit.
func _ai_press(p: Player, carrier: Player, delta: float) -> void:
	var d := p.pos.distance_to(carrier.pos)
	_ai_move_to(p, carrier.pos + carrier.vel * 0.2, d > 6.0, delta)
	if p.hit_charge != Player.Hit.NONE:
		p.hit_time += delta
		if p.hit_time >= p.ai_charge_goal or d < 1.4:
			p.ai_cooldown = randf_range(1.2, 2.2)
			_start_lurch(p, p.hit_charge, p.hit_strength(), carrier)
	elif p.ai_cooldown <= 0.0 and d <= 2.6:
		p.hit_charge = Player.Hit.TACKLE if randf() < 0.7 else Player.Hit.BUMP
		p.hit_time = 0.0
		p.ai_charge_goal = randf_range(0.15, 0.9)

func _is_presser(p: Player, carrier: Player) -> bool:
	var d := p.pos.distance_to(carrier.pos)
	if d > 25.0 or p.is_down():
		return false
	var closer := 0
	for m in p.team.players:
		if m != p and not m.is_down() and m.pos.distance_to(carrier.pos) < d:
			closer += 1
	return closer < 2

# ---------------------------------------------------------------- contests

func _check_contest_start() -> void:
	var ruck := ball.is_ruck_ball()
	if ball.z > Cfg.CONTEST_HEIGHT:
		return
	if ruck and ball.vz > 0.0:
		return
	if not ruck and ball.air_time < Cfg.KICK_UNCATCHABLE_SECONDS:
		return
	var reach := Cfg.CONTEST_REACH_RUCK if ruck else Cfg.CONTEST_REACH_MARK
	var someone := false
	for p in players:
		if p.is_stuck():
			continue
		if p == ball.last_touch and ball.air_time < Cfg.KICKER_IGNORE_SECONDS:
			continue
		if p.pos.distance_to(ball.pos) <= reach:
			someone = true
			break
	if not someone:
		return
	# The ball reaches the hands: it hangs here for the timing window.
	contest_t0 = sim_time
	contest_ruck = ruck
	contest_dir = ball.vel.normalized()
	contest_saved_vel = ball.vel
	contest_saved_vz = ball.vz
	ball.state = Ball.State.CONTEST
	for p in players:
		if p.human == 0 and not p.is_stuck() and p.pos.distance_to(ball.pos) <= Contest.REACH:
			_ai_attempt(p, ruck)

func _ai_attempt(p: Player, ruck: bool) -> void:
	var kind := Contest.Attempt.MARK
	if ruck:
		kind = Contest.Attempt.TAP
		p.facing = Vector2(p.team.attack_sign, 0).rotated(randf_range(-0.9, 0.9))
	else:
		var opponents_near := false
		for o in p.team.opponent.players:
			if o.pos.distance_to(ball.pos) <= Contest.REACH:
				opponents_near = true
		var their_kick := ball.last_touch != null and ball.last_touch.team != p.team
		if their_kick and opponents_near:
			var spoil_chance := 0.7 if p.role == Cfg.Role.DEFENDER or p.role == Cfg.Role.RUCK else 0.4
			if randf() < spoil_chance:
				kind = Contest.Attempt.SPOIL
				p.facing = Vector2(p.team.attack_sign, 0).rotated(randf_range(-0.7, 0.7))
	p.attempt = kind
	p.attempt_press = sim_time - 0.4
	if randf() < Cfg.AI_GOOD_TIMING:
		p.attempt_release = sim_time + randf_range(-0.12, 0.15)
	else:
		p.attempt_release = sim_time + (0.35 if randf() < 0.5 else -0.35)
	p.attempt_speccie = kind == Contest.Attempt.MARK and p.role == Cfg.Role.FORWARD \
		and _speccie_blocker(p) != null and randf() < 0.35

## An opponent between this player and the ball, nearer the ball.
func _speccie_blocker(p: Player) -> Player:
	var my_d := p.pos.distance_to(ball.pos)
	for o in p.team.opponent.players:
		if o.is_down() or o.pos.distance_to(ball.pos) >= my_d:
			continue
		var on_line := Geometry2D.get_closest_point_to_segment(o.pos, p.pos, ball.pos)
		if on_line.distance_to(o.pos) <= 2.0:
			return o
	return null

func _resolve_contest() -> void:
	var t0 := contest_t0
	var point := ball.pos
	var participants: Array[Player] = []
	var tried: Array[Player] = []
	for p in players:
		if p.is_stuck() or p.pos.distance_to(point) > Contest.REACH:
			continue
		participants.append(p)
		if p.attempt != Contest.Attempt.NONE:
			tried.append(p)

	# Timing: release within the window of contact. Still holding = too late.
	var good: Array[Player] = []
	var speccie := {}
	for p in tried:
		var release := p.attempt_release if p.attempt_release >= 0.0 else sim_time + 1.0
		var is_speccie := p.attempt == Contest.Attempt.MARK and p.attempt_speccie and _speccie_blocker(p) != null
		if contest_ruck and p.attempt == Contest.Attempt.MARK:
			continue   # nobody can mark a ruck contest
		if Contest.timing_ok(release, t0, is_speccie):
			good.append(p)
			speccie[p] = is_speccie
		elif p.human != 0:
			show_message("TOO EARLY!" if release < t0 else "TOO LATE!", 0.9)

	if good.is_empty():
		_clear_attempts()
		if tried.is_empty() and not contest_ruck:
			# Nobody went for it: the ball carries on to the ground.
			ball.state = Ball.State.AIR
			ball.vel = contest_saved_vel
			ball.vz = contest_saved_vz
			ball.contest_done = true
		else:
			_contest_spill(point, "DROPPED!" if not contest_ruck else "")
		return

	# Who is at the front: the player the ball reaches first along its flight.
	var front: Player = null
	if participants.size() >= 2 and contest_dir != Vector2.ZERO:
		var best := INF
		for p in participants:
			var proj := (p.pos - point).dot(contest_dir)
			if proj < best:
				best = proj
				front = p
	var weights: Array[float] = []
	for p in good:
		var w := 0.0
		if contest_ruck:
			w = Contest.tap_weight(p.role)
		elif p.attempt == Contest.Attempt.MARK:
			w = Contest.mark_weight(p.role, p == front, speccie[p])
		else:
			w = Contest.spoil_weight(p.role, _spoil_position(p, good, point))
		weights.append(w)
	var nearest_opp := Contest.REACH
	for a in participants:
		for b in participants:
			if a.team != b.team:
				nearest_opp = minf(nearest_opp, a.pos.distance_to(b.pos))
	var idx := Contest.pick(weights, Contest.spill_weight(nearest_opp), randf())

	# Speccie falls happen whatever the result.
	var fallers: Array[Player] = []
	for p in good:
		if speccie[p]:
			var blocker := _speccie_blocker(p)
			if blocker and randf() < Cfg.SPECCIE_OPPONENT_FALL:
				fallers.append(blocker)
			if randf() < Cfg.SPECCIE_MARKER_FALL:
				fallers.append(p)
	var kinds: Array[int] = []
	for p in good:
		kinds.append(p.attempt)
	_clear_attempts()

	if idx < 0:
		_contest_spill(point, "SPILLED!" if not contest_ruck else "")
	else:
		var winner := good[idx]
		if contest_ruck:
			stats["taps"] += 1
			_punch(winner, point, randf_range(Cfg.TAP_MIN, Cfg.TAP_MAX), Ball.Kind.TAP)
		elif kinds[idx] == Contest.Attempt.MARK:
			stats["marks"] += 1
			if speccie[winner]:
				stats["speccies"] += 1
			award_free(winner, winner.pos, "SPECCIE!!" if speccie[winner] else "MARK!")
		else:
			stats["spoils"] += 1
			_punch(winner, point, randf_range(Cfg.SPOIL_MIN, Cfg.SPOIL_MAX), Ball.Kind.SPOIL)
			show_message("SPOILED!", 0.9)
	# A held mark still stands if the marker tumbles: they get up, then run back.
	for f in fallers:
		f.down_timer = Cfg.DOWN_SECONDS
		f.vel = Vector2.ZERO

func _spoil_position(p: Player, good: Array[Player], point: Vector2) -> int:
	var mark: Player = null
	for q in good:
		if q.team != p.team and q.attempt == Contest.Attempt.MARK:
			mark = q
			break
	if mark == null or contest_dir == Vector2.ZERO:
		return Contest.SpoilPosition.NO_MARK
	var mine := (p.pos - point).dot(contest_dir)
	var theirs := (mark.pos - point).dot(contest_dir)
	return Contest.SpoilPosition.FRONT_OF_MARK if mine < theirs else Contest.SpoilPosition.BEHIND_MARK

func _clear_attempts() -> void:
	for p in players:
		p.attempt = Contest.Attempt.NONE
		p.attempt_speccie = false

func _contest_spill(point: Vector2, text: String) -> void:
	stats["dropped"] += 1
	var dir := Vector2.from_angle(randf() * TAU)
	ball.spill(point, dir * randf_range(3.5, 7.0), ball.last_touch)
	ball.z = minf(ball.z, 2.0)
	if text != "":
		show_message(text, 0.9)
	_auto_switch(ball.landing_spot)

## Spoils and taps: the ball is punched in the facing direction, then it's loose.
func _punch(p: Player, point: Vector2, dist: float, kind: int) -> void:
	var target := point + p.facing * dist
	ball.launch(point, target, 0.5 + dist * 0.02, p, kind, minf(ball.z, 2.5))
	ball.contest_done = true
	_auto_switch(target)

# ---------------------------------------------------------------- marks & free kicks

## Every mark and free kick runs the same procedure: run back (10 m for a set
## shot within 50 m of goal, a quick 3 m elsewhere), the nearest opponent stands the mark, then a shot clock until play on.
func award_free(p: Player, spot: Vector2, text: String, kick_in := false) -> void:
	_end_free_kick()
	for o in players:
		o.has_ball = false
		o.release_hold()
		if o.lurch_kind != Player.Hit.NONE or o.hit_charge != Player.Hit.NONE:
			o.clear_actions()
	_clear_attempts()
	spot = _clamp_to_field(spot)
	p.down_timer = 0.0
	p.clear_actions()
	ball.hold(p)
	p.has_ball = true
	p.carry_distance = 0.0
	p.ai_hold_time = 0.0
	p.protected = true
	fk_player = p
	fk_spot = spot
	fk_kick_in = kick_in
	var goal := p.team.attack_goal()
	var back := (spot - goal).normalized()
	fk_long = spot.distance_to(goal) <= Cfg.ARC_RADIUS
	var run_back := Cfg.RUN_BACK if fk_long else Cfg.RUN_BACK_QUICK
	fk_run_to = spot if kick_in else _clamp_to_field(spot + back * run_back)
	fk_stage = FkStage.RUN_BACK
	fk_timer = 0.0
	fk_warned = false
	fk_man = null
	fk_man_set = false
	fk_man_armed = false
	if not kick_in:
		var best := INF
		for o in p.team.opponent.players:
			var d := o.pos.distance_to(spot)
			if not o.is_down() and d < best:
				best = d
				fk_man = o
	if p.team.human != 0:
		set_control(p.team, p)
	var opp := p.team.opponent
	if opp.human != 0 and fk_man:
		set_control(opp, fk_man)
	show_message(text, 1.6)

func _end_free_kick() -> void:
	if fk_player:
		fk_player.protected = false
	fk_player = null
	fk_man = null
	fk_stage = FkStage.NONE

func _play_on(text: String) -> void:
	stats["play_ons"] += 1
	if text != "":
		show_message(text, 1.0)
	_end_free_kick()

## 15 m penalty: the free kick moves 15 m closer to goal and starts again.
func _penalty() -> void:
	if fk_player == null:
		return
	stats["penalties"] += 1
	var p := fk_player
	var goal := p.team.attack_goal()
	var d := maxf(fk_spot.distance_to(goal) - Cfg.PENALTY_DISTANCE, 4.0)
	var spot := goal + (fk_spot - goal).normalized() * d
	award_free(p, spot, "15 METRE PENALTY!", fk_kick_in)

func _update_free_kick(delta: float) -> void:
	if fk_player == null:
		return
	var p := fk_player
	if not p.has_ball:
		_end_free_kick()
		return
	if fk_stage == FkStage.RUN_BACK:
		var to := fk_run_to - p.pos
		if to.length() < 0.4:
			fk_stage = FkStage.READY
			fk_timer = 0.0
			p.vel = Vector2.ZERO
			fk_origin = p.pos
			var face := fk_spot - fk_run_to
			p.facing = face.normalized() if face.length() > 0.1 else Vector2(p.team.attack_sign, 0)
			p.ai_hold_time = 0.0
		else:
			p.drive(to.normalized() * clampf(to.length(), 0.6, 1.0), false, delta)
	elif fk_stage == FkStage.READY:
		fk_timer += delta
		var warn := Cfg.SHOT_CLOCK_WARN_50 if fk_long else Cfg.SHOT_CLOCK_WARN
		var call := Cfg.SHOT_CLOCK_PLAY_ON_50 if fk_long else Cfg.SHOT_CLOCK_PLAY_ON
		if fk_timer >= warn and not fk_warned:
			fk_warned = true
			show_message("MOVE IT ON!", 1.2)
		if fk_timer >= call:
			_play_on("PLAY ON!")
			return
		# Moving sideways off the line calls play on.
		var axis := (fk_spot - fk_run_to).normalized()
		var off := p.pos - fk_origin
		var lateral := (off - axis * off.dot(axis)).length() if axis != Vector2.ZERO else off.length()
		if lateral > Cfg.PLAY_ON_SIDEWAYS:
			_play_on("PLAY ON")
			return
	if fk_man and not fk_man_set and fk_man.pos.distance_to(fk_spot) <= 0.5:
		fk_man_set = true
	# A human on the mark must not move toward the kicker.
	if fk_man and fk_man.human != 0 and fk_man_armed and fk_stage == FkStage.READY:
		if fk_man.pos.distance_to(p.pos) < fk_spot.distance_to(p.pos) - 1.5:
			_penalty()

## Seconds left before play on is called, for the HUD.
func shot_clock_left() -> float:
	if fk_stage != FkStage.READY:
		return -1.0
	var call := Cfg.SHOT_CLOCK_PLAY_ON_50 if fk_long else Cfg.SHOT_CLOCK_PLAY_ON
	return maxf(0.0, call - fk_timer)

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
	# Held in a tackle: can't run, but can still get a handball away.
	if p.held_timer > 0.0 and p.has_ball and phase == Phase.PLAY:
		_carrier_ai(p, delta)
		return
	if p.frozen or p.is_stuck() or p.lurch_kind != Player.Hit.NONE:
		p.drive(Vector2.ZERO, false, delta)
		return
	if p == fk_player:
		# The run-back is driven by the free kick procedure.
		if fk_stage == FkStage.READY:
			_carrier_ai(p, delta, true)
		return
	if p == fk_man and fk_player:
		_ai_move_to(p, fk_spot, true, delta)
		p.facing = (fk_player.pos - p.pos).normalized()
		return
	if p.has_ball and phase == Phase.PLAY:
		_carrier_ai(p, delta)
		return
	var carrier := ball.carrier if ball.state == Ball.State.HELD else null
	if carrier and carrier.team != p.team and phase == Phase.PLAY and not carrier.protected \
			and carrier.held_by == null and _is_presser(p, carrier):
		_ai_press(p, carrier, delta)
		return
	p.hit_charge = Player.Hit.NONE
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
func _carrier_ai(p: Player, delta: float, from_mark := false) -> void:
	p.ai_hold_time += delta
	# Held in a tackle: try to get a handball away before time runs out.
	if p.held_timer > 0.0:
		p.ai_react -= delta
		if p.ai_react <= 0.0:
			var mate := _sorted_by_distance(p.team.players, p.pos)[1]
			p.facing = (mate.pos - p.pos).normalized()
			handball(p)
		return
	# Taking a kick from a mark: line up, then dispose of it or play on.
	if from_mark:
		if p.ai_hold_time < (Cfg.AI_SET_SHOT_DELAY if fk_long else Cfg.AI_QUICK_KICK_DELAY):
			return
	var goal := p.team.attack_goal()
	var to_goal := goal - p.pos
	var dist_goal := to_goal.length()
	var nearest_opp := INF
	for o in p.team.opponent.players:
		nearest_opp = minf(nearest_opp, o.pos.distance_to(p.pos))

	var in_range := dist_goal <= Cfg.max_kick(p.role) * Cfg.AI_SHOT_RANGE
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

	if from_mark:
		if p.ai_hold_time > 2.5:
			# Nothing on: play on by stepping off the line.
			p.drive(p.facing.orthogonal(), false, delta)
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
