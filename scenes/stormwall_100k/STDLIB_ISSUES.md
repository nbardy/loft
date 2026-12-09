# stdlib issues found by scenes/stormwall_100k

None of these is patched in `stdlib/`. Each is reproduced by the CPU twin in
`audit_100k.py` (a numpy port of `stdlib/crowd/crowd_pressure.wgsl` and
`crowd_pressure_push` in `stdlib/crowd/combat_sim.wgsl`, stepped at 30 fps), not
by a GPU run: no GPU frame of this scene has been rendered.

## 1. The pressure push jumps when a soldier crosses a cell edge

**Where.** `stdlib/crowd/combat_sim.wgsl`, `crowd_pressure_push` (lines 72–78).
The slope is a central difference of the four cells round the soldier's own
cell, so the push is constant inside a 2 m cell and steps at its edges. It is
recomputed from the field every frame with nothing to smooth it, so any change
of the field (a neighbour crossing a cell changes a count) moves the soldier
on the same frame.

**Repro.**
```sh
uv run scenes/stormwall_100k/audit_100k.py --compare-m1-terrain --out /tmp/a
# audit_100k.json: pressure_with_m1_terrain vs pressure
```
Next to a blocked cell (held at 8) the field falls by about 0.48 a cell, so the
push is 1.2 m (the cap) in the first cell, 0.66 m in the second and 0.31 m in
the third: a soldier walking out of the first cell jumps 0.54 m in one frame.

| | M1's ground (ford in `crowd_terrain`) | this scene's ground (ford in the muster) |
|---|---:|---:|
| blocked cells before the blast | 15,671 | 10,154 (wall, cliffs, beyond the wall) |
| soldiers at the 1.2 m cap | 1,100–1,961 | 83 (citadel reserve against the wall face, far tier) |
| p99 push | 1.2 m | 0.27 m |
| largest one-frame jump, visible near/mid soldier, to 9.4 s | 294 px at 1080 | 241 px at 1080 |
| p99 one-frame jump, all visible soldiers, to 9.4 s | 134 px | 19 px |

What remains in this scene is crush pressure where the front ranks pack more
than 5 to a cell (the seam beside the stream and the duel's ring). Between 1.5
and 5 s about nine non-member near or mid soldiers a frame jump more than
10 px at 1080; the worst one a frame median 23 px. Melee members are drawn
from `clash_physics`, whose slot spring low-passes the same jumps.

**What I did.** Moved the stream channel and the duel ring out of
`crowd_terrain` into the muster (`sw_ford` in `battlefield.wgsl`), so the field
no longer reads a 28 m blocked band through the vanguard. The layout of
standing soldiers is unchanged.

**Suggested fix (stdlib owner).** Sample the field bilinearly between cell
centres and take the gradient of that patch, so the push is continuous in
position; and either ease the push over a few frames or store it per agent
(state already exists here), so it is continuous in time.

## 2. Blocked ground is any cell the terrain moves more than a metre

**Where.** `stdlib/crowd/crowd_pressure.wgsl`, `pressure_sweep` (line 25). A
terrain that squeezes soldiers out of a band evenly (the M1 ford: 20 m either
side of the stream closes up by a fifth) pushes cells deep inside the crowd by
more than a metre, and those cells become walls at pressure 8. That is the
source of issue 1's largest jumps.

**What I did.** As in issue 1. A scene can only avoid it by keeping its
crowd-shaping out of `crowd_terrain`; `combat_sim.loft`'s header does not say so.

## 3. The pressure field has no restart, and its speed is per frame

**Where.** `stdlib/crowd/crowd_pressure.wgsl`. `clash_physics` restarts from
stateless rows after a jump of more than 0.25 s or a step back;
`crowd_pressure` keeps whatever field the last frame left. A scrub, or a
`loft-tools serve` instance reused for another time, starts from a field made
at another time. The twin settles from zero in about 4 frames, so the error
lasts a few frames, but it is not the frame the step sequence would give.
The sweeps are per frame, not per second: the field's steady state does not
depend on frame rate, but how fast it follows the crowd does (about 6 frames,
0.2 s at 30 fps, 0.1 s at 60).

**What I did.** `render_100k.py` steps from t = 0 on a fresh instance and never
renders a frame twice.

## 4. A soldier who falls loses his push at once

**Where.** `stdlib/crowd/combat_sim.wgsl`, `crowd_intent_at` (line 148): the
push applies only while `state != CROWD_FALLEN`, so a soldier pushed 1.2 m who
falls drops back to his unpushed slot in one frame. The twin counts 803 such
falls up to 9.4 s, the largest a 1.2 m jump.

**What I did.** Nothing; recorded. The stdlib could keep the push of the frame
he fell on.

## Resolved at integration (Fable 5.2, 10 December 2026)

1. **Fixed.** `crowd_pressure_push` takes a central difference of the bilinear field, so the push is continuous as a soldier walks, and each sweep now moves a cell a quarter of the way to its relaxed value, so the field follows the crowd over about a second. In the audit the median of the worst one-frame jump on a near or mid soldier between 1.5 and 5 s fell from 24.7 px to 3.2 px at 1080, and nobody is at the 1.2 m cap. Nothing is stored per soldier.
2. **Fixed.** A cell is blocked only when no soldier can stand on it: `pressure_blocked` in `crowd_pressure.wgsl` solves for a point the terrain moves onto the cell's centre and blocks the cell when there is none. Blocked ground also holds 3, not 8.
3. **Half fixed.** `crowd_sim` keeps a clock (`CrowdClock`); on the first frame, a jump of over 0.25 s or a step back the field starts from zero and no soldier is pushed that frame. The sweeps are still per frame, now stated in `combat_sim.loft`.
4. **Fixed.** The fallen keep their push.

`audit_100k.py`'s port of the field was updated to match.
