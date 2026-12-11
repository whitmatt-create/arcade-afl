# Arcade AFL game design doc

Dec 11, 2026 · @Matt

## Overview

A 2D arcade Australian Rules football game in the spirit of NBA Jam: fast, readable, a little exaggerated, built on simplified AFL rules. The first milestone is a quick-play match that feels fun and balanced; power-ups, presentation and stats come after.

- **Engine:** Godot, 2D.
- **View:** top-down with a slight isometric tilt.
- **Players:** up to 2 humans. Modes at launch are Player vs Player and Player vs CPU, on one shared screen.
- **Teams:** 9 a side. Each human controls one player at a time; the rest are AI.
- **Match:** quick play, 4 quarters of 3 minutes.
- **Controller:** PlayStation DS4 is the reference pad.

Items marked **Proposal** are defaults filled in where the brief was silent. Each one is also listed under Open questions and tuning at the end, so they can be confirmed or changed without blocking the first build.

## Field and camera

The ground is an oval at 75% of a typical AFL field's width and about 85% of its length. **Proposal:** 140 m long by 100 m wide (a typical ground is about 165 m by 135 m). All distances in this doc are game metres on that field.

| Feature | Proposal | Note |
| --- | --- | --- |
| Playing area | Oval, 140 m x 100 m | About 85% of 165 m long, 75% of 135 m wide; leaves 40 m between the 50 m arcs |
| 50 m arcs | Drawn at a true 50 m from each goal line | Matches the 50 m shot-clock rule and the forwards' zone |
| Centre square | 37.5 m square | Real 50 m scaled to 75% |
| Centre circle | 7.5 m diameter | Real 10 m scaled |
| Goal square | 9 m deep x 6.4 m wide | Real size, so goal width stays fair |
| Goal gap (between the tall posts) | 6.4 m | Real size |
| Behind gaps (either side) | 6.4 m each | Real size |

**Projection.** Proposal: the simulation runs on a flat 2D plane in metres, with the ball's height as a separate z value. The screen draws that plane with the vertical axis squashed to about 75% and sprites drawn in a three-quarter view, which gives the slight isometric look. The ball has a ground shadow, so height reads clearly during kicks and contests.

**Camera.** The camera follows the ball, smoothed, with a small look-ahead in the direction the ball is travelling. Proposal: it shows about 50 m x 28 m of field at 16:9. When a human's controlled player is off screen, an arrow in that player's colour sits on the screen edge pointing to them. There are no indicators for teammates yet.

## Teams and positions

Each team fields 9 players: 3 forwards, 2 midfielders, 1 ruckman and 3 defenders. Positions differ in kick range, speed and skill at marks, spoils and ground balls. Kick ranges come from the brief; the other numbers are proposals until player stats arrive.

| Position | Count | Max kick | Run speed (proposal) | Marks | Spoils | Ground-ball fumble (proposal) |
| --- | --- | --- | --- | --- | --- | --- |
| Forward | 3 | 60 m | 6.5 m/s | Best (x1.2) | Weaker (x0.9) | 10% |
| Midfielder | 2 | 50 m | 7.0 m/s | Normal (x1.0) | Normal (x1.0) | 5% |
| Ruckman | 1 | 50 m | 6.0 m/s | Normal (x1.0) | Strong (x1.2) | 20% |
| Defender | 3 | 60 m | 6.5 m/s | Normal (x1.0) | Strong (x1.2) | 10% |

The multipliers for marks and spoils feed the contest weights described under Contests. Forwards are also the best at Speccies.

## Controls (DS4)

The same buttons do different things depending on whether your team has the ball, the ball is in a contest, or play is stopped.

