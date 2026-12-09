# Stdlib issues found while building stormwall_clash

## 1. A scene pass cannot fill RagdollColliders before the ragdoll steps

- **Where:** `stdlib/physics/ragdoll.loft:59` declares `table(RagdollColliders, ...)` inside `schedule ragdoll_sim`. Lines 25–27 say "a pass of the scene's fills it".
- **Repro:** put `pass clash_bracing reads [FrameUniform, AgentsB] writes [RagdollColliders]` before `ragdoll_sim(...)` in `main.loft`. `loft check` then fails with E520 "unknown frame resource RagdollColliders", because a table exists only from the point its schedule declares it.
- **Effect:** the only place a scene pass can write the colliders is after `ragdoll_step` and `ragdoll_commit`. A ragdoll therefore always meets the colliders from the previous frame.
- **Workaround here:** `clash_bracing` runs after `ragdoll_sim` (see the `main.loft` comment). At 60 fps the stale colliders lag the rows by one frame, about 1–2 cm for walking members.
- **Suggested fix (not made, out of scope):** let a scene declare the table before the schedule and pass it in, or give `ragdoll_sim` a `pre:` hook. The same applies to cloth's ClothCollider.

## Resolved at integration (Fable 5.2, 10 December 2026)

1. **Fixed.** `ragdoll_sim` is now `ragdoll_tables` followed by `ragdoll_advance`, and a scene may call the two itself with its collider pass between them. `main.loft` does: `clash_bracing` now runs before the bodies step, so the colliders are this frame's.
