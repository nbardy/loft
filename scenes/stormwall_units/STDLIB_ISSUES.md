# stdlib issues found while building the unit sheet

Nothing here was changed in `stdlib/`. Each issue has a repro, and a note on
what this scene does instead.

## 1. A scripted soldier cued `CROWD_FALLEN` is drawn standing

- **Where:** `stdlib/crowd/combat_sim.wgsl:87` returns `CrowdIntent(p, m.cue_state, 0.0)` for every
  `CROWD_SCRIPTED` soldier, so his stun is always 0. Line 190 writes that stun to `vel_hp.w`.
  `stdlib/crowd/crowd_rig.wgsl:65,73` takes `fall` from `vel_hp.w` when the state is `CROWD_FALLEN`.
  So `fall` is 0 and every rig draws him upright. A cue of `CROWD_STAGGER` likewise never leans back.
- **Repro:** in any field fragment, return from `crowd_muster` a soldier with
  `flags = CROWD_SCRIPTED`, `cue_state = CROWD_FALLEN`, `cue_phase = 1.0`. Render: he stands, in
  the guard pose `crowd_reach(CROWD_FALLEN) = -0.3` implies. The cull also excludes the fallen
  from the one-capsule blob, so he is drawn at full detail, standing.
- **Effect on Stormwall:** none today. `scenes/stormwall/battlefield.wgsl:152` only cues
  `ENGAGE`, `PARRY` and `STRIKE`. A scene that scripts a hero's death would hit it.
- **Possible fix (owner's call):** let a scripted cue carry its stun, e.g. `cue_phase` doubles as
  stun for `CROWD_FALLEN` and `CROWD_STAGGER`.
- **What I did:** nothing needed it. The sheet scripts every soldier into `CROWD_ENGAGE`, and the
  fall is verified on the CPU (`units_poses.webp`) through `crowd_impostor_fig`'s pose 4, which
  sets `fall` directly.

## 2. The brief's draw bounds omit the far tier's tighter box

- **Where:** `stdlib/crowd/crowd_draw.wgsl:61`. At tier 3 the ray-traced draw's box shrinks to
  x within 0.8 m, y from -0.1 m and z from -0.5 m (unless the soldier is falling).
- **Effect:** a rig that fits the brief's bounds (x 0.9, z from -0.85) can still be clipped in
  `crowd_draw`'s far tier. It matters only to scenes that draw with `crowd_draw`; `mesh_crowd`
  has no screen rectangle to clip against.
- **What I did:** `silhouette_twin.py` checks tier 3 against this box. Three things were cut to
  fit: the spear and pike are 1.95 m and 1.9 m shafts whose grip slides back as they level,
  and the vanguard's carried weapons flare out less than I first drew.

## 3. Known, recorded for completeness: the bannerman does not fit the impostor frame

The standard reaches 3.6 m; the baked frame is 3 m square centred 1.35 m up, so it clips at
2.85 m. As the brief says, the bannerman carries `CROWD_BANNER`, and `crowd_cull_bin` keeps him in
the mid tier at any distance. The twin measures the overflow (0.75 m, `impostor_overflow_m`).
The atlas still bakes his clipped views; nothing samples them while the flag is set.

## Resolved at integration (Fable 5.2, 10 December 2026)

1. **Fixed.** A scripted `CROWD_FALLEN` or `CROWD_STAGGER` takes its progress from `cue_phase`, so the rig lies down or reels.
2. **Fixed in the contract.** `stdlib/crowd/crowd_rig.wgsl` now lists every draw box, the far tier's included. The brief was wrong to omit it.
3. No change: the banner rule stands.
