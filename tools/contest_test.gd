extends SceneTree
## Checks the contest maths against the worked examples in docs/DESIGN.md.
## Run from the project folder:
##   godot --headless -s tools/contest_test.gd

var failures := 0

func _initialize() -> void:
	# Lone mark about 80%, lone spoil about 83% (spill weight 0.25 with nobody near).
	var lone_mark := Contest.odds([Contest.mark_weight(Cfg.Role.MIDFIELD, false, false)] as Array[float], Contest.spill_weight(5.0))
	_near("lone mark", lone_mark[0], 0.80)
	var lone_spoil := Contest.odds([Contest.spoil_weight(Cfg.Role.MIDFIELD, Contest.SpoilPosition.NO_MARK)] as Array[float], Contest.spill_weight(5.0))
	_near("lone spoil", lone_spoil[0], 0.83)

	# Forward marking from the front vs defender spoiling from behind, 2 m apart:
	# mark 44%, spoil 42%, spill 14%.
	var mark := Contest.mark_weight(Cfg.Role.FORWARD, true, false)
	var spoil := Contest.spoil_weight(Cfg.Role.DEFENDER, Contest.SpoilPosition.BEHIND_MARK)
	_near("front forward mark weight", mark, 1.8)
	_near("defender spoil from behind weight", spoil, 1.728)
	var odds := Contest.odds([mark, spoil] as Array[float], Contest.spill_weight(2.0))
	_near("example mark", odds[0], 0.44)
	_near("example spoil", odds[1], 0.42)
	_near("example spill", odds[2], 0.14)

	# Advantages from Matt's answers.
	_near("front vs rear mark", Contest.mark_weight(Cfg.Role.MIDFIELD, true, false) / Contest.mark_weight(Cfg.Role.MIDFIELD, false, false), 1.5)
	_near("spoil in front of mark", Contest.spoil_weight(Cfg.Role.MIDFIELD, Contest.SpoilPosition.FRONT_OF_MARK) / Contest.SPOIL_BASE, 1.7)
	_near("spoil behind mark", Contest.spoil_weight(Cfg.Role.MIDFIELD, Contest.SpoilPosition.BEHIND_MARK) / Contest.SPOIL_BASE, 1.2)

	# Timing window: 0.2 s either side, 0.12 s for a Speccie.
	_check("release 0.19 s late is good", Contest.timing_ok(10.19, 10.0, false))
	_check("release 0.21 s early fails", not Contest.timing_ok(9.79, 10.0, false))
	_check("speccie 0.15 s late fails", not Contest.timing_ok(10.15, 10.0, true))

	# pick() follows the weights.
	_check("pick first", Contest.pick([1.0, 1.0] as Array[float], 1.0, 0.1) == 0)
	_check("pick second", Contest.pick([1.0, 1.0] as Array[float], 1.0, 0.5) == 1)
	_check("pick spill", Contest.pick([1.0, 1.0] as Array[float], 1.0, 0.9) == -1)

	# Hit strength: 10% on a tap, 100% after a second.
	_near("weakest hit", Match.hit_strength(0.0), 0.1)
	_near("full hit", Match.hit_strength(1.5), 1.0)

	print("contest_test: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)

func _near(label: String, got: float, want: float) -> void:
	if absf(got - want) > 0.01:
		failures += 1
		print("FAIL %s: got %.3f, want %.3f" % [label, got, want])

func _check(label: String, ok: bool) -> void:
	if not ok:
		failures += 1
		print("FAIL " + label)
