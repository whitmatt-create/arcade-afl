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
const SHORT_KICK_TAP_MS := 100       # X released within this is a short kick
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
const CATCH_HEIGHT := 2.6            # placeholder auto-catch until contests land
const CATCH_RADIUS := 1.1
const PICKUP_RADIUS := 0.9
const PICKUP_COOLDOWN := 0.3
const KICKER_IGNORE_SECONDS := 0.35  # kicker can't touch their own kick straight away
const KICK_UNCATCHABLE_SECONDS := 0.3 # nobody can take a kick in its first moments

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