| Button | In possession | Without the ball | In a contest (mark) | Ruck contest (bounce, throw-in) |
| --- | --- | --- | --- | --- |
| Left stick | Run, sets facing | Run, sets facing | Position | Position, sets tap direction |
| R1 | Sprint (3 s) | Sprint (3 s) | Hold with X for a Speccie | — |
| L1 | — | Switch to teammate nearest the ball | — | — |
| X tap (under 100 ms) | Short kick | — | — | — |
| X hold | Long kick or shot | — | Mark attempt (release on contact) | — |
| Triangle | Handball | — | Spoil attempt (release on contact) | Tap attempt (release on contact) |
| Square hold | — | Bump | — | — |
| Circle hold | — | Tackle | — | — |
| Options | Pause (proposal, minimal) | Pause | Pause | Pause |

**Player switching.** Switching is automatic, and L1 switches manually to the teammate nearest the ball. Proposal for the automatic rules:

- When your team gains the ball, you take control of the player who has it.
- When the opposition gains the ball, or a kick is launched, you switch to the teammate best placed to reach the ball or its landing spot.
- After any switch there is a 0.3 s lockout, so control does not flicker between two players.

Keyboard controls are deferred.

## Movement, sprint and field of view

The left stick runs in any direction at the position's run speed, scaled by how far the stick is pushed. A player faces the direction of their last stick input, and facing decides where kicks, handballs, spoils and taps go.

**Sprint.** Holding R1 sprints for up to 3 s, then sprint takes 10 s to recharge. Proposal: sprint speed is 1.4x run speed. The meter drains over 3 s and refills over 10 s from empty; sprint can start again only when the meter is full. A small meter under the player shows the state.

**Field of view.** Each player sees a 60° cone (30° either side of facing). Short kicks and handballs only look for teammates inside this cone. Proposal: the controlled player shows a faint cone on the ground, so it is clear why a pass went where it did.

## In possession

The ball carrier has three ways to dispose of the ball, all aimed by facing. If no teammate is in the 60° cone, a short kick or handball goes into space straight ahead at its maximum distance.

| Action | Input | Target | Distance | Accuracy | Can be marked? |
| --- | --- | --- | --- | --- | --- |
| Short kick | X tap, under 100 ms | Nearest teammate in the cone | Up to 20 m | Accurate | Yes, if it travels 10 m or more |
| Long kick | X hold | Straight ahead | Grows with hold, up to 60 m (F, D) or 50 m (M, R) | Falls as power rises | Yes, if it travels 10 m or more |
| Handball | Triangle | Nearest teammate in the cone | Up to 10 m | Very accurate | No, first touch takes it |

**Long kick, proposal.** Power ramps from 20 m to the player's maximum over 1.0 s of holding, and stays at maximum if held longer. Release kicks. Scatter grows with power, from ±2° at 20 m to ±12° at maximum. A power bar shows above the player while X is held.

**Bouncing.** A player running with the ball bounces it automatically every 15 m of carry. Each bounce has a 15% chance of being fumbled: the ball bounces away and is loose. Proposal: a fumbled bounce squirts 3 to 6 m away, within 45° of the running direction.

## Shots for goal and the aimer

The aimer appears automatically when the ball carrier is within their maximum kick range of the goal they attack (60 m for forwards and defenders, 50 m for midfielders and ruckmen). Proposal: it also needs the goal to be within 90° of the player's facing, so it does not pop up while running away from goal.

**How it works.** A bar spans the goal face, from the outer edge of one behind gap to the other, with the goal gap highlighted. A marker sweeps left and right across it.

1. The marker's position at the moment X is first pressed sets the aim. Starting the press with the marker in the goal gap aims the kick on target.
2. Holding X sets power, as with a long kick. A target-distance tick on the power bar shows how much power reaches the goal line.
3. Releasing kicks. The ball flies at the aimed line, plus the normal power scatter. Too little power falls short; extra power reaches but scatters more.

**Sweep speed, proposal.** One full sweep takes 1.6 s for a 15 m shot straight in front, speeding up to 0.6 s at maximum range or at the sharpest angle. Distance and angle each add to the speed.

A tap of X under 100 ms while the aimer shows is still a short kick to a teammate, so a player can pass instead of shooting.

