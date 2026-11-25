# Sly Marrow: build log

Every round is `rounds/rNN/` (scenes plus the module copy it was rendered with). Pictures and programs of every
round are copied by the sheet tool to `~/git/loft/out/meta/boss/otter/rNN/`, and each render is a line of
`~/git/loft/out/meta/boss/otter/trail.jsonl`. Nothing is overwritten or deleted.

Working method: the geometry in `otter.loft` has a numpy mirror (`preview.py`, orthographic depth, no GPU) that I
used to fix proportions before queuing the GPU. It is a theory check, not a render; it does not replace a sheet.

## Inherited and mine

Inherited: the base otter skull (five blended ellipsoids with cheeks, whisker pads, nose lobe) from
`start/otter.loft`; smooth-min blending; the sheet/trail tooling. Mine: the pose as joint points computed once in
a build function, so each part kind only translates and the Lipschitz bound stays small; one kind per material
group (Head, Torso, Coat, Belt, Tail, Bit, Log) so each marches only its own box; a belt that follows the coat
surface instead of being placed; a head stretched 1.3 taller and 0.8 shorter than the swimming-otter skull so it
works upright.

## r01: blockout, four skeletons, clay

Prediction (written before the render):
- All 12 scenes render; none fails check or exceeds the 400 ms frame cap.
- Frame time: base otter under 40 ms; the figure tiles 25 to 70 ms (the Head kind's derived Lipschitz bound is
  7.4, the largest of the kinds, so it marches slowest). Any tile over 60 ms is marked slow.
- At 200 px: pin_side reads as an upright animal with a head clearly bigger than its chest, a thick low tail and a
  pole. stage has the strongest S (tail tip higher than the hips, head ahead of the chest). chunk is the most
  compact outline and the least sly.
- Faults I expect to see: (a) hood and head fuse into one lump in profile; (b) the head reads as a rodent, not an
  otter, because the muzzle is short and clay has no cream muzzle; (c) the belt reads as a hoop; (d) the V opening
  of the coat is not readable at 200 px.
