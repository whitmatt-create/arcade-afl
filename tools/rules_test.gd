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

	# --- Tackle held for 2 s with no handball: free to the tackler.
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

	# --- Free kick procedure: run back 10 m, then sideways = play on.
	await frames(150)
	check("run back finished", m.fk_stage == Match.FkStage.READY)
	check("ran back about 10 m", absf(a.pos.distance_to(m.fk_spot) - 10.0) < 1.0 or m.fk_spot.distance_to(m.fk_run_to) < 10.0)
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