## Bump and tackle

Both are held: the longer the hold, the stronger the hit, from 10% at the weakest to 100% at full strength. On release the player lurches up to 2 m toward the target, and a longer hold makes the lurch longer and faster. Proposal: full strength is reached after 1.0 s of holding, and the player moves at 60% speed while holding.

Strength is the chance that the target falls. A full-strength hit always floors them; a 10% hit rarely does. Proposal: a fallen player stays down for 1.5 s.

**Bump (Square).** A bump is legal on the ball carrier or on anyone within 5 m of the ball.

- If the target carries the ball and falls, the ball spills loose. Proposal: if they stay up, the ball still spills with a chance of half the strength.
- An illegal bump (target more than 5 m from the ball) may give the bumped player a free kick. Proposal: the chance equals the bump strength.

**Tackle (Circle).** A tackle can never knock the ball loose.

- Tackling a player without the ball gives them a free kick.
- If a tackled ball carrier falls, the tackler gets a free kick at once.
- If they stay up, they have 2 s to handball. A handball is play on. If 2 s pass, the tackler gets a free kick. Proposal: the tackled player is held in place and cannot kick during those 2 s.

A player who is taking a mark or free kick cannot be bumped or tackled until play on. Doing so gives them a new free kick 15 m closer to goal.

## Contests

A contest happens when a kicked ball that has travelled at least 10 m comes within 5 m reach of one or more players. Handballs, spoils and ruck taps never create a contest: the first player to touch the ball takes it and play goes on.

**Inputs.** Press and hold X (mark) or Triangle (spoil) when the ball is within 5 m, then let go as the ball reaches the hands. A release within 0.2 s of contact, before or after, counts. A release outside that window fails. A player who presses nothing takes no part. AI players choose mark or spoil by role and situation.

**Resolving a contest, proposal.** Every attempt with good timing gets a weight. A "spill" outcome also gets a weight, and one outcome is drawn in proportion to the weights.

| Factor | Weight multiplier | Source |
| --- | --- | --- |
| Mark, base | 1.0 | Proposal |
| Spoil, base | 1.2 | Brief: spoils succeed more often than marks |
| Mark from the front of the contest | x1.5 | Matt: 50% advantage over a mark from the rear |
| Spoil from behind a mark attempt | x1.2 | Matt: 20% advantage |
| Spoil from in front of a mark attempt | x1.7 | Matt: 70% advantage |
| Forward marking | x1.2 | Brief: forwards better at marks |
| Defender or ruckman spoiling | x1.2 | Brief: defenders and ruckmen better at spoils |

"Front" means the player the ball reaches first along its flight path. The spill weight grows as opponents get closer: 0.25 when the nearest opponent is 5 m or more away, rising to 0.75 when they are touching. With nobody else near, a lone mark succeeds about 80% of the time and a lone spoil about 83%.

Example: a forward marks from the front (1.0 x 1.5 x 1.2 = 1.8) against a defender spoiling from behind (1.2 x 1.2 x 1.2 = 1.73), with the two 2 m apart (spill 0.55). The mark sticks 44% of the time, the spoil wins 42%, and the ball spills 14%.

**Outcomes.**

- **Mark:** a free kick to the marker (see Marks and free kicks).
- **Spoil:** the ball is punched up to 20 m in the spoiler's facing direction. Proposal: 12 to 20 m. Play on.
- **Spill or dropped mark:** the ball drops at the contact point and bounces 1 to 4 m. Play on.

**Speccie.** A spectacular mark, hard to pull off.

- **When:** in a marking contest, with an opponent between the player and the ball as it arrives. Proposal: the opponent is within 2 m of the line from the player to the ball, and nearer the ball.
- **Input:** hold R1 and X together, and release X on contact. Holding R1 here does not use sprint.
- **Effect, proposal:** the player launches over the opponent and counts as being at the front (x1.5). The timing window tightens to 0.12 s. Forwards get an extra x1.3.
- **Falls, proposal:** the opponent falls 50% of the time. The marker falls 30% of the time, even when the mark is held; a held mark still stands.

