---
name: motion-craft
description: Author and audit Loft character locomotion and acting with planted contacts, capture-point planning, continuous two-link bends and event-driven secondary motion.
---

# Loft motion craft

Start with the bind skeleton. Record the socket, hinge, endpoint, sole offset and stone attachments on each side. Keep a bent rest pose. Work in metres, seconds and one coordinate space. Draw both links from the solved directions and compute the foot or wrist from their sum.

## Plant a step

Carry COM and horizontal velocity. Compute the divergent point with `dcm_point`, request a CMP with `tracking_cmp`, constrain it to the load-bearing soles with `gait::hold`, then integrate the held CMP with `dcm_state_step`. Build the support hull again when contact membership or planted positions change. At lift, choose and latch the next world pin with `capture_landing`. `legs::goal` maps an anatomical home into the deck. A planted end stays in world space as its parent turns. Sample clearance and drift on the solved endpoint. A moving target can look planted from a tracking camera.

## Carry the bend through extension

Initialize `state = limb_bind(hinge-socket, tip-hinge)` from the authored bent triangle in the simulation space. Each fixed tick call `soft_2bone_step(state, target-socket, pole, upper_m, lower_m, max_rad_per_sec, dt)`. Save the returned state. The hinge is `socket + upper_m * state.upper` and the end is `hinge + lower_m * state.lower`. The solver rounds the reach shoulders, transports the bend plane and limits the rotation of each unit link. An infeasible pin or a sudden command can leave a measurable residual. Change the landing, socket height, or action timing when that residual is visible. A pole parallel to the chord supplies zero steering. A bent bind and positive lengths are preconditions.

## Act through the contact

Give each action a wind-up, a destination and time to recover. Feed those changes of equilibrium to `impact_spring`. Persist position **and velocity**. A landing or rib strike injects velocity once on the contact tick. Use its response for chest compression, with shoulder, jaw and brow on their own frequencies and damping. Drive `swing_arc` with signed spring progress so the hand can travel past the target on the same tangent. Time the gaze before the torso, then delay a tightening brow, loose jaw or lifted shoulder according to intent. Check the shape of the held extremes and the transitions at playback speed.

## Prove what the camera saw

A fixed-tick bake gives a seekable study. An interactive controller retains the same states between ticks. Audit the pose consumed by the drawing pass, including angle between consecutive normalized links, bone-length error, world-space drift during contiguous pins, and the moment a pin releases. Sample both simulation and delivery rates. Check the near-extension and pole-crossing cases, including a target reversal. A low numerical bound on rotation cannot certify a lively performance.

The worked 96 Hz, 24 fps example and its readback instrument are in `scenes/monolith_golem/fast_motion_preview.loft` and `scenes/monolith_golem/render_motion.py`. The source takes the initial bind, support changes and acting score all the way to the traced stone attachments.

In a custom WGSL pass, include `stdlib/motion/solve.wgsl` alongside the Loft callbacks. It declares the `SoftLimb` record used by the compiled function signatures.

## Charge through the shoulders

For a gorilla arm-vault, stage the gait in the direction of travel. Reach with both fists, staggering the catches slightly. Latch each fist in world space ahead of its shoulder. Let the elbow open and carry the rising shoulder past that support. Delay the hip crest and gather the bent rear legs underneath the trunk while the arms bear weight. The rear toes then drive as the fists release and reach again. Ease the travel distance and its derivative into the last catch before the planted pivot.

Measure each complete forelimb stance in the same world frame as the drawing pass. Record shoulder height gain and signed shoulder travel relative to the planted fist, rear-toe clearance and transverse hip excursion. A sub-millimetre pin alone says nothing about how the body crosses it.

Deliver motion previews with FFmpeg using `-c:v libx264 -pix_fmt yuv420p -movflags +faststart`. Use stereo 48 kHz AAC for a muxed score. Verify H.264, yuv420p, frame count and duration with ffprobe and confirm the MP4 moov atom precedes mdat.

## Fast wireframe storyboards (zero bespoke Python)

Never write a 1,000-line custom Python camera/projection/PIL script to preview a rig or storyboard. Use the shared analytical wireframe stdlib (`stdlib/debug/wireframe.loft` + `stdlib/debug/wireframe_pass.wgsl`), which compiles directly off your scene's live pose tables (`wire_panel`, `wire_ray`, `wire_sphere_hit`, `wire_segment_hit`, `wire_ring_hit`, `wire_grid_hit`, `wire_sphere_shade`). See the ~60-line working reference in `scenes/monolith_golem/wireframe_storyboard.loft` + `wireframe_emit.wgsl`. When an external job holds the exclusive GPU lock, emit a tiny JSON list of the same `WirePrim` shapes (`spheres`, `segments`, `rings`, `cones`, `orbs`) into `tools/wireframe_board.py` (~300 ms CPU storyboard) instead of duplicating projection code.
