# Monolith comparison cameras

The [selected take](../../agent_notes/2026-12-10_pending_work_and_merge.md) keeps the Moai head and the lunge. In [the wireframe camera](wireframe_storyboard.loft), scrub `sim_time` from 0 to 8.5 seconds. Compare [haul](wireframe_haul.loft), [leap](wireframe_leap.loft), [shaman](wireframe_shaman.loft) and [catapult](wireframe_catapult.loft) with the same framing. The 65 slabs and head use the same table layout. The last two vectors are performance cues and vary between takes.

The [fang](razor_fang.loft), [titan](titan.loft), [crown](volcanic_crown.loft) and [king](flared_king.loft) entries compare the alternative head fields in the current obsidian studio. Vary `look_up` and `mouth_open`. The studies share the current camera and finish. Older custom eyes, lights and post effects remain in the original commits.

## Findings worth carrying forward

* The [stride audit](../../agent_notes/2026-12-21_monolith_studies/stride.md) checks that a loaded shoulder actually crosses its wrist. A pinned foot alone can still look weightless.
* The [film audit](../../agent_notes/2026-12-21_monolith_studies/epic_movie.md) measures clearance at the crown through the cut and checks sound against the decoded frames.
* The [fissure study](../../agent_notes/2026-12-21_monolith_studies/fissures.md) separates surface scale, slope filtering and lighting in the same camera.

[Original evaluations](../../agent_notes/2026-12-21_monolith_studies) describe the historical cameras. Their measurements apply to those revisions. To inspect a complete historical take, read its files with `git show 4f901a6c:scenes/continuum_obsidian_sheet/studio.wgsl` or the corresponding revision below.

| Study | Original revisions |
| --- | --- |
| Lunge, haul, leap, shaman, catapult | `08c9520c`, `f408f79d`, `e672c523`, `0cafca69`, `c0b87827` |
| Fang, titan, crown, king | `089e5258`, `35c8915b`, `07ead3ce`, `a2ee0285` |
| Composite versions in the same order | `39387f50`, `81cd54a6`, `43e3ff0d`, `cbd156a2` |
| Crown clay, black glass, refined head | `3eb34eab`, `20619230`, `82d91205` |
| Stride, epic film, fissures | `bba1824c`, `8b0075d1`, `4f901a6c` |