**Ruck contests.** Centre bounces and throw-ins use the same contest logic with Triangle only; nobody can mark. A winning tap sends the ball 10 to 15 m (proposal) in the tapper's facing direction, which the left stick sets, and it is then a loose ball. Ruckmen get their spoil bonus (x1.2) on taps.

## Marks and free kicks

Every mark and every free kick (from tackles, bumps, 15 m penalties and kick-ins after a behind) runs the same procedure.

1. Play stops at the spot of the mark or infringement.
2. The player runs back 10 m from that spot automatically. Proposal: straight back, away from the goal they attack.
3. The opposition player nearest the spot runs to it and stands the mark. If a human controls that player, they may move sideways or back but not toward the kicker.
4. Once the run-back ends, the shot clock starts. The player can kick, handball, or move sideways off their line to play on. Proposal: a sideways move of more than 1 m calls play on, and pushing the stick toward goal does nothing.
5. If they do nothing, the umpire warns "Move it on", then calls "Play on" and the ball is live.

| Where the mark or free is | "Move it on" warning | "Play on" called |
| --- | --- | --- |
| Within 50 m of the goal being attacked | 10 s | 13 s |
| Anywhere else | 3 s | 5 s |

**Protection and penalties.** Until play on, the player with the free cannot be bumped or tackled. The player on the mark cannot move toward them. Either breach gives a 15 m penalty: the free moves 15 m closer to goal and the procedure restarts.

**Kick-in after a behind.** The defending team takes the ball in the goal square under free-kick conditions. Proposal: there is no player on the mark, and opponents must stay 10 m away until play on.

## Loose balls, out of bounds and scoring

**Loose balls.** A player who runs over a loose ball picks it up automatically, with a fumble chance by position (see Teams and positions). Proposal: a fumble knocks the ball 1 to 3 m away and that player cannot pick it up again for 0.3 s. The ball bounces erratically, turning up to 30° at random on each bounce. Soccering the ball off the ground comes later.

**Out of bounds.** When the ball crosses the boundary line, including a kick out on the full, the umpire throws it back in from where it crossed. The throw travels about 20 m toward the centre of the ground (proposal: 15 to 25 m, within 15° of the centre). Nearby players run to where it will land, and it is decided by a ruck contest with Triangle and no marks. Proposal: the 2 nearest players from each team go to the contest, and the throw comes 2 s after the ball went out.

**Scoring.** Each end has 4 posts: 2 tall goal posts in the middle and a shorter behind post either side.

| What happens | Result |
| --- | --- |
| Kicked between the goal posts | Goal, 6 points |
| Handballed between the goal posts | Behind, 1 point |
| Kicked or handballed through either behind gap | Behind, 1 point |
| Hits a goal post | Behind, 1 point |
| Hits a behind post | Out of bounds: throw-in |
| Touched by any player (spoil, tap) then through the goal posts | Behind, 1 point (proposal, as in real AFL) |
| Defender puts it through their own goals | Behind, 1 point to the attacking team (proposal: rushed behind) |

Height does not matter: any ball crossing the line between the posts counts. After a goal, play restarts with a centre bounce. After a behind, the defending team kicks in from the goal square.

## Clock and match structure

A quick-play match is 4 quarters of 3 minutes. The clock runs the whole time, through marks, frees, throw-ins and goal celebrations.

- **Start of each quarter:** a centre bounce.
- **Centre bounce setup, proposal:** each team's ruckman and 2 midfielders start in the centre square, forwards in their attacking 50, defenders in their defensive 50, each defender next to a forward. Players are held until the umpire bounces the ball, which peaks 0.8 s later for the ruck contest.
- **Ends, proposal:** teams change ends every quarter, as in real AFL.
- **Breaks, proposal:** a 3 s score card between quarters.
- **Siren, proposal:** the siren ends the quarter at once, except that a player who marked or won a free before it still takes their kick.
- **Draw, proposal:** a draw stands in quick play.

