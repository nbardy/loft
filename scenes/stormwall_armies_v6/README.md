# War rhino studies

[v6](war_rhino_hero.loft) is the shared control. Each experiment changed the same head, body or surface independently. [v7](../stormwall_armies_v7/war_rhino_master.loft) combines the five models in one animal. [Fit](../stormwall_armies_v7/fit.loft) adds controlled deformation. The [rain study](../stormwall_armies_v7_polish/war_rhino_master.loft) keeps its own lower ridge heights and wet pigment so it can be compared with the fitted animal.

| Original study | Current module | What to take into the shot |
| --- | --- | --- |
| Harness load `c90b5017` | [sdf/gear_fit](../../stdlib/sdf/gear_fit.loft) | Define the strap against the hide. Apply a contact mask to compress tissue beneath the load. |
| Pleats `7da65490` | [sdf/soft_tissue](../../stdlib/sdf/soft_tissue.loft) | Put weight into the throat and return folds in the silhouette. |
| Rest pose `fb48d90c` | [sdf/continuum_skin](../../stdlib/sdf/continuum_skin.loft) | Carry markings and relief through the inverse deformation. |
| Directional relief `4e505ff6` | [materials/anisotropic_dermis](../../stdlib/materials/anisotropic_dermis.loft) | Stretch the broad plaques along the load axis. Convert filtered slopes to lobe variance. |
| Colour `e5495f42` | [materials/dermal_color](../../stdlib/materials/dermal_color.loft) | Use fold depth and the same plate boundaries to localise deposits and abrasion. |
| Sculpt joins `89cf229f` | [sdf/shape_detail](../../stdlib/sdf/shape_detail.loft) | Use a flexion field to vary the joint transition. Keep the later helpers for planes and strap pressure. |

The first five libraries landed together at `ca07e84a` and the v7 assembly at `84fff0b2`. The shape helpers landed at `46ade051` and grew at `c376b5da` and `0e916d0f`. Read a single intervention with `git diff c90b5017^ c90b5017 -- scenes/stormwall_armies_v6`.

[The colossal rhino](../fired_hearth/colossal_rhino.loft) has its own analytic field. Reuse these techniques in its local rest coordinates. Its units, march direction and horn height differ from the fitted model.
