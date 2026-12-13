# Opening the original retro drive

The [still](../serenity/main.loft) and [flight](main.loft) share the retro [hull](../serenity/form.wgsl) and [finish](../serenity/finish.wgsl). The inspection scene leaves both private variables at zero, preserving the original fixed cage, amber vents and weathered paint. The flight shader selects `chromeAmount` for the frame. Camera setup sets `burn` for each shutter sample.

| Control | Effect |
| --- | --- |
| `burn.x` | Seconds, used for the wave of light traveling aft |
| `burn.y` | Opening from 0 to 1, spanning 0.79 radians |
| `burn.z` | Heat from 0 to 1. Idle runs from 0.15 to 0.408 |
| `burn.w` | Thrust from 0 to 1, raising nozzle output and extending the reflected jet |
| `chromeAmount` | 0 keeps the worn warm plating. 1 polishes the exposed plates to cool nickel |

Both flight finishes keep the bright red coupling at z = −0.896, the lettering, solar cells, glass, copper fittings and turbine markings. Apply polish before cutting seams, rivets and louvers into the coating. Otherwise the highlights will fill the engraved lines.

## Hinge layout

The nose faces +Z. Write the station aft as t = −z. In a cross section the eight bright slots lie on multiples of 45°. The staves lie between slots, so each journal runs along a tangent at angle π/8 + kπ/4, radius 0.472 and station 1.354. Rotate the radial coordinate and station by −0.79 times the opening relative to that journal. The tangent coordinate stays fixed. The field query uses the inverse rotation.

The steel shoulders, aft skid lengths and split feed pipes follow their staves. The forward skid sections stay on the coupling. Fixed seats at radius 0.436 and station 1.32 support telescoping links. The far ends ride on lugs at rest radius 0.399 and station 1.621. The luminous pressure vessel stays on the thrust axis, with its nozzle face at (0, 0, −2.252).

Material IDs 21 through 24 indicate articulated plate, steel, lining and bronze. Map each hit and normal back to the closed pose, subtract 20 from the ID, then use the original surface charts. Rotate the perturbed normal back before shading. This keeps the engraving and oxide stains attached through the swing. Region 7 marks the drum, vent faces and nozzle.

The nearest patch of chamber and an axial source moving aft from the nozzle supply reflected heat in the current pose. Both have limited reach. The tail stays outside the static indirect bake. The [wake](wake.wgsl) handles projected exhaust and optical effects.

## Clearance study

I budgeted a 1.16 radial half-width for the moving tail box and a 2.65 hull sphere. A CPU sweep sampled 65 openings including both stops and 201 stations per component. It checked inner and outer plate edges, the lining, spine corners, runner corners and support cross sections. The original lower tip could cross into its neighbor’s sector and turn around the wrong pivot. In flight the final 0.43 units of the runner now taper and curve inboard.

| Sampled quantity | Result in model units |
| --- | ---: |
| Largest distance from the thrust axis | 1.0738 |
| Largest distance from the hull origin | 2.4343 |
| Farthest station aft | 2.3540 |
| Smallest runner clearance to a sector boundary | 0.0204 |
| Smallest radial clearance between lining and drum band envelope | 0.0020 |
| Range of link pin separation | 0.3033–0.3245 |

The radial test uses the tapered pressure vessel plus the raised band height at each station. It excludes hinge seats and feed connections. These discrete samples do not prove continuous collision clearance. For a visual check, hold the aft camera still, compare closed, halfway and fully open at constant heat, then compare both finishes at the same pose. The same paint chips should remain visible beside each moving brace.
