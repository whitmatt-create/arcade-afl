class_name Team
extends RefCounted
## One side: its players, colours, score and which end it attacks.

var id := 0
var name := ""
var color := Color.WHITE
var players: Array[Player] = []
var goals := 0
var behinds := 0
## +1 attacks the goal at +x, -1 attacks the goal at -x. Swaps each quarter.
var attack_sign := 1.0
## 0 = CPU controls every player; 1 or 2 = that human controls one player.
var human := 0
var opponent: Team = null

func _init(p_id: int, p_name: String, p_color: Color) -> void:
	id = p_id
	name = p_name
	color = p_color

func points() -> int:
	return goals * 6 + behinds

func score_text() -> String:
	return "%d.%d (%d)" % [goals, behinds, points()]

## Centre of the goal this team kicks towards.
func attack_goal() -> Vector2:
	return Vector2(attack_sign * Cfg.GOAL_LINE_X, 0)

func defend_goal() -> Vector2:
	return Vector2(-attack_sign * Cfg.GOAL_LINE_X, 0)

func controlled() -> Player:
	for p in players:
		if p.human != 0:
			return p
	return null
