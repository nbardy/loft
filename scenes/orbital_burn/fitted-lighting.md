# Lighting the fitted flight

## Coverage and draw order

[The schedule](fitted.loft) advances the swarm at 96 Hz. Both exposures use the same pose and particle positions. [The camera](fitted-view.wgsl) shifts the projection by (−0.25, −0.125) and (+0.25, +0.125) pixels. Each exposure has its own four-sample HDR and depth targets. MSAA resolves triangle coverage. The two projections also sample material detail at different positions.

Each exposure draws the sky, opaque hull, intake, resident coals, glazing, then escaped droplets and glass strikes. [The sprite shader](fitted-motes.wgsl) tests all four depth samples. Glazing attenuates the resident light already on the plate and writes depth. A droplet in front adds its light afterward. A nearer pane can still hide it.

[Forward film](../../stdlib/engines/forward_film.loft) averages the eight coverage samples in linear HDR before focus, glare and the display curve. The [jump](jump.wgsl) adds the pressure front, exhaust and streaks in display space.

## What the glass transmits

[The flight shader](surface.wgsl) treats the quartz as parallel faces with refractive index 1.46 and thickness 0.005 in hull units. Refraction offsets the start of the gas ray. Its direction stays parallel to the incident ray. [The chamber](corona.wgsl) takes 16 midpoint samples along the interior chord. Each step multiplies transmission by `exp(-density * stepLength)`. For the 16 [clustered emitters](fitted-gas.wgsl), foreground absorption uses the fraction of the chord in front of each source.

The resulting alpha is `1 - (1 - Fresnel) * transmission`. [The draw entry](fitted-surface.wgsl) converts premultiplied radiance to straight color for alpha blending. The windshield starts at 91% transmission before Fresnel and gasket grime.

## Where the approximations show

The opaque nozzle face closes the mesh. [The intake](bore.wgsl) and its sparks share a projected opening of radius 0.080. Inside it, the chamber bypasses nozzle depth. Scrub **Flight** through 4.03 and 4.70 seconds to see the coals through the lip. The exterior sprite style finishes blending at 6.7 seconds. The opening fades from 5.55 to 7.15 seconds, retaining full chamber sprite footprints until it closes.

In **Hangar**, [the deck](hangar.wgsl) receives the mesh shadow. Soft ellipsoid silhouettes approximate hull reflections, so the floor omits fine hardware. Use **Light & lens → Retract** to inspect foot contact.

## Material checks

Compare **Weathered** and **Chrome** in **Rivets**. [Rolled alloy](../../stdlib/materials/rolled_alloy.wgsl) supplies filtered relief, coating wear, scoring and anisotropic light response. The scene assigns paint IDs, hinge coordinates and lamp positions. **Occlusion / sun / glow** maps those three lighting terms to red, green and blue respectively.
