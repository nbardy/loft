# Harbour-master Odd Brasstusk: build log

Worktree: scenes/characters/walrus. Pictures and trail: ~/git/loft/out/meta/boss/walrus/ (trail.jsonl, rNN/, view/rNN.webp).
Facing convention: the figure faces +z, his right side is world -x (flipper on the ledger, brass tusk). Scenes mirror x into a local frame `q` so +q.x is his right.
Proven bound notes (measured with `loft check`, "derived L"): marching cost follows L. `el` written as `(q-c)/r` costs L=2; written `(q-c)*ir*s` with call-site literals it is L=1.
A 3x3 rotation by dot rows is L=1.7 (7 once composed with the rest); two single-axis rotations written with explicit c,s are L=1. stdlib round_cone is L=2.2; capsule and round_box are L=1.

## r01: three skeletons, flat clay, three views each, plus side masks

Prediction (written before the sheet):
- All 12 compile and render; frame times 5 to 25 ms (one traced kind of about 40 primitives at L=1, plus a floor).
- At 200 px the side mask of A (pear sack, head on shoulders, tusks hanging) reads as a walrus; B reads as a seated sumo / bear (head too high, narrow top); C reads as a boulder or seal because the head sinks and the tusks lie against the belly.
- Defects I expect even in A: the cap reads as a flat pot, the raised left flipper merges with cushion and tusk in the front view, tusks look like straight sticks, hind end looks like a plain lump. I expect to carry A forward.

Outcome r01 (sheet view/r01.webp, 36 min GPU queue). Frame times 26 to 44 ms for every tile (single traced kind, L=1; prediction 5 to 25 ms was too low: the cost is the 40 primitives, not the bound).
Silhouettes at 200 px (r01/sil200.png): all three are a smooth bean with a lump on top. None reads as a walrus: THE TUSKS VANISH. At 11.5 mm radius on a 0.45 m figure they are 2 px wide and clay-coloured against clay. Prediction "A reads as a walrus" was WRONG; the three skeletons are indistinguishable at 200 px (aspect w/h 1.74, 1.66, 1.90 including the crate), so the skeleton was not the lever: tusk thickness, pad size and the gap between chest and tusks are.
Other findings: the raised left flipper projects at the camera and becomes a fist larger than the head in the front view; the crate dominates the silhouette; the head is lost between the shoulders in every skeleton; the cap reads as a flat lid in the side view; the floor is a featureless slab. The tq view is the best of the three directions (head, tusks and flipper separate).
r01/a_front: rejected, tusks invisible, left fist larger than the head
r01/a_side: kept as the parent of the proportions (smoothest back curve, one line from cap to pier), but nothing else
r01/a_tq: kept as the best direction to judge from
r01/a_mask: rejected, no tusks, the crate fuses into the body outline
r01/b_front, b_side, b_tq, b_mask: rejected, taller barrel did not change the read; belly sphere sits in front of the tusks
r01/c_front, c_side, c_tq, c_mask: rejected, lowest and flattest; the head sinks until only a cap shows
Carried forward: skeleton A with B's taller shoulders (call it D: ellipsoid stack widest at the pier, chest set back so tusks hang in free air 5 to 6 cm in front of it), head scale 1.1, tusks 1.5 cm thick and 17 cm long, pad 15 percent bigger.

## r02: three head constructions on skeleton D, from face, front, three quarters and side

New: the module (tools/mod.py writes walrus_h1/h2/h3.loft into the round; a scene is a camera and odd(...)). Tusks are rods, the moustache is 300 emitted bristle rods, eyes are beads with a painted catchlight, the cap is its own kind, the crate and ledger are props.
Prediction (before the sheet):
- All 12 compile (checked) and run 30 to 55 ms: Hide is one kind of about 45 primitives at L=1, plus 350 analytic rods (cheap) and a props kind.
- Tusks now read from 200 px as two pale vertical bars in front of the chest in front and three-quarter views; in the side view they are visible as a hanging bar beneath the pad.
- H1 (separate cushions with brow ridges) gives the most readable face; H2 (slab with groove) reads as a stiff brush but loses the cushion volume; H3 (hanging jowls) reads as a bulldog or a sad old man, not a walrus.
- Eyes read as two dark dots with a pinprick catchlight in the face close-up only; at 600 px in the full views they are 3 to 4 px and the catchlight is gone.
- Bristles read as a pale fuzz on the pad in the close-up, not as individual rods.
