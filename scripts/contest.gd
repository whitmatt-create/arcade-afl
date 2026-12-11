class_name Contest
## The maths for marking contests, spoils and ruck taps, kept free of scene
## state so it can be unit tested (see tools/contest_test.gd).
##
## Every attempt with good timing gets a weight, a "spill" outcome gets a
## weight that grows as opponents get closer, and one outcome is drawn in
## proportion to the weights (docs/DESIGN.md, Contests).

enum Attempt { NONE, MARK, SPOIL, TAP }

## Release within this many seconds of contact, before or after, to succeed.
const WINDOW := 0.2
const SPECCIE_WINDOW := 0.12
## How close the ball must be for a player to take part.
const REACH := 5.0

const MARK_BASE := 1.0
const SPOIL_BASE := 1.2
const FRONT_MARK_MULT := 1.5          # Matt: 50% advantage from the front
const SPOIL_BEHIND_MARK_MULT := 1.2   # Matt: 20% advantage
const SPOIL_FRONT_OF_MARK_MULT := 1.7 # Matt: 70% advantage
const FORWARD_MARK_MULT := 1.2
const SPOILER_ROLE_MULT := 1.2        # defenders and ruckmen
const SPECCIE_FORWARD_MULT := 1.3
const SPILL_FAR := 0.25
const SPILL_TOUCHING := 0.75

enum SpoilPosition { NO_MARK, BEHIND_MARK, FRONT_OF_MARK }

static func timing_ok(release_time: float, contact_time: float, speccie: bool) -> bool:
	var window := SPECCIE_WINDOW if speccie else WINDOW
	return absf(release_time - contact_time) <= window

static func mark_weight(role: int, at_front: bool, speccie: bool) -> float:
	var w := MARK_BASE
	if at_front or speccie:
		w *= FRONT_MARK_MULT
	if role == Cfg.Role.FORWARD:
		w *= FORWARD_MARK_MULT
		if speccie:
			w *= SPECCIE_FORWARD_MULT
	return w

static func spoil_weight(role: int, position: int) -> float:
	var w := SPOIL_BASE
	if position == SpoilPosition.BEHIND_MARK:
		w *= SPOIL_BEHIND_MARK_MULT
	elif position == SpoilPosition.FRONT_OF_MARK:
		w *= SPOIL_FRONT_OF_MARK_MULT
	if role == Cfg.Role.DEFENDER or role == Cfg.Role.RUCK:
		w *= SPOILER_ROLE_MULT
	return w

## Ruck taps use spoil logic; ruckmen get their spoil bonus.
static func tap_weight(role: int) -> float:
	return SPOIL_BASE * (SPOILER_ROLE_MULT if role == Cfg.Role.RUCK else 1.0)

## 0.25 with the nearest opponent 5 m or more away, up to 0.75 when touching.
static func spill_weight(nearest_opponent_m: float) -> float:
	var t := clampf(1.0 - nearest_opponent_m / REACH, 0.0, 1.0)
	return lerpf(SPILL_FAR, SPILL_TOUCHING, t)

## Returns the index of the winning weight, or -1 for a spill.
## `roll` is a random number in [0, 1).
static func pick(weights: Array[float], spill: float, roll: float) -> int:
	var total := spill
	for w in weights:
		total += w
	var r := roll * total
	for i in weights.size():
		if r < weights[i]:
			return i
		r -= weights[i]
	return -1

## Probability of each outcome, for tests and tuning. Last entry is the spill.
static func odds(weights: Array[float], spill: float) -> Array[float]:
	var total := spill
	for w in weights:
		total += w
	var out: Array[float] = []
	for w in weights:
		out.append(w / total)
	out.append(spill / total)
	return out
