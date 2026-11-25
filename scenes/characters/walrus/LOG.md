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

Note: the first r02 queue (25 min) was lost: the sheet tool only treats a .loft as a scene if it contains its own 'schedule' line, and my scenes imported the schedule from the module. Fix: each scene now lists the module's kinds in its own schedule (engine gap: no exported kind group; a parameterised schedule function from a module dies with E505 duplicate cull). Nothing was rendered, so r02 was rewritten in place rather than renamed.

Outcome r02 (view/r02.webp; 25 min queue, second attempt). Frame times 27 to 46 ms (h1 37-43, h2 27-41, h3 36-46). All twelve compiled.
The figure now reads as a character: pad, tusks, cap and desk. Self-criticism, worst first:
- The arms are the problem. Flippers start high on the shoulders and cross in front of the chest like a bodybuilder's arms, hiding the tusks completely in the side view; the right forearm is as long as the torso is deep. A walrus has short paddles low at the sides.
- Bristles are scattered only on the lower rim of the pad as detached tufts (my sampling biased n0.y by -0.35 and the slab was not where the ellipsoid was), so the pad front is smooth cream. Eyes show a ring of white dots: the sky's twelve patches reflected in a glossy bead (rough 0.2). A hard-won reminder from WORKER.md that I ignored.
- The nose is a black ball like a dog's. The eyes sit too far apart and too high. The anchor badge reads as a cross (stock at the top, no flukes).
- Dark horizontal stripes across the whole upper torso are my neck-ring creases, which I masked by height only; they wrap the back.
- The cap is on the brow like a beret; it should be perched back and up so the brow shows.
Prediction scores: compile yes; times 30-55 predicted, 27-46 seen (yes); tusks at 200 px in front/3q: partly (white bars between tufts), side: NO, hidden by the arm; "H1 most readable": NO, I prefer H2; "H3 reads as bulldog": no, H1 and H3 are alike (big round pad); eyes pinprick catchlight: NO (speckle); bristles read as fuzz: NO (tufts).
r02/h1_*: rejected, two round buns for a moustache read as a teddy bear, creases pretty but pad not brush-like
r02/h3_*: rejected, same read as h1 with a heavier jowl, tall dome adds nothing
r02/h2_face: kept, the groove between two stiff lobes reads as a moustache; carry H2 (slab with groove) with the fixes above
r02/h2_front, h2_tq, h2_side: kept as parents for r03; h2_tq is the best direction
r02/h1_face, h3_face: rejected for the above; the cap and brows in them are fine
Fixes made before r03: arms moved to the sides and shortened (shoulder (0.19,0.15,0.04), paw at (0.15,0.135,0.30)), crate lowered to 8.5 cm, bristles cover the whole front hemisphere (240 per side), eyes rough 0.75 and closer, nose flat and dark brown, anchor drawn with ring, stock and flukes, cap shifted up and back, neck creases confined to the throat.

## r03: costume and props, three coats (carry H2)

Prediction (before the sheet):
- Frame times rise to 45-80 ms because Coat adds a second traced kind with 10 ellipsoids and capsules (L=1.6 measured) plus Props: the three-quarter views are the slowest, over 60 ms.
- K1 (open greatcoat, big collar) reads best from the front: a dark green-black mass around a pale belly with brass buttons as a column of dots; K2 closes the belly and loses the pale belly that makes the figure legible; K3 (sleeveless) looks like a vest and shows the flippers, so it reads as the animal in a waistcoat rather than a coat.
- The side silhouette now shows the tusks hanging in clear air in front of the chest, pad above, cap on top; mask aspect w/h about 1.2 for the figure alone.
- The keys chain reads as a thin arc across the belly only in the close-up; the whistle is a small brass dot by the left paw and is lost at 600 px.
- Risk: the coat shell cuts the head neighbourhood and leaves a hard seam under the pad.

