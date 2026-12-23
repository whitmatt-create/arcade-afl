class_name Cfg
## Tuning values for the game, in one place.
## Distances are game metres, times are seconds, speeds are metres per second.
## Numbers come from Matt's brief or from docs/DESIGN.md (marked "proposal" there).

# --- Field: 140 m x 100 m oval (Matt, design doc) ---
const FIELD_HALF_LENGTH := 70.0      # oval half length (x)
const FIELD_HALF_WIDTH := 50.0       # oval half width (y)
const GOAL_LINE_X := 68.5            # goal line sits just inside the oval ends
const GOAL_POST_Y := 3.2             # tall posts: 6.4 m goal gap
const BEHIND_POST_Y := 9.6           # short posts: 6.4 m behind gaps either side
const GOAL_SQUARE_DEPTH := 9.0
const CENTRE_SQUARE := 37.5
const CENTRE_CIRCLE_RADIUS := 3.75
const ARC_RADIUS := 50.0

# --- View ---
const PX_PER_M := 24.0               # about 53 m of field across a 1280 px screen
const ISO_SQUASH := 0.75             # vertical squash for the slight isometric tilt
const HEIGHT_PX_PER_M := 20.0        # how far the ball rises on screen per metre of height

# --- Match ---
const QUARTERS := 4
const QUARTER_SECONDS := 180.0
const QUARTER_BREAK_SECONDS := 3.0
const BOUNCE_HOLD_SECONDS := 1.0     # players held before the umpire bounces

# --- Movement ---
const SPRINT_MULT := 1.4
const SPRINT_SECONDS := 3.0
const SPRINT_RECHARGE_SECONDS := 10.0
const FOV_DEGREES := 60.0
const SWITCH_LOCKOUT := 0.3
const ACCEL := 30.0                  # how quickly players reach running speed
const PLAYER_RADIUS := 0.6

# --- Disposals ---
const SHORT_KICK_TAP_MS := 180       # X released within this is a short kick
const SHORT_KICK_MAX := 20.0
const HANDBALL_MAX := 10.0
const LONG_KICK_MIN := 20.0
const LONG_KICK_RAMP_SECONDS := 1.0  # hold time to reach full power
const LONG_KICK_SCATTER_MIN_DEG := 2.0
const LONG_KICK_SCATTER_MAX_DEG := 12.0
const SHORT_KICK_SCATTER_DEG := 1.5
const HANDBALL_SCATTER_DEG := 1.0

# --- Ball ---
const GRAVITY := 9.8
const BOUNCE_EVERY_M := 15.0
const BOUNCE_FUMBLE_CHANCE := 0.15
const CATCH_HEIGHT := 2.6            # first touch takes handballs, spoils, taps and short kicks
const CATCH_RADIUS := 1.1
const PICKUP_RADIUS := 0.9
const PICKUP_COOLDOWN := 0.3
const KICKER_IGNORE_SECONDS := 0.35  # kicker can't touch their own kick straight away
const KICK_UNCATCHABLE_SECONDS := 0.3 # nobody can take a kick in its first moments

# --- Bump and tackle ---
const HIT_FULL_SECONDS := 1.0        # hold time for a full-strength hit
const HIT_MIN_STRENGTH := 0.1        # weakest hit is 10%
const HIT_CHARGE_SPEED_MULT := 0.6   # run at 60% while holding Square/Circle
const LURCH_MIN := 0.6
const LURCH_MAX := 2.0               # lurch up to 2 m toward the target
const LURCH_SPEED_MIN := 5.0
const LURCH_SPEED_MAX := 10.0
const HIT_TARGET_RANGE := 3.5        # how far away a target can be picked
const HIT_CONTACT := 1.4             # distance at which a lurch connects (players keep 1.2 m apart)
const DOWN_SECONDS := 1.5
const TACKLE_HOLD_SECONDS := 1.0     # time to handball when tackled
const BUMP_LEGAL_RANGE := 5.0        # bump legal within 5 m of the ball

# --- Contests ---
const MARK_MIN_KICK := 10.0          # a kick must travel 10 m to be marked
const CONTEST_HEIGHT := 3.0          # ball is in reach below this height
const CONTEST_REACH_MARK := 1.5
const CONTEST_REACH_RUCK := 2.0
const SPOIL_MIN := 12.0
const SPOIL_MAX := 20.0
const TAP_MIN := 10.0
const TAP_MAX := 15.0
const SPECCIE_OPPONENT_FALL := 0.5
const SPECCIE_MARKER_FALL := 0.3
const AI_GOOD_TIMING := 0.8          # AI releases in the window 80% of the time
const AI_REACTION := 0.25
# How long a tackled AI takes to find a handball. Beyond the hold time it is caught.
const AI_HANDBALL_REACT_MIN := 0.15
const AI_HANDBALL_REACT_MAX := 1.25
const AI_SHOT_RANGE := 0.65          # AI shoots within this share of its max kick, else looks for a pass
const AI_SET_SHOT_DELAY := 0.8       # AI lines up a set shot within 50 m
const AI_QUICK_KICK_DELAY := 0.3     # and moves the ball on quickly elsewhere

# --- Marks and free kicks ---
const RUN_BACK := 10.0               # set shots: marks and frees within 50 m of goal
const RUN_BACK_QUICK := 3.0          # everywhere else, to keep play moving
const MARK_AIM_DEGREES := 60.0       # stick within this of straight ahead aims; wider steps off the mark
const PENALTY_DISTANCE := 15.0
const PLAY_ON_SIDEWAYS := 1.0        # moving off the line this far calls play on
const SHOT_CLOCK_WARN := 3.0
const SHOT_CLOCK_PLAY_ON := 5.0
const SHOT_CLOCK_WARN_50 := 10.0     # within 50 m of goal
const SHOT_CLOCK_PLAY_ON_50 := 13.0

enum Role { FORWARD, MIDFIELD, RUCK, DEFENDER }

const ROLE_NAMES := {
	Role.FORWARD: "F", Role.MIDFIELD: "M", Role.RUCK: "R", Role.DEFENDER: "D",
}

## Per-position numbers from the design doc.
static func max_kick(role: int) -> float:
	return 60.0 if role == Role.FORWARD or role == Role.DEFENDER else 50.0

static func run_speed(role: int) -> float:
	match role:
		Role.MIDFIELD: return 7.0
		Role.RUCK: return 6.0
	return 6.5

static func ground_fumble_chance(role: int) -> float:
	match role:
		Role.MIDFIELD: return 0.05
		Role.RUCK: return 0.20
	return 0.10

## Converts a field position (metres) and height to screen pixels.
static func to_screen(p: Vector2, z: float = 0.0) -> Vector2:
	return Vector2(p.x * PX_PER_M, p.y * PX_PER_M * ISO_SQUASH - z * HEIGHT_PX_PER_M)

## True if the point is inside the oval.
static func in_oval(p: Vector2) -> bool:
	var nx := p.x / FIELD_HALF_LENGTH
	var ny := p.y / FIELD_HALF_WIDTH
	return nx * nx + ny * ny <= 1.0
