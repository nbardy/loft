# Opening the ceramic drive

The [model](../serenity_modern/form.wgsl) faces +Z. Its [surface](../serenity_modern/finish.wgsl) shares the same eight hinged sectors. The flight shader sets the private vector `drive` once per sample before tracing. Leave all four values at zero to keep the original inspection model.

| Component | Meaning |
| --- | --- |
| x | Shot time in seconds. This sets the phase of the traveling induction pulse. |
| y | Fraction of 0.69 radians of hinge travel. |
| z | Core heat from zero to one. At idle, vary this slowly to breathe. |
| w | Thrust from zero to one. This raises the nozzle output and adds reflected light on the rear rails. |

Each hinge runs along the tangent at radius 0.49 and z = −1.16. The ceramic leaf, dark lining, spline, trace and surrounding paint travel together. Each distance query is transformed back into the closed pose. Region IDs 11, 12, 13 and 16 identify moving material in flight, including the first closed frame. The pigment lookup uses those IDs to recover the original surface coordinates. The glow hitting the panel depends on its current position and normal.

The center of each aft tip travels from radius 0.1135 at z = −2.167 to radius 0.8406 at z = −2.1763. The annular chamber stays on the axis. The visible nozzle ends at z = −2.230. The lift rams have fixed seats on the collar and fixed-length outer sleeves. Their rod ends rotate with hard points on each leaf.

## Clearance study

Before sampling I budgeted a maximum radial extent of 0.96 and a 2.65 tracing sphere. A CPU sweep sampled 65 hinge angles including both stops and 201 stations on each leaf. At each station it checked the inner and outer radii at the center and edges of the shell, lining, spine and raised plate. The widest sample reached 0.8692. The farthest sample lay 2.3466 from the origin. The smallest sampled separation to the lower skid envelope was 0.0484. The distance between the link pin centers varied from 0.3494 to 0.3877. The closed lining overlaps its luminous backing by 0.001, preserving the original seated joint. These measurements describe sampled corners, with no continuous clearance guarantee.

The drum and nozzle contributions are analytic area-light approximations in the surface shader. They follow the open leaves and rails. Treat any projected plume, shock front and optical bloom as separate effects. For review, hold an aft three-quarter view and compare the closed, half-open and fully open poses at constant heat before adding thrust.
