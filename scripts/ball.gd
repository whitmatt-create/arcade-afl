class_name Ball
extends Node2D
## The football. Simulated on the flat field plane (pos, in metres) with a
## separate height (z). Drawn with a ground shadow so height reads clearly.

enum State { HELD, AIR, GROUND, DEAD, CONTEST }
enum Kind { NONE, KICK, HANDBALL, BOUNCE, SPILL, UMPIRE, SPOIL, TAP }

var state: int = State.DEAD
var pos := Vector2.ZERO
var z := 0.0
var vel := Vector2.ZERO
var vz := 0.0
var carrier: Player = null
## Who last disposed of the ball, and how. Scoring and catching rules use this.
var last_touch: Player = null
var last_kind: int = Kind.NONE
var air_time := 0.0
var landing_spot := Vector2.ZERO
var launch_pos := Vector2.ZERO
## Set once a contest has been decided, so the same flight can't be contested twice.
var contest_done := false

func hold(p: Player) -> void:
	state = State.HELD
	carrier = p
	last_touch = p
	vel = Vector2.ZERO
	vz = 0.0

## Launches the ball so it lands at `target` after `flight_time` seconds.
func launch(from: Vector2, target: Vector2, flight_time: float, by: Player, kind: int, start_z := 0.6) -> void:
	state = State.AIR
	carrier = null
	pos = from
	z = start_z
	flight_time = maxf(flight_time, 0.15)
	vel = (target - from) / flight_time
	# Solve for the vertical speed that brings the ball back to the ground on time.
	vz = (Cfg.GRAVITY * flight_time * 0.5) - start_z / flight_time
	last_touch = by
	last_kind = kind
	air_time = 0.0
	landing_spot = target
	launch_pos = from
	contest_done = false

## Knocks the ball loose along the ground.
func spill(from: Vector2, velocity: Vector2, by: Player, kind := Kind.SPILL) -> void:
	state = State.GROUND
	carrier = null
	pos = from
	z = 0.3
	vel = velocity
	vz = 2.0
	last_touch = by
	last_kind = kind
	air_time = 0.0
	landing_spot = from + velocity * 0.8
	launch_pos = from
	contest_done = true

func is_loose() -> bool:
	return state == State.AIR or state == State.GROUND or state == State.CONTEST

## A kicked ball that has travelled far enough can be marked or spoiled.
func is_markable() -> bool:
	return state == State.AIR and last_kind == Kind.KICK and not contest_done \
		and pos.distance_to(launch_pos) >= Cfg.MARK_MIN_KICK

## Umpire bounces and throw-ins are decided by a ruck contest.
func is_ruck_ball() -> bool:
	return state == State.AIR and last_kind == Kind.UMPIRE and not contest_done

func physics_step(delta: float) -> void:
	match state:
		State.HELD:
			if carrier:
				pos = carrier.pos + carrier.facing * 0.45
				z = 0.9
		State.AIR, State.GROUND:
			air_time += delta
			pos += vel * delta
			vz -= Cfg.GRAVITY * delta
			z += vz * delta
			if z <= 0.0:
				z = 0.0
				if state == State.AIR:
					state = State.GROUND
				# Erratic Aussie-rules bounce: lose energy, wobble direction.
				if absf(vz) > 1.2:
					vz = -vz * 0.45
					vel = vel.rotated(deg_to_rad(randf_range(-30.0, 30.0))) * 0.7
				else:
					vz = 0.0
			if state == State.GROUND and z <= 0.0:
				vel = vel.move_toward(Vector2.ZERO, 6.0 * delta)
	position = Cfg.to_screen(pos)
	queue_redraw()

func _draw() -> void:
	if state == State.DEAD:
		return
	# Shadow on the ground, shrinking as the ball rises.
	var s := clampf(1.0 - z / 25.0, 0.4, 1.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, 6.0 * s, Color(0, 0, 0, 0.35))
	draw_set_transform(Vector2(0, -z * Cfg.HEIGHT_PX_PER_M), 0.0, Vector2(1.0, 0.7))
	var r := 6.0 + clampf(z * 0.25, 0.0, 4.0)
	draw_circle(Vector2.ZERO, r, Color(0.75, 0.13, 0.1))
	draw_line(Vector2(-r * 0.6, 0), Vector2(r * 0.6, 0), Color.WHITE, 1.5)
	draw_set_transform(Vector2.ZERO)
