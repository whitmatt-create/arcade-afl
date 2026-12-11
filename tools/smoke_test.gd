extends SceneTree
## Headless smoke test: plays a full CPU vs CPU match and checks that it ends.
## Run from the project folder:
##   godot --headless --fixed-fps 60 -s tools/smoke_test.gd

var m: Match
var frames := 0
var touches := 0
var last_carrier: Player = null

func _initialize() -> void:
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)

func _process(_delta: float) -> bool:
	frames += 1
	if frames == 2:
		m.start_match(0)
	if m.ball.carrier != null and m.ball.carrier != last_carrier:
		touches += 1
		last_carrier = m.ball.carrier
	if frames % 3600 == 0:
		print("t=%ds Q%d clock=%.0f %s %s  possessions=%d" % [frames / 60, m.quarter, m.clock,
			m.teams[0].score_text(), m.teams[1].score_text(), touches])
	if m.phase == Match.Phase.FULL_TIME:
		print("FULL TIME after %d frames: %s %s vs %s %s, %d possessions" % [frames,
			m.teams[0].name, m.teams[0].score_text(), m.teams[1].name, m.teams[1].score_text(), touches])
		print("stats: ", m.stats)
		return true
	if frames > 60 * 60 * 15:
		push_error("match did not finish")
		return true
	return false
