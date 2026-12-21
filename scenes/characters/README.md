# Animal and coat studies

Each entry uses the current repository library. Open a camera file directly with `loft check --offline`. The linked logs refer to the original parameter sweeps. Use the source commit for a complete set of rounds.

| Study | Cameras or modules | Source |
| --- | --- | --- |
| [Otter](otter/LOG.md) | [q3_dark](otter/rounds/r18/q3_dark.loft), [face_lite](otter/rounds/r18/face_lite.loft), [side_new](otter/rounds/r18/side_new.loft), [tail_dark](otter/rounds/r18/tail_dark.loft) | `c90e3bca` |
| [Heron](heron/LOG.md) | [f00_C_q3_moon](heron/rounds/r12/f00_C_q3_moon.loft), [f06_C_face_moon](heron/rounds/r12/f06_C_face_moon.loft) | `f872f0d9` |
| [Walrus](walrus/LOG.md) | [p_face](walrus/rounds/r17/p_face.loft), [p_tq](walrus/rounds/r17/p_tq.loft) | `bf5f55ee` |
| [Whiskers](whiskers/LOG.md) | [clip_muzzle3](whiskers/rounds/r08/clip_muzzle3.loft), [b_land](whiskers/rounds/r08/b_land.loft) | `94ed96a4` |
| [Surface](../fur_study/surface/LOG.md) | [fur.loft](../fur_study/surface/fur.loft) | `5f624519` |
| [Strands](../fur_study/strands/LOG.md) | [ball.loft](../fur_study/strands/ball.loft), [otter.loft](../fur_study/strands/otter.loft), [fur.loft](../fur_study/strands/fur.loft) | `d8332590` |
| [Field](../fur_study/field/LOG.md) | [fur.loft](../fur_study/field/fur.loft), [study/shell.loft](../fur_study/field/study/shell.loft), [start/ball.loft](../fur_study/field/start/ball.loft), [start/otter.loft](../fur_study/field/start/otter.loft) | `f0d2677d` |

The otter compares a dark pelt with a lighter face. The whisker close-up isolates the silhouette of individual fibres. The field and surface investigations include library fragments. Their generators assembled intermediate files before rendering.

For example, recover the original otter sweeps with `git archive c90e3bca scenes/characters/otter > otter-rounds.tar`.
