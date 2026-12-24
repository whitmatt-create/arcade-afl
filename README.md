# Arcade AFL

An arcade-style Australian Rules football game in the spirit of NBA Jam, built in Godot 4 (GDScript, 2D).

The design doc lives in `docs/DESIGN.md`. The current build has running, sprinting, player switching, kicking and handballing, bumps and tackles, marking contests (marks, spoils and Speccies), ruck taps, the mark and free kick procedure, role-based AI and a running 4 x 3 minute clock. Placeholder shapes stand in for art.

## Running it

1. Install **Godot 4.8** (standard edition, not .NET) from [godotengine.org/download](https://godotengine.org/download).
2. Clone this repo, open Godot, choose **Import**, and pick `project.godot` in the repo folder.
3. Plug in or pair the DS4 **before** pressing Play (F5), so Godot sees it as controller 1.
4. On the title screen press **X** for 1 player vs CPU, or **Triangle** for 2 players.

For 2 players, a second controller is player 2. Without one, player 2 uses the keyboard.

## Controls

| Action | DS4 | Keyboard (P1) | Keyboard (P2) |
| --- | --- | --- | --- |
| Run | Left stick | WASD | Arrows |
| Sprint (3 s, then 10 s recharge) | R1 | Shift | Numpad 0 |
| Switch to player nearest the ball | L1 | Q | Numpad 3 |
| Short kick to nearest teammate in view (tap) | X tap | J tap | Numpad 1 tap |
| Long kick (hold for distance; more power, less accuracy) | X hold | J hold | Numpad 1 hold |
| Handball to nearest teammate in view | Triangle | K | Numpad 2 |
| Bump (hold for strength, release to lurch) | Square | L | Numpad 4 |
| Tackle (hold for strength, release to lurch) | Circle | U | Numpad 5 |
| Mark: hold as the ball comes, release on contact | X | J | Numpad 1 |
| Aim from a mark or free kick (push wide to step off and play on) | Left stick, forward half | WASD | Arrows |
| Speccie: hold R1 with the mark | R1 + X | Shift + J | Numpad 0 + 1 |
| Spoil, or tap at a bounce or throw-in | Triangle | K | Numpad 2 |
| Handball when tackled (1 s) | Triangle | K | Numpad 2 |
| Pause | Options | Esc | Esc |

All bindings are in Godot's InputMap (Project > Project Settings > Input Map), so you can add or change them there.

## Project layout

| Path | What it is |
| --- | --- |
| `scripts/config.gd` | Every tuning number (field size, speeds, kick ranges, timings) |
| `scripts/match.gd` | The match: input, rules, AI, clock, scoring, camera |
| `scripts/contest.gd` | Mark, spoil and tap odds and the timing window |
| `scripts/player.gd` | A footballer: movement, sprint meter, view cone, drawing |
| `scripts/ball.gd` | Ball flight, bounce and shadow |
| `scripts/field.gd`, `goal_post.gd` | The ground and posts |
| `scripts/hud.gd` | Scoreboard, clock, messages, off-screen arrow |
| `tools/smoke_test.gd` | Plays a full CPU vs CPU match headless and prints counts of marks, tackles and frees |
| `tools/contest_test.gd` | Checks the contest odds against the design doc's examples |
| `tools/rules_test.gd` | Scripted input: tackles, frees, play on, 15 m penalties, aiming and standing the mark, short kick taps, CPU handballs, marks |

Run the tests from the project folder:

```
godot --headless --fixed-fps 60 -s tools/smoke_test.gd
godot --headless -s tools/contest_test.gd
godot --headless --fixed-fps 60 -s tools/rules_test.gd
```