Outcome r03 (view/r03.webp, 40 min queue; the module in r03 still had the custom skin/oilskin lobes). Frame times 15 to 44 ms (k2_tq 15 ms is the fastest; the coat did NOT push anything over 45 ms, prediction of 45-80 ms was wrong: tiles are dominated by the sky and floor in most pixels).
What worked: the tusks now read in every view (thick, ivory, brass ferrule on the right, tarnished cap on the left). K1 front: dark coat frames the pale belly and the pad sits on top as a clear brass-ivory-straw cluster. The side mask shows the pad, the nose and the flipper reaching to the crate; the front mask is a bell.
What is wrong, worst first:
- Sleeves end in round caps and look like boxing gloves; the bare paws are paler pink than the body (my belly mask covers them).
- The face is a sad dog: the brow ledge droops at the outer ends and the lids half-close the eyes, so the permanent squint reads as grief, not officialdom.
- Bristles still read as two fringes at the lower corners of the pad. From the front a rod pointing along the surface normal is a dot; the pad needs hair that hangs down over it.
- The key chain across the belly is a perfect smile: the belly between the tusks reads as a second face.
- The coat's crack noise reads as turtle scales; the coat shell looks like a tortoise shell over the back.
- Front silhouette is a symmetric bell and a pawn: the tusks sit inside the body outline and cannot help. Only the side view carries the character at 200 px.
- Paper in the ledger is the brightest area (2849 px over 0.8 luma in front views); the lantern glass is a white tube.
Prediction scores: K1 reads best from the front (yes); K2 loses the pale belly (yes in effect, but the difference between K1 and K2 is small, both read as a dark mass); K3 "waistcoat" (it reads as a man's bare arms in a cape: worse than predicted); side silhouette tusks in clear air (partly: tusks are visible but only against the chest); mask aspect w/h 1.2 (measured 1.25 front and 1.46 side with the arm); keys chain only in close-up (it is visible at 600 px, and it is a smile); whistle lost at 600 px (yes); hard seam under the pad (none seen).
r03/k1_front, k1_tq, k1_side, k1_coat, k1_face: kept as the parents (coat K1)
r03/k2_front, k2_tq, k2_side: rejected, same read as K1 with less belly; no reason to carry
r03/k3_tq, k3_side: rejected, bare arms read human
r03/k1_front_mask, k1_side_mask: kept as the baseline silhouettes to beat

## r04: night light (three moods) and the first stdlib-lobe materials with named channels

Changes since r03: materials rebuilt as named channels (alb, rough, mask id) feeding stdlib ggx, coat, sheen and sss (no custom lobes; channel renders for the later channel sheet are generated by mod.channel); sleeves cut flat at the cuff; brow slopes stern; pad 20 percent wider; bristles hang down in a curtain (320 per side); key chain runs diagonal; coat cracks subtler; paper darker; tusks splay slightly; Pier removed from the shadow casters (it made the shadow map coarse).
Prediction (before the sheet):
- L1 lantern night is the best of the three: the warm rim from behind lights the cap peak, brow and the top of the pad; the lantern light picks out the tusks and belly from low front-left; the face is dark with eyes lost at 600 px except in the close-up.
- L2 cold moon makes the coat unreadable (black-green on blue); only the lantern tint on the front survives. L3 dusk is the most readable but the least moody and reads as day.
- Frame times 30-50 ms; the pier and water add under 5 ms. 
- At 600 px the single accent (brass ferrule on the right tusk plus the buttons) is found in under a second in L1 and L3.
- Failure risk: the lantern lobe is unshadowed so the underside of the pad and the tusks glow even where the body should shade them; the belly looks flat orange.
- The brass will show the 12-patch sky as dots if rough 0.45 is too low; I expect a few brass sparkles on the buttons.

Outcome r04 (view/r04.webp, short queue). Frame times 38 to 74 ms: l1_head_up 74 ms, l3_hero 57, l1_hero 54, l1_coat 52, l2_hero 51 are over or near the 60 ms line. Cause found after the sheet: my stern-brow shear made Hide's derived L 1.955 (was 1.0 in r03); a capsule brow restores L=1. Prediction 30-50 ms: wrong by the shear.
What worked: the mood. L1 lantern night is the best hero: warm rim on the coat edge and cap peak, lantern light on tusks, buttons and ledger, near-black blue sky; the stern brow now reads as official grumpiness (good). L2 cold moon is nearly as good and shows the coat form better through the blue rim; L3 dusk reads as an evening photo, flat and not a boss. The tipped-back head (l1_head_up, tip 0.46) has more arrogance than tip 0.30: adopt 0.42.
What is wrong, worst first:
- The moustache still reads as an epaulette: bristles hang at the outer corners only; the front of the pad is smooth because my rods start inside the slab and run down its face (z-fighting inside the surface) and they are the same straw colour as the pad.
- The arms are huge black cylinders ending in a flat cuff; the raised left flipper is a fist larger than the face.
- The pier ice is round blotches that read as stains; the water has a hard bright vertical streak (sun glint) that looks like a rendering fault.
- From behind (l1_back) the coat is a featureless black dome like a shell.
- The lantern glass is a white tube; the stamp and ink pad are lost at 600 px.
- The belly between the tusks is orange and flat; the chain ring reads, the chain does not.
Prediction scores: L1 best (yes); L2 makes the coat unreadable (NO, it read well); L3 reads as day (yes); frame times 30-50 (NO, up to 74); accent found in under a second in L1 and L3 (yes in L1: brass ferrule and buttons; in L3 the sky is the loudest thing); lantern unshadowed makes belly flat orange (yes); brass sparkles (no dots seen).
r04/l1_hero, l1_tq, l1_side, l1_face, l1_coat, l1_slam, l1_back: kept as the L1 parents (l1_hero is the best picture so far)
r04/l1_head_up: kept, the pose to adopt, but rejected as a speed result (74 ms)
r04/l2_hero, l2_tq: kept as the alternative mood (not carried)
r04/l3_hero, l3_tq: rejected, daylight read

## r05: channel sheet (SHEET_AOVS=albedo,normal) with flat roughness and material-id renders

Changes since r04: Hide L back to 1.0 (capsule brow); hind flippers (BODY_E), toes and horn claws on both paws; slimmer arms and sleeves; bristles start on the surface and flare out, brighter than the pad, pad darker; pier ice as streaks along the planks, water rougher; coat back seam and belt line; tip 0.42 default.
Prediction (before the sheet):
- The mask render shows the expected ids: hide orange, pad straw, nose dark red, ivory white tusks, brass orange, bristles lime, coat green, wood tan; no region misclassified except the pad/hide boundary (soft, 12 mm) and the eye beads.
- The roughness render is nearly uniform 0.6 to 0.9 on the figure with the coat visibly lower where wet (hem) and the nose darker; the albedo view shows what the tonemapped picture hides: the coat albedo is below 0.05 and the pad has a clean boundary.
- The normal view shows the smooth sack with no folds: all my folds are albedo creases (no geometric folds), which the beauty confirms as flat hide. This is the weakness I expect the channel sheet to expose.
- Frame times 25-55 ms (Hide at L=1 again), all under 60.

Outcome r05 (view/r05.webp, the channel sheet; 12 minutes in the queue; each tile has albedo and normal beside it, plus my flat roughness and material-id renders). Frame times 33 to 47 ms, all under 60 (prediction 25-55: right). Hide is L=1 again.
What the channels showed:
- Material id is right everywhere it matters: hide, pad, nose, ivory, brass, bristle, coat, wood, planks each their own flat colour, no misclassified area except the soft pad/hide boundary. Prediction scored.
- Roughness is nearly one grey (0.6 to 0.9 everywhere): hide, pad, coat, wood and planks differ by less than the tonemap shows. Only the nose (0.45) and the wet hem are visible. This is the real weakness of the material set: nothing is rough or smooth on purpose. Prediction scored (I expected uniform); I did not expect it to be this uniform.
- Normals confirm the surface is a smooth sack: no folds, no pores (all folds are albedo creases, as predicted). The throat rolls and forehead ridges were added after this sheet to fix it.
- Albedo of the coat is below 0.04: the coat reads only by rim light. Hide albedo shows the pale belly is barely paler than the back.
New defects found in the beauty tiles: the horn claws are glowing white (my lantern-glass emission test was k > 5.5, so id 10 emitted); the bristle rods start inside the slab because the ellipsoid used to place them lies inside a flat-fronted rounded box (roots 8 mm under the surface), so only fringe at the bottom edge shows; the anchor badge reads as an ankh (ring over a cross, flukes too small); eyes are slits; sleeves still look like black sacks and the wet sleeve highlights look like latex; the lantern is a white tube.
r05/hero_f, tq_f, side_f, face_f, back_f, tq_up_f: kept as parents (hero_f is the best picture so far in composition, wrong in detail)
r05/*_r, *_m: kept as the channel record; no action except roughness variety
r05/tq_up_f: kept, head tipped back further reads as arrogance but the sleeve gets in the way

## r06: the view set after the channel findings, plus figure-only silhouettes

Changes since r05: bristle roots on the slab surface (clamped inner box plus corner radius) spread over the whole front, horn claws no longer emit, anchor redrawn (small stock, large U flukes, ring), eyes 25 percent bigger and closer, throat rolls and forehead ridges as geometry, hide mottling stronger, coat wet only below 12 cm, lantern glass dimmer, 320 bristles per side.
Prediction (before the sheet):
- The moustache now reads as a brush over the whole front of the slab, pale against the darker straw pad, in hero and face; at 200 px it is a pale mass under the nose.
- The silhouettes: side 200 px reads cap, pad, hanging tusks, long back curve and the hind flipper tail; front silhouette is still a bell with a cap and no tusks; three-quarter is the most legible. Figure aspect w/h: front about 1.1, side about 1.6, three-quarter about 1.3.
- The anchor reads as an anchor in the face close-up and as a brass dot at 600 px.
- Frame times 30 to 50 ms; hero and slam are the slowest (50).
- Still wrong after this round (my bet): roughness uniform, sleeves heavy, the arm/whistle read, the belly flat, the stamp invisible.