## AI behaviour

The 8 uncontrolled players on each team, and the whole CPU team, follow role-based rules.

| Role | With the ball (attacking) | Without the ball (defending) |
| --- | --- | --- |
| Forwards | Stay within 50 m of the goal they attack: one near the goal square, one out to the left, one out to the right. Lead into space for a pass. | Hold their zone and push up to block the opposition's kick-in or switch. |
| Midfielders | Faster; work the middle of the ground, run into space, link up, occasionally kick goals. | Chase the ball, help defend, and pick up loose balls. |
| Ruckman | Follows the ball; contests centre bounces, throw-ins and high balls. | Same, and drops back to spoil. |
| Defenders | Run into space to offer an outlet. | Man up on one forward each (proposal: matched at the centre bounce) and follow or intercept their leads. |

**Shared rules, proposal.**

- Loose ball: the 2 nearest players from each team chase it; the rest hold shape.
- Contests: players within 5 m of a kick's landing spot attempt a mark or a spoil based on their role and whether they are in front or behind.
- Ball carrier: shoot when the aimer would show and the angle is fair; otherwise pass to the best leading teammate in the cone; when tackled, handball within the 2 s.
- Reaction time: 0.25 s, and AI release timing within the 0.2 s window 80% of the time. Both are the main difficulty knobs later.

## Later features

These are planned but out of scope until the core gameplay is fun and balanced.

- **Arcade extras and power-ups:** turbo, "on fire" streaks, huge hits, an announcer and other NBA Jam-style exaggeration.
- **Player stats and abilities:** feed into marks, spoils, Speccies, bump and tackle strength, kicking and pickups.
- **Soccering the ball** off the ground, with its own control.
- **Presentation:** team names and colours, art style, sound, menus and a full pause menu.
- **Keyboard controls.**
- **Teammate indicators** for off-screen players.
- **More modes:** co-op against the CPU, CPU difficulty levels, extra time or golden point for draws.
- **Rule depth:** free kick for out on the full, ball-ups from stalled tackles.

## Open questions and tuning

The first build uses these proposals. Most important first; all are easy to change in code.

| # | Question | Proposal used |
| --- | --- | --- |
| 1 | How do the 50% / 20% / 70% advantages combine into a probability? | Weighted draw between attempts plus a spill outcome (see Contests) |
| 2 | Field size, and does "within 50 m" mean true metres? | 140 m x 100 m oval with true-metre 50 m arcs, 40 m apart (Matt: length extended by 16 m) |
| 3 | Is 100 ms long enough to register a tap? | 100 ms as given; 150 ms is the fallback if taps turn into kicks |
| 4 | Does the aimer also need the player to face the goal? | Yes, goal within 90° of facing |
| 5 | How does sprint recharge after a partial sprint? | Meter refills over 10 s from empty; can only start again when full |
| 6 | Is the 60° view cone drawn on screen? | Faint cone for the controlled player |
| 7 | Does a bumped ball carrier who stays up still lose the ball? | Yes, at half the bump strength |
| 8 | Chance of a free for an illegal bump? | Equal to the bump strength |
| 9 | Speccie numbers | Counts as front, 0.12 s window, forwards x1.3; opponent falls 50%, marker 30% |
| 10 | Teams change ends each quarter? | Yes |
| 11 | Kick-in rules after a behind | No player on the mark; opponents 10 m away |
| 12 | Touched balls and rushed behinds | Both are behinds, as in real AFL |
| 13 | Siren while a mark or free is pending | The kick is still taken |
| 14 | Draws in quick play | The draw stands |
| 15 | Run speeds, sprint multiplier, fumble rates, kick power ramp and scatter, spoil and tap distances, aimer sweep speed | Values in each section; first targets for playtesting |
