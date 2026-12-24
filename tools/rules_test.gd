extends SceneTree
## Scripted-input checks for tackles, free kicks, 15 m penalties and marks.
## Run from the project folder:
##   godot --headless --fixed-fps 60 -s tools/rules_test.gd
var m: Match
var fails := 0

func _initialize() -> void:
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	run.call_deferred()

func frames(n: int) -> void:
	for i in n:
		await physics_frame

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		fails += 1

func push(pre: String, v: Vector2) -> void:
	for d: Array in [["_move_right", v.x], ["_move_left", -v.x], ["_move_down", v.y], ["_move_up", -v.y]]:
		if float(d[1]) > 0.001:
			Input.action_press(pre + str(d[0]), float(d[1]))
		else:
			Input.action_release(pre + str(d[0]))

func until_ready() -> void:
	for i in 600:
		if m.fk_stage == Match.FkStage.READY:
			return
		await physics_frame

func park_everyone() -> void:
	for p in m.players:
		p.frozen = true
		p.pos = Vector2(randf_range(-60, 60), 45 if p.team.id == 0 else -45)
		p.vel = Vector2.ZERO
		p.down_timer = 0.0
		p.has_ball = false
		p.release_hold()
		p.clear_actions()

func run() -> void:
	m.start_match(2)
	await frames(80)   # past the bounce hold
	m.clock = 9999.0

	# --- Tackle held to the end with no handball: free to the tackler.
	park_everyone()
	m._end_free_kick()
	var a: Player = m.teams[0].players[3]
	var b: Player = m.teams[1].players[3]
	m.set_control(m.teams[0], a)
	m.set_control(m.teams[1], b)
	a.frozen = false; b.frozen = false
	a.pos = Vector2(-1.5, 0); a.facing = Vector2.RIGHT
	b.pos = Vector2(0, 0)
	m.take_possession(b)
	Input.action_press("p1_tackle"); await frames(3); Input.action_release("p1_tackle")
	await frames(10)
	check("tackle connects (held or down)", b.held_timer > 0.0 or b.is_down() or m.fk_player == a)
	await frames(140)
	check("tackler awarded the free", m.fk_player == a)

	# --- Free kick procedure: a quick 3 m run back outside 50, then sideways = play on.
	await frames(150)
	check("run back finished", m.fk_stage == Match.FkStage.READY)
	check("ran back about 3 m outside 50", absf(a.pos.distance_to(m.fk_spot) - 3.0) < 0.6)
	var dir := a.facing.orthogonal()
	var act := "p1_move_up" if dir.y < 0 else "p1_move_down"
	Input.action_press(act); await frames(40); Input.action_release(act)
	check("moving off the line calls play on", m.fk_player == null and m.stats["play_ons"] >= 1)

	# --- Tackling a player who has the mark: 15 m penalty.
	park_everyone()
	a.frozen = false; b.frozen = false
	a.pos = Vector2(10, 0)
	m.award_free(a, Vector2(10, 0), "TEST FREE")
	await frames(5)
	var spot_before := m.fk_spot
	m.set_control(m.teams[1], b)
	Input.action_press("p2_tackle"); await frames(20)
	# Step in behind the player as they run back to take the kick.
	b.pos = a.pos + (m.fk_run_to - a.pos).normalized() * 1.3
	b.facing = (a.pos - b.pos).normalized()
	Input.action_release("p2_tackle")
	await frames(10)
	check("penalty moves the free 15 m toward goal", m.stats["penalties"] == 1 and absf(spot_before.distance_to(m.fk_spot) - 15.0) < 0.5)
	m._end_free_kick()

	# --- Set shot within 50 m of goal: the full 10 m run back.
	park_everyone()
	a.frozen = false
	a.pos = Vector2(35, 0)
	m.award_free(a, a.pos, "TEST SET SHOT")
	await until_ready()
	check("ran back about 10 m inside 50", absf(a.pos.distance_to(m.fk_spot) - 10.0) < 0.6)

	# --- Aiming from the mark: the stick turns the kicker without playing on.
	for deg: float in [-50.0, -25.0, 25.0, 50.0]:
		push("p1", Vector2.RIGHT.rotated(deg_to_rad(deg)))
		await frames(40)
		check("stick %d degrees off goal aims there" % deg, m.fk_player == a \
			and absf(rad_to_deg(a.facing.angle()) - deg) < 3.0)
		push("p1", Vector2.ZERO)
	m._end_free_kick()

	# --- Standing the mark: a stick held from the chase is not a penalty, a
	# --- fresh step toward the kicker is.
	park_everyone()
	a.frozen = false; b.frozen = false
	a.pos = Vector2(0, 0); b.pos = Vector2(-4, 1)
	m.stats["penalties"] = 0
	push("p2", Vector2.LEFT)
	m.award_free(a, a.pos, "TEST FREE")
	await until_ready()
	await frames(150)
	check("stick still held from the chase gives no penalty", m.stats["penalties"] == 0 and m.fk_man == b)
	check("man is standing on the mark", b.pos.distance_to(m.fk_spot) < 1.0)
	push("p2", Vector2.ZERO)
	await frames(5)
	push("p2", Vector2.LEFT)
	await frames(60)
	push("p2", Vector2.ZERO)
	check("stepping toward the kicker is a 15 m penalty", m.stats["penalties"] == 1)
	m._end_free_kick()

	# --- Short kick: a relaxed tap still finds the teammate, a hold does not.
	for tap: int in [6, 9, 18]:
		park_everyone()
		a.frozen = false
		a.pos = Vector2.ZERO; a.facing = Vector2.RIGHT
		m.set_control(m.teams[0], a)
		m.take_possession(a)
		var mate: Player = m.teams[0].players[4]
		mate.pos = Vector2(12, 4)
		await frames(2)
		Input.action_press("p1_kick"); await frames(tap); Input.action_release("p1_kick")
		await frames(2)
		var found := m.ball.landing_spot.distance_to(mate.pos) < 1.0
		check("%d ms press is a %s kick" % [roundi(tap * 1000 / 60.0), "short" if tap < 12 else "long"], found == (tap < 12))

	# --- A tackled CPU carrier gets some handballs away, but not all.
	var away := 0
	m.teams[1].human = 0
	b.human = 0
	for i in 40:
		park_everyone()
		m._end_free_kick()
		b.pos = Vector2.ZERO
		a.pos = Vector2(-1, 0)
		m.take_possession(b)
		a.frozen = false; b.frozen = false
		m._start_lurch(a, Player.Hit.TACKLE, 0.0, b)
		while b.held_timer > 0.0:
			await physics_frame
		if m.fk_player == null:
			away += 1
	print("CPU handballs out of a tackle: %d / 40" % away)
	check("tackled CPU usually handballs, sometimes gets caught", away >= 20 and away < 40)
	m.teams[1].human = 2
	m.set_control(m.teams[1], b)
	b.human = 2
	m._end_free_kick()

	# --- Marks: lone player releasing on contact.
	var marks := 0
	var trials := 12
	for i in trials:
		park_everyone()
		var kicker: Player = m.teams[0].players[4]
		var catcher: Player = m.teams[0].players[0]
		m.set_control(m.teams[0], catcher)
		catcher.frozen = false
		catcher.pos = Vector2(20, 0)
		kicker.pos = Vector2(0, 0)
		var before: int = m.stats["marks"]
		m.ball.launch(Vector2(0, 0), Vector2(20, 0), 1.4, kicker, Ball.Kind.KICK, 0.5)
		Input.action_press("p1_kick")
		var released := false
		for f in 150:
			await physics_frame
			if not released and m.ball.state == Ball.State.CONTEST:
				Input.action_release("p1_kick")
				released = true
			if m.stats["marks"] > before or (released and m.ball.state != Ball.State.CONTEST):
				break
		Input.action_release("p1_kick")
		if m.stats["marks"] > before:
			marks += 1
		m._end_free_kick()
		await frames(2)
	print("lone marks held: %d / %d" % [marks, trials])
	check("lone marks mostly stick (about 80%)", marks >= 6)

	# --- No attempt: ball carries on to the ground.
	park_everyone()
	var c: Player = m.teams[0].players[0]
	c.pos = Vector2(20, 0)
	m.set_control(m.teams[0], c)
	m.ball.launch(Vector2(0, 0), Vector2(20, 0), 1.4, m.teams[0].players[4], Ball.Kind.KICK, 0.5)
	await frames(100)
	check("unattempted kick lands loose", m.ball.state == Ball.State.GROUND or m.ball.state == Ball.State.HELD)

	print("rules_test: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	quit(1 if fails else 0)
