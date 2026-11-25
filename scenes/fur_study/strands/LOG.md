# Strands

Photo 05 has a dark cap, middle-value cheek and pale muzzle. The eye stays the focus.
The crown hairs travel toward the neck, parting above the ear. Their ends make tiny light-dark pairs.
The upper contour is tight and smooth at thumbnail size. Only a few loose tips clear it.
Use the fixed warm sun for small wet glints. Dry fibres scatter that light over more of the cheek.
The water and sky occupy over half the frame and stay quiet. Keep the inherited colour zones.
On the ball, thick roots should disappear into the base and the narrower tips should cross the outline.
The old-final and otter4 gallery images have broad uninterrupted cheek and crown surfaces. The former reflects a stripe and the latter loses the small dark grooves.

r01 prediction — At 1,000 roots the ground will show between individual needles. At 10,000, the sphere should read covered. At 100,000 overlap will hide the fibres and frame time should exceed 60 ms. A single wet lock should stay visible farther down the flank than a single fine fibre.
r01 result — All five successful ball frames show the base through the join. The 10k fine-fibre rim reads as hair but the flank is almost empty. The 10k fat cones read as straw with pale cut ends. Carry the fine tips and comb; replace ellipsoid roots with the actual blended surface. At 100k the GPU exceeded the harness's 400 ms limit.

r02 prediction — Sampling the actual surface should fill the bald join. Three converging finer cones per wet lock should break up the straw sheen. Three divergent dry fibres should maintain a soft edge at roughly the same row count as independent roots.
r02 infrastructure — Before any tile rendered the shared release binary changed. E520 affected the unchanged control too. Identical source checks with the new binary when staged inside the primary workspace; render.sh stages under the permitted strands picture directory. Retrying the same visual round.
r02 result — The join is covered. The wet triplets read as parallel bright scratches across dark velvet; the dry singles read as soft brown fur at sheet size. Carry the dry single, shorten and dim the wet highlight. Four wet/dry comparisons were lost to the 20 s CPU build cap, including both otter variants.
r03 prediction — With a stronger directional undercoat, short singles should keep the cheek readable at the otter camera with fewer rows. A 45% undercoat should look smoother than the full-strength one. The precomputed chart should clear the build cap on both scenes.
r03 infrastructure — The slot expired after the control while the host clock advanced across several hours. The retry uses the original source and harness cache.
r03 result — Full-strength nap fills the join but gives the head and ball a patchy, almost brindled coat. The muted otters keep the facial planes and measure 0.58× wet / 0.72× dry photo contrast. Carry the muted facial values, remove the wide undercoat valleys, and concentrate contrast in finer, combed hairs.
r04 prediction — Finer, shorter undercoat marks should make the dry cheek soft and the longer wet locks legible without mottled patches. A compact 1,024-cell sampler should preserve the fringe (+15% perimeter) and keep the wet otter near 60 ms. Matching red coat and green whisker passes will give exact image masks.

## Geometry and evidence

The starter whiskers supply the ray/round-cone intersection and field. The fixed harness supplies the original shape, anatomical pigment, camera, water and direct-light integrator. This study samples physical patch area, projects a comb into each patch tangent plane, varies emergence angle and shades the exposed tip. The length and pitch bins keep the number of bound proofs independent of instance count. At the game camera a geometric fibre is a guard hair or the visible edge of a wet lock. Fine underfur below the pixel scale is evaluated in the skin material.

measure.py reads the harness's lossless 960 × 720 PNG for each source hash. Display luma uses Rec. 709 weights on display RGB. At native resolution the 40 × 40 crop starts at (398,255) on the ball, (420,305) on the otter and (546,375) on the photograph. The residual subtracts a Gaussian blur with sigma 3 px. Bright-region area uses 8-connectivity and luma > 0.8. Geometry masks label coat red and whiskers green, leaving eye and nose dark. The filled largest connected coat silhouette is measured with the four-direction Crofton estimator; whiskers count in the otter brightness test. GPU times are single 960 × 720 frames in the shared slot. The sheet does not perform a warmed multi-frame profile.
