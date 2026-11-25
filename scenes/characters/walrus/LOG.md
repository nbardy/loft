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

Outcome r06 (view/r06.webp, 50 min queue). Frame times 43 to 58 ms, all under 60 but hero, slam, back at 57-58 (prediction 30-50: too low; bristles add 600 rods and the pier and coat add kinds). Highlights over 0.8 luma: hero 4279 px (the lantern glass and the ledger edge), back 1151 px (lantern); the brief allows brass and iron only, so the lantern glass is a failure of the "no highlight region over 0.8" test and gets dimmed again.
Silhouettes at 200 px (r06/sil200.png), figure only: front is a bell with a cap knob (aspect w/h 1.21), side is a hill with a small head and a long low tail (1.70), three-quarter is the best (1.27) but the tusks are inside the body outline and the head is small beside the mass. The prediction that the side silhouette would read cap, pad, tusks, tail was WRONG: the tusks do not show at all (the right arm is in front of them from the right side), and the head is a bump. THE SILHOUETTE IS THE WEAKEST THING: it reads as a hill with a hat, not as a walrus.
Other results:
- Moustache: WORSE than r05. The pad lost its straw colour (my pad mask used the side-lobe ellipsoid, not the slab that is actually drawn), and the bristles are short sparse stubble in the middle band. The brush read is not achieved.
- Throat rolls read as a stack of pancakes under the pad (they stand 5 to 9 cm proud of the chest; I placed them 8 mm too far forward in each case).
- The brow capsule plus the cap peak read as a bowler hat brim; the cap sits on the brow, so the forehead creases are invisible. The anchor is still an ankh because the peak hides its flukes.
- The claws no longer glow (good); the stamp is bigger but is hidden behind the paw. The coat from behind looks like a pith helmet (seam plus belt on a dome).
Prediction scores: bristle brush over the slab (NO); silhouette reads side and 3/4 (NO); anchor reads in the close-up (NO); aspect ratios front 1.1/side 1.6/tq 1.3 (measured 1.21/1.70/1.27: close); frame times 30-50 (NO).
r06/hero, tq, side, face, back, coat, slam, tq_up, moon_hero: kept as parents; none is an improvement on r05/hero_f in the moustache; r06/hero is better for the claws and eyes
r06/mask_front, mask_side, mask_tq: kept as the silhouette baseline to beat (bell, hill, hill)

## r07: head size and body width (the silhouette fix)

Reasoning: a walrus is identified from the side by the head, the moustache mass and the tusks hanging clear of the chest, and from the front by the pad being nearly as wide as the shoulders. I made the body narrower (shoulder x 0.17, e1 radius 0.20 from 0.23) and the head bigger (scale 1.3 from 1.1, pad 0.24 m wide against shoulders 0.23), the pouch pulled back 4 cm so the tusks hang in clear air, tusks 19 cm. G is the same body with head 1.15 to see how far to go; E is the r06 body with the fixes only (the control).
Other changes: pad mask is now the slab itself; 520 bristles per side, 3 to 5 cm long, 1.3 mm thick, brighter, with translucency; throat rolls shallow; cap raised 2 cm and back 2 cm, anchor on the dome above the peak; the lantern glass dimmer; the crate, ledger and paws moved 3 cm forward to clear the longer tusks.
Prediction (before the sheet):
- F wins the silhouette: side mask shows pad and tusks projecting in front of the chest (pad 25 percent of figure width), aspect w/h about 1.45; front mask is still bell-like but the pad makes the head about as wide as the shoulders. G is in between; E is the r06 hill.
- The moustache reads as a pale brush hanging over the whole pad in F hero and F face; at 600 px it is a pale mass between the tusks.
- Frame times 45-60 ms; F and G slower than E by about 3 ms because the Rod count rose to 1100.
- The anchor reads in F face. The forehead now shows between brow and cap.
- Risk: head 1.3 makes the figure top-heavy and the coat collar too small; the head overlaps the coat cut and leaves a hard edge on the chest.
Correction to the r07 entry: the lantern glass was NOT dimmed before r07 (the edit was made after the round was queued); it is dimmed to 0.45/0.25/0.09 emission for r08.

Outcome r07 (view/r07.webp, 55 min queue). Frame times 36 to 59 ms (f_side 59, the rest 47-53; prediction 45-60: right, F not slower than E by 3 ms: it was equal). Over-0.8 regions: f_hero 3675 px (lantern glass).
Silhouettes at 200 px (r07/sil200.png): F side 1.51, G side 1.58, F front 1.03, F tq 1.07. F front is a snowman: head and cap column on a bell. F side is closer: head bump, pad and flipper tail, but the head still sits ON the shoulders so pad and tusks overlap the chest and the arm; the cap floats above the skull as a separate blob (my 2 cm lift and 2 cm shift back was too much).
What worked: the moustache is finally a brush: pale hanging bristles over the whole slab in hero, face and 3/4, it is the first thing the eye finds; the bigger head makes the face carry the figure (stern brow, small eyes, squint). F beats G and E on identity at 600 px.
What is wrong: the cap floats; bristles are white-blue (sky-lit) instead of pale yellow; the figure is a column (snowman) from the front; tusks still overlap the chest/arm from the side; the arm reaching the desk is a long sausage; the lantern glass is still white.
Prediction scores: F wins silhouette (partly: side yes, aspect 1.51 as predicted; front still bell); brush over the whole pad (YES); frame times (YES); anchor reads in the face (no: the cap floated off, anchor cropped); forehead visible (yes, and too much); head 1.3 top-heavy (yes in the front mask).
r07/f_hero, f_tq, f_side, f_face, f_slam: kept as parents (F is the carried body and head scale)
r07/g_tq, g_side, g_mask_side: rejected, head 1.15 loses the face at 600 px and does not improve the side silhouette
r07/e_tq: rejected, the r06 control; confirms the body change and bigger head were right
r07/f_mask_front, f_mask_side, f_mask_tq: kept as the baseline (snowman, hill with head, hill with head)

## r08: head forward of the chest (candidate final set)

Changes: pivot z 0.09 to 0.15 and y 0.335 to 0.345 so the pad and tusks hang in free air in front of the chest (side silhouette should show a head leaning out over a hill); tusks 18 cm, nearly straight down; crate, ledger and stamp lowered 3 cm and moved 4 cm out, arms reach 3 cm further; cap lift reduced to 1.2 cm up and 1.8 cm back, anchor re-placed on the dome; bristles warmer; lantern glass emission 0.45/0.25/0.09.
Prediction (before the sheet):
- Side silhouette: the head, cap, pad and tusks read as a unit leaning out in front of the hill, aspect w/h about 1.6; at 200 px a walrus profile (prediction: recognisable, not yet elegant). Front silhouette still a bell with a head column: the pad is nearly as wide as the shoulders, so it reads a little less like a snowman.
- The cap sits on the skull without a gap; the anchor reads as an anchor on the dome in the face close-up.
- Bristles read pale yellow-cream in L1 and slightly bluer in L2.
- Frame times 45-60 ms (same kinds); side the slowest.
- No highlight region over 0.8 larger than 30 px other than brass (lantern glass dimmed).
- Risk: the head leans so far forward the tusks touch the ledger or the left forearm; the neck join shows a seam under the chin.

Outcome r08 (view/r08.webp, 45 min queue). Frame times 42 to 54 ms, all under 60 (prediction 45-60: right). Over-0.8 regions: hero 155 px, moon_hero 273 px, slam 160 px: the lantern, now warm and small; the test is nearly met (the brass lantern cap is allowed; the glass is the remainder).
Silhouettes at 200 px (r08/sil200.png): front 1.07 (snowman), side 1.54, three-quarter 1.07. The side silhouette is now a head ball leaning out over the hill with the pad and tusks in front: it reads as a creature with a big head and a moustache, not yet as a walrus, and the head ball looks stuck on a thin neck. Prediction 1.6 for the side: 1.54.
What worked: HERO is the first picture I would show: the stern brow, small eyes, the pale brush hanging over both sides of the groove, two thick tusks in clear air with the brass ferrule on the right and the tarnished cap on the left, keys on the belly, coat opening, desk and lantern at the bottom. The brass is the only bright thing and is found at once (ferrule, buttons, lantern cap).
What is wrong: (1) from the side the head is a smooth balloon (skull too tall, tip 0.42 raises it further) and the cap is a small dish on its back; (2) the anchor is still read as an ankh in the hero; (3) the brow capsule still reads as a bowler brim in the front view; (4) from behind the coat is a pith helmet; (5) the hide is one flat orange with no roughness variety; (6) the left flipper raised to the whistle is a black sleeve and a pink paw that does not read as holding anything; (7) ice on the pier is streaks but the planks are too regular and the water band is a black strip.
Prediction scores: side silhouette reads as head leaning out over the hill (yes); cap sits without a gap (yes); anchor reads (NO); bristles cream (yes: warmer); frame times (yes); highlight test (almost: 155 px); tusks touch the ledger (no).
r08/hero, face, coat, moon_hero, tq, slam: kept (hero is the best picture)
r08/side, mask_side, mask_tq, mask_front: kept as the baseline, not good enough
r08/back, tq_up: kept as parents of r09, defects as above

## r09: head onto the shoulders, flatter skull (the last round that can change the form)

Changes: pivot (0, 0.315, 0.14) and tip 0.34 so the head sits lower on the shoulders, skull 14 percent flatter, brow capsule shorter and thinner, anchor 35 percent bigger and thicker, a vent slit down the back of the coat.
Prediction (before the sheet):
- Side silhouette: the head merges into the shoulder line (no balloon on a stick), aspect w/h about 1.5, and the pad plus tusks still project clear of the chest. At 200 px it reads as a seated walrus with a hat; this is the best of the nine silhouettes I made, still not a great one.
- Front silhouette: the snowman is reduced because the head is lower, aspect about 1.1.
- The anchor reads as an anchor (U flukes, ring) in the face close-up and hero.
- From behind the vent breaks the helmet: the back reads as a coat with a slit.
- Frame times 40-55 ms.
- Risk: with the head lower the pad rests on the coat collar and the tusks overlap the chest again.

Outcome r09 (view/r09.webp, 4 min queue). Frame times 41 to 66 ms: hero 58, coat 58, slam 55, tq 52; mask_front 66 ms is the only tile over 60 (a white-sky silhouette with Coat on screen, no pier; I do not know why it is slower than the same figure in the beauty front view, which I did not render). Over-0.8 regions: hero 150 px, moon_hero 273 px (lantern glass and cap: brass allowed, the glass is not).
Silhouettes at 200 px (r09/sil200.png): front 1.10, side 1.63, three-quarter 1.14. The head now sits on the shoulders: the side silhouette is a hill with a head, hat, pad and projecting flipper: the best of the nine I made, and still a hill with a hat more than a walrus, because the tusks stay inside the chest/arm outline from every side. From the front the snowman is reduced (head is wider, lower).
What worked: the anchor now reads as an anchor on the dome (ring, stock, U flukes); the brow is no longer a brim; the coat from behind has a vent slit and reads as a coat; hero, face and 3/4 read as one character: a stern brown walrus with a pale yellow brush moustache, two long tusks with a brass and a tarnished cap, brass buttons (six of eight), keys on the belly, a stamp under the right paw, a lantern at the edge, night blue everywhere else.
What is still weak (honest list): hide is one smooth orange with no pores, bristles or fold geometry except three shallow throat rolls; the sleeves are black sacks and the raised left flipper is a pink paw sticking out of a sleeve that does not read as holding a whistle (the whistle is a 5 mm brass dot); the pier is streaks and a black water band with floes that are barely visible; the lantern glass is still the brightest area; the face is a bear's face more than a walrus's (round skull, no wrinkles); the silhouette from the front is a bell with a head; frame time of the hero at 58 ms is at the limit.
Prediction scores: side silhouette merges head and shoulders (yes), aspect 1.5 (measured 1.63: low), front snowman reduced (yes: 1.10), anchor reads (yes), vent breaks the helmet (partly), frame time 40-55 (hero 58, mask_front 66: no).
r09/hero, face, tq, moon_hero, coat, slam, side, back, tq_up, mask_*: kept (r09/hero is the best picture; r09/face and r09/tq next; r09/moon_hero is the alternative mood)

## Final state

Trail: 108 renders in 9 rounds, no failures (trail.jsonl). Explicitly rejected with a reason in this log: about 30 (r01 a_front, a_mask, all of b and c; r02 h1 and h3; r03 k2 and k3; r04 l3 and the speed of l1_head_up; r07 g and e); the rest are kept as parents, channel records or best of round.
Deliverable: walrus.loft (the module, generated by tools/final.py from tools/mod.py and tools/costume.py) and odd.loft (a scene that uses it: camera, odd, desk, ground and a schedule). Round folders hold each round's own copy of the module.
Engine gaps found: (1) a scene must contain its own `schedule` line for the sheet tool, and a module cannot export a frame schedule or a kind group: a parameterised schedule function called from a scene dies with E505 duplicate pass `cull`, an unparameterised one cannot be called, and Drawables/Casters work only in imported engine schedules; every scene lists the module's kinds three times. (2) A kind with zero rows cannot be drawn (E602), so scenes that do not emit the desk or pier must drop those kinds. (3) build fn takes no default arguments and there are no structs, so the pose is six positional numbers. (4) A material cannot choose between Bsdf values with select, only between channels that then feed lobes. (5) Stdlib lobes take no normal tilt and the `normal` view never shows in-lobe tilt, so folds must be geometry or albedo. (6) The Lipschitz prover is loose: `(q-c)/r` with min() costs L=2, a 3x3 rotation by dot rows 1.7, a sheared or abs-rotated coordinate about 2, stdlib round_cone 2.2; literal reciprocals at the call site, single-axis rotations written with explicit c and s, capsule and round_box all stay at L=1. (7) The light callback receives no position, so the lantern is an unshadowed directional second light, not a point light; PointLamp is not read by sun_sky. (8) The shadow map covers all casters, so the pier is left out of the casters to keep figure shadows sharp.
Choices the owner may reverse: head scale 1.3 and forward (pad as wide as the shoulders) is one number (`hs` and `pivot` in BODY_J); lantern night vs cold moon is cfg=MOON in tools/final.py; the open greatcoat K1 vs a closed coat is open_x in extras_for; the stern slanted brow is the `ledge` capsule endpoints in head_h2; hide colour cinnamon vs the darker peat brown is one constant in the Hide material; the pier and water are `pier=False` in extras_for.


# Second pass (r10 on): the owner ranked the walrus first; the lead's brief is whiskers, face, tusks, light, small things, real timings

The owner's words on r09: the whiskers are bad ("a brush of straight straws"); cold moon beat the lantern night; the level three-quarter camera beat the raised one. The lead's reading: more bear than walrus; the tusks never break the outline.

## r10: a walrus face, curved quills, cold moon, longer tusks (three splays checked in the masks)

Changes: new head H4 built in the head frame (checked on a CPU slice before queueing): small domed skull (0.066 wide), brow capsule, eyes 0.034 off-centre and 0.047 up (small, bead radius 0.0068 x head scale), a low nasal bridge, and a moustache slab 0.100 half-width (wider than the skull by half) that is the whole lower face, with a central groove and two nostril pits cut into its top front; no snout ball. Body K is narrower (shoulders 0.10 half-width, chest 0.14) so the wide pad reads from the front. Quills: the study's tapered round-cone quills, four segments each, rooted on a half-step lattice over the slab, direction fanning outward and down, 22 to 54 mm, ivory to pale amber, lit by the study's fibre lobe with a harder knee (1.2) and weaker back glow; 60, 100 and 144 of them (rows of 5x6, 5x10, 6x12 per side); 4 segments each so 240, 400, 576 rows against 1,040 rods in r09. Tusks are longer and splay outward by an arc (TX), a rod chain of four capsules; head pivot raised to 0.35 so a 23 to 25 cm tusk ends just above the pier. Cold moon is the default: key from his left, slightly behind, sky and fill raised about six times, a cool fill from front-left; the lantern is a small warm accent: a falloff glow added as emission to hide, rods, quills and props within about 30 cm of it. Anchor: a brass roundel on the dome with the anchor in dark iron on it. Hide: deep slots carved across the throat and at the flipper roots as geometry (derived L stays 1.008).

Prediction (before the sheet):
- Q100 reads best: Q60 shows individual fat quills with bare pad between, Q150 starts to look like hay again at 600 px; all three read as fanning from a pad with longer quills at the sides and the pad's pores not yet drawn.
- The face reads as a walrus in the close-up: broad pad with groove, two nostril slits on top of it, small eyes high under a stern brow; at three-quarter the pad is wider than the skull and projects forward.
- No bright quill region over 30 px (the key is side-back, the knee is harder).
- Masks: T2 (wide V, splay 17 cm) shows the tusk tips beyond the chest outline in the front mask; T1 shows them only at the tips; T3 (nearly straight) not at all. In the three-quarter mask only the far tusk of T2 breaks out. I do not expect any variant to break the outline cleanly: the arms stick out wider than the tusks.
- Frame times 40-60 ms (fewer rods, same traced kinds).
- Risk: tusks go through the pier or the quills sink inside the slab where the lattice meets the rounded corner; the pad could be too dark in cold light.
Addendum to the r10 entry, written while the sheet was still in the queue (the sheet reads the files when it starts, nothing had rendered): r10 uses the brighter MOON2 sky and fill (the owner called the last sheet too dark) instead of the MOON values in the entry above, and the hide material now draws pad pores on the same lattice as the quill roots (dark dots, 1.2 mm sigma, 55 percent). Prediction addendum: the pad shows a visible lattice of pores between quill roots at the face close-up; the figure is readable at 600 px (mean display luma over the figure above 0.12).

Outcome r10 (view/r10.webp; 1 h 25 min in the queue). Frame times 34 to 53 ms (tile 'cold frame', one sample each): q60 34, q100 48-50, q150 46-53, masks 38-50. Fewer quills is cheaper: 60 quills 34 ms against 150 quills 46-53 (prediction 40-60: right on the high side, the q60 tiles are better than predicted).
Picture, wrong things first:
- THE ANCHOR IS A GOLD BALL. I drew the roundel as a Rod, and a capsule with a short axis and a 27 mm radius is a sphere, not a disc. It sits on the cap like a disco ball (brass at rough 0.45 shows the twelve sky patches as dots). The anchor itself is hidden behind it.
- The quills are thin white needles at the bottom edge and sides of the pad, not a hanging moustache: directions had a 0.4 forward component so from the front they are foreshortened to tips, and 1.6 mm roots are far too thin. They read as porcupine quills, white-blue in the cold light. Q60 (thickest) is the cleanest of the three; Q150 is a mess. None of the three is the walrus moustache.
- The pad reads as a khaki bib or vest: the albedo (0.34, 0.25, 0.11) under blue light goes olive; the two nostril pits are 15 mm black ovals in the middle of it and read as buttons.
- The face from the front: small domed head, small eyes high under the brow, a broad slab with a groove: it is a different animal from r09's bear, a walrus-ish one (the shape is right: the pad is wider than the skull), but the head is a narrow column on a bell body and the pad does not stand out from the shoulders in silhouette.
- Tusks now break the outline, but as two black pegs at the bottom of the figure: they reach the pier, so in the 200 px masks they read as legs. T2 (wide V, 24 cm, splay 17 cm) is the clearest break; T1 and T3 hardly.
- Light: readable at last (mean display luma 0.41 to 0.44). The sky and pier are a flat pale blue and the picture is washed out; ivory tusks are the brightest regions (7602 px over 0.8 in q150_face, centred on the tusk).
Prediction scores: Q100 best (NO: Q60 is best); face reads as a walrus (partly: shape yes, colour and nostrils no); no bright quill region (yes; the bright region is the tusk); T2 breaks the outline in the front mask (yes, as legs); only the far tusk breaks in 3/4 (yes); frame times 40-60 (yes); risk 'tusks through the pier' (yes, they touch it); 'pad too dark in cold light' (no: too khaki).
r10/q60_face, q60_tq: kept (best quill count so far, wrong shape of quills); r10/q100_*, q150_*: rejected (hay/needles); r10/t2_mask_*: kept (clearest break); r10/t1_mask_*, t3_mask_*: rejected (do not break the outline)

## r11: r10 fixed (the quills hang, the pad is wider, a flat anchor plaque, tusks shorter and splayed)

Changes: the quill direction is now mostly down (forward component 0.14 to 0.02, not 0.4), roots 2.6, 2.0 and 1.6 mm for 60, 100 and 144 quills, 26 to 56 mm times 0.75-1.25 times a longer reach at the bottom rows, a slight curl toward the centre; ivory to pale amber a little darker. The pad slab is 0.125 half-width x head scale (r10 0.100) and the shoulders are narrower (e3 0.09). Nostrils are 5 x 3 mm slits in dark brown. Pad colour warmer. Ivory albedo 0.48 (was 0.60). The anchor plaque is a flat round box in the Cap kind (brass, rough 0.5) with the anchor in dark iron on it. Tusks 18 to 20 cm so they end 5 cm above the pier; three splays (10, 17, 22 cm). SHEET_AOVS=albedo,normal so every tile has its channels.
Prediction (before the sheet):
- Quills now hang as a curtain over the pad. At 600 px W60 reads as fat ivory-amber whisker bundles on a warm brown pad (nearest to the walrus), W100 as a moustache, W150 as fur. The quills at the sides are longer and flare outward; the pad shows pores between roots.
- The anchor reads as a dark anchor on a brass roundel in the face close-up, and as a brass dot with a mark at 600 px in the three-quarter view.
- Front mask: the pad is wider than the shoulders and makes two bumps beside the head; tusk tips of the 17 and 22 cm splays are outside the body outline above the pier, and read as tusks rather than legs because they stop 5 cm above it. The 3/4 mask: the far tusk breaks the outline for the 22 cm splay only.
- No region over 0.8 luma larger than 30 px other than brass and the lantern: the ivory is darker (0.48), the quills are amber.
- Frame times 35-55 ms (as r10; narrower body). The albedo channel shows the pad warm brown, the tusks pale, the plaque brass; the normal channel shows the deep slots at the throat and flipper roots as dark creases.

Outcome r11 (view/r11.webp with albedo and normal beside every tile; queued 3 h 20 min). Frame times (cold, one sample): masks 24 to 38 ms, w60 face 23, w60 tq 33, w100 face 49, w100 tq 36, w150 33 and 28 (prediction 35-55: the new body is lighter, the face close-ups are unstable between 23 and 49 ms: single cold frames). Over-0.8 regions: face tiles 830-1169 px (the tusks), 3/4 tiles 200-240 px (down from 430-1073 in r10: the darker ivory worked).
Picture, wrong things first:
- The QUILLS STILL DO NOT READ. They hang from the bottom row and the side corners only; the pad above is bare, with a row of tiny white dots (the upper quills, which point down along the front of the slab and so dive back into its rounded surface: they are buried). From the front the 60 look like thorns or fangs along the lower lip, the 144 like a hairy hem. Prediction 'a curtain over the pad' is WRONG, same defect family as r06 (a rod that runs along the surface it is rooted in is inside it).
- The anchor is on a brass roundel and drawn in iron, but the visor (peak) of the cap hides the flukes: it reads as a cross on a tile (still an ankh), though now clearly a badge.
- The pad is a smooth cream shield, wider than the skull by 1.9 times (too much: mushroom head) and flat in tone; nostrils are two small holes beside the groove (they read as nostrils now, they are not buttons).
- Tusks render as pale blue-grey translucent pipes (ggx 0.36 plus sss on ivory 0.48): plastic. They are thick, hang clear, and the long splay (22 cm) draws two thin diagonal lines in the front mask.
- The head is still a narrow column on a bell: in the front masks the pad is a collar and the head a ball.
What worked: the light is readable (cold moon M2 with the brass lantern as accent); the body is narrower; the hide slots are visible in the normal channel as creases at the throat and flipper roots; the tusk break in tb_mask_front is the clearest (long splay), the cap and anchor read as a badge; frame cost is lower (60 quills 23-33 ms).
Prediction scores: curtain over the pad (NO); anchor reads (NO, the peak hides it); front mask pad bumps (partly: a collar); tb breaks the outline above the pier and reads as tusks (yes, as thin sticks); no >0.8 region over 30 px (NO in the face views: ivory tusks, 830-1169 px; yes in 3/4); frame times 35-55 (lower).
r11/w60_*, w100_*, w150_*: rejected as moustaches (the roots are buried); r11/tb_mask_front, tb_mask_tq: kept (the wide splay is the one that breaks the outline); r11/ta_mask_*, tc_mask_*: rejected

## r12: quills along the surface normal, the anchor lifted, matte ivory, normal detail

Changes: quills now leave the slab along its surface normal (computed from the rounded box) with 0.8 of the direction along the normal and the rest down and out, then curl down (curvature 1.0 to 1.8 against 0.3-0.8); 30 to 64 mm; so the upper rows stand off the pad and arc down over it. Pad 0.112 half-width, skull 0.076 wide, pad albedo darker and mottled. Ivory 0.56, rough 0.62, no gloss. Anchor on a flat brass disc (a cylinder, not a box) at y 0.1195 on the dome with the anchor scaled to fit it. 100-quill variant with 0.7 mm micro displacement (derived L 1.25 for the Hide); a key from the front-left variant; figure masks with the 20 cm splay. SHEET_AOVS=albedo,normal.
Prediction (before the sheet):
- W60 and W100 read as a moustache for the first time: ivory-amber quills standing off the pad in rows and arcing down, denser and longer toward the sides; W150 starts to look like fur again; W60 (fatter) is the nearest to a walrus.
- The anchor reads as an anchor on the disc in the face close-up (flukes visible above the peak) and as a brass disc with a mark at 600 px.
- The hide in the micro variant shows a fine mottling in the normal channel that the plain variant lacks (visible as noise in the normal view, none in the albedo); beauty differences are slight. The Hide cost: L 1.25 against 1.01.
- Front-left key lights the pad and quills (they were back-lit in M2): quills glow ivory without a >0.8 region larger than 30 px (the knee).
- Ivory no longer glassy: the tusk tiles show no >0.8 region.
- Front mask: tusks 20 cm splay stick out beyond the outline as thin diagonals, as r11/tb.

Outcome r12 (view/r12.webp, albedo and normal beside each tile; 2 h 20 min in the queue). Cold frame times: w100 39 and 41, w60 48 and 49, w150 48 and 50, micro variant u 67 and 65, front-key f 117 (face) and 38, masks 31 and 53. The cold frames do not rank 60 against 100 against 150 quills (48, 40, 48): one sample is noise; the micro variant is the one real step (+25 ms, +60 percent), as the derived L (1.25 against 1.01) predicted.
What worked, for the first time: (1) THE MOUSTACHE: ivory-amber curved quills leave the pad along its surface and arc down in a hanging curtain, longer at the sides; at 600 px it reads as a walrus moustache (a handlebar fringe) rather than straws or thorns; the three counts look alike (the 60 a little fatter and cleaner, the 144 a hairy hem; all three hang from the lower half of the pad only). The curve is in the quills and they stand clear of the pad. (2) THE ANCHOR: reads as an anchor on a brass disc in the face close-up (ring, shank, stock, flukes above the peak) and as a brass disc with a mark at 600 px. (3) The face is no longer a bear's: broad slab pad under a small domed head, small high eyes, a stern brow, nostril slits, a groove. (4) Tusks break the outline in the front mask as two long diagonals (20 cm splay), 3/4 only the near one. (5) The cold moon is readable; the lantern is a small warm accent on the ledger and brass.
What is still wrong: (a) the nasal bridge is a beak between the eyes, so the face reads as a bird-seal at the front; (b) tusks are pale and milky and still above 0.8 luma over 1400-1700 px in the face views (near the camera); (c) the front mask is a snowman with two skis: the tusks are the only walrus mark and read as sticks; the pad does not stand out of the body outline; (d) small brown hide spikes show through the vent slit at the back of the coat; (e) the pad is a smooth brown plate (no pore lattice visible at this size); (f) micro displacement of 0.7 mm shows nothing in the beauty or the normal view at thumbnail size: the normal channel carries only the slots at the throat and flipper roots, the rolls, the brow ridges and the quills, which is where the detail is; (g) the upper rows of quills sit behind the hanging ones and are hard to see.
Prediction scores: W60/W100 read as a moustache (YES); anchor reads (YES); micro visible in the normal channel (NO: not visible, and costs 25 ms); front-left key lights quills without a >0.8 region (yes in 3/4: 109 px; the face tile had a 117 ms outlier); ivory no longer glassy (partly: still milky blue-white); tusks break the outline in the front mask (yes).
r12/w60_*, w100_*, w150_*: kept (w100 the carried count; the three look alike); r12/u_*: rejected (+25 ms for nothing visible); r12/f_*: kept as the alternative light (not carried: the owner voted cold moon); r12/mk_front, mk_tq: kept

## r13: candidate final

Changes: nasal bridge ellipsoid 0.022 x 0.016 (was 0.030 x 0.022) so it is a low ridge; ivory albedo 0.50; coat vent removed; micro displacement dropped. Full view set at the level three-quarter and front cameras plus masks front, three-quarter and side; alternates: 144 thinner quills, and shorter tusks (16 cm, splay 14 cm).
Prediction (before the sheet):
- Face: no beak; the pad and brow carry the face; the moustache reads at 600 px; the tusk tile region over 0.8 luma shrinks below 600 px.
- Back: a plain coat with a seam and belt (a pith helmet again, without spikes).
- The side silhouette is a hill with a head leaning out over it; aspect about 1.55; the tusks break it only by their tips.
- Frame times 30-60 ms (cold, unreliable); the real numbers come from the profile run after this sheet.

Outcome r13 (view/r13.webp; 2 h in the queue). Cold frame times 37 to 53 ms (b_face 128, an outlier like r12's f_face: the first frame of a face close-up in a new process); masks 37-40. Over-0.8: face 1733 px (tusks), hero and slam 771, back 443, tq 338, side 184.
Picture: the r13 face is the same face as r12: the narrower bridge ellipsoid changed nothing visible (the beak between the eyes comes from the brow ridges, the skull's lower front and the slab top meeting in a wedge, not from the bridge alone), the ivory change from 0.56 to 0.50 is not visible and the face tile still has 1733 px over 0.8 on the tusk, and the brown spikes at the back of the coat are still there with the vent gone: they are the throat-roll ellipsoids showing where the coat's head cut-out (an ellipsoid 0.092 x 0.100 x 0.11 times the head scale, i.e. 14 cm tall) removes the coat. Prediction scores: no beak (NO), tusk region under 600 px (NO), back reads as a coat without spikes (NO), side aspect 1.55 (1.59), frame times 30-60 (yes, cold).
Profile (agent-build --gpu, loft profile, 120 frames, 960x720, Apple M4; one job for four r13 scenes), median / p95 / passes in ms: tq 28.3 / 31.3 (contended=True; Vis 24.5, Shade 2.3, classify 0.17, present 0.25, cull 0.00, Shadow 0.00); face 28.7 / 32.2 (contended False; Vis 25.2, Shade 2.6); hero 30.8 / 32.8 (Vis 26.5, Shade 2.7); side 28.4 / 30.7 (Vis 24.0, Shade 2.5). The visibility pass is 85 to 87 percent of the frame, as the lead found (the hide's 512 m bound makes every pixel march it); the 400 quill rows and the other kinds are not what it costs. Against r09's tq (33 ms, 31 in Vis) the second-pass figure is 5 ms faster in Vis: the narrower body and the smaller derived bounds on the hide (L 1.008) are the likely reason; I did not isolate it.
r13/*: kept as the record; r13/face, tq, hero, side, back, slam, masks: kept as parents (the figure is the one reported unless r14 improves it)

## r14: three beak-less faces, the coat cut-out smaller

Changes: head N1 (the bridge ellipsoid deleted), N2 (deleted, skull 0.064 tall instead of 0.054 with the brow 4 mm lower), N3 (deleted, two raised nostril bosses 11 x 9 x 13 mm on top of the pad); coat cut-out radii (0.074, 0.080, 0.088) x head scale from (0.092, 0.100, 0.110). N1 in the full set plus two masks. A CPU depth slice of N1 (not a render) shows a domed skull sitting on the slab with no nose between them.
Prediction (before the sheet):
- N1 reads as a walrus head from the front: a ball with small eyes over a broad pad; the beak is gone, and at 3/4 the profile goes skull, brow, straight down into the pad with the nostrils on top; the face loses the bird look and gains a seal/walrus look; the quills carry the walrus read.
- N2 is the most walrus-like (domed forehead) but the cap sits lower on the taller skull and may hide the brow; N3's bosses read as a snout: either a pig nose or a walrus nose, I cannot tell.
- The back view no longer shows brown spikes (a smaller cut-out exposes less of the throat rolls) but may show a coat edge overlapping the head's lower back.
- Same cost as r13 (Vis 24-26 ms): no kind changes.

Outcome r14 (view/r14.webp; 1 h 15 min in the queue). Cold frame times 43 to 61 ms (n1_hero 61, n1_face 58, n1_back 58; one sample each). Over-0.8: face tiles 1726-1732 px (the tusk near the camera: the ivory is still the brightest thing in a close-up), 3/4 tiles 266-340 px, hero 775 px.
Picture: THE BEAK IS GONE. N1 (no bridge): a domed head over a broad pad with two nostril holes at the pad top, small high eyes, stern brow: a walrus head though a plain one. N2 (taller skull, lower brow): not different enough to matter at this size. N3 (two raised nostril bosses): the nostrils sit on a pair of bumps on top of the pad, which is the walrus muzzle: the best face of the set, kept as the final. The moustache of curved quills hangs from the pad as in r12, reads at 600 px. The anchor reads on its brass disc in every face and hero tile. Front silhouette (n1_mask_front, 200 px): a head ball with a cap on a bell, with the two tusks as long diagonals beyond the outline: the tusks break the outline but read as sticks; 3/4 silhouette: a hill with a head leaning out and the pad and tusk tip at the front. The brown spikes at the right shoulder in the three-quarter view are STILL THERE: they are not the coat cut-out (shrunk) but the throat-roll ellipsoids (x radius 0.100 to 0.110) poking out through the coat shoulder; one-line fix (roll x radii to 0.085-0.095) not rendered. From behind the coat is a clean pith-helmet dome with a seam and a belt, no spikes.
Prediction scores: N1 loses the bird look (YES); N2 is the most walrus-like (NO: it is the same); N3's bosses read as a snout (yes: a walrus nose, not a pig's, because the pad and quills carry the read); no spikes at the back (yes at the back, no at the shoulder); same cost (see profile).
r14/n1_*, n2_*: kept as the record (n1 the beak-less control); r14/n3_face, n3_tq: kept, the final head. 

## Final state of the second pass

Module: walrus.loft (generated by tools/final.py: head N3, body L with 19 cm tusks splayed 20 cm, 100 quills, cold moon M2) and the scenes odd.loft (level three-quarter) and odd_face.loft. Rounds r10 to r14 hold the trail of this pass (60 renders, 5 sheets). Not done: the shoulder spikes (a 1-line change), a hide that is more than one orange-brown, tusks that read as tusks and not sticks in the front silhouette, matte ivory under a close camera.

Profile, second batch (agent-build --gpu, loft profile, 120 frames, 960x720, Apple M4, none contended), median / p95 ms; per-pass medians in the JSON under out/meta/boss/walrus/profile/:
r12 w60_tq 30.5 / 33.1; r12 w100_tq 32.0 / 39.9 (Vis 29.4, Shade 2.35); r12 w150_tq 29.9 / 32.8; r12 u_tq (0.7 mm micro displacement on the hide) 34.8 / 42.9 (Vis 32.0); r14 n1_tq 28.5 / 32.0 (Vis 26.1, Shade 2.25); r14 n1_face 28.7 / 32.0; r14 n1_hero 32.5 / 39.5.
What each change costs: the quill count does not show (60, 100 and 144 quills = 30.5, 32.0, 29.9 ms: inside the 3 ms run-to-run spread); the micro displacement costs +2.8 ms (+9 percent; derived L 1.25 against 1.01) and showed nothing, so it is out; the pad pores, the grooves (L 1.008), the anchor disc, the lamp glow and the fibre lobe are not separable at this noise. The figure is 28 to 33 ms median, 32 to 40 p95, 85 to 90 percent of it in the visibility pass (the hide's bound), 2.3 ms shading. The profile ran on r12 and r14 modules; the final module (head N3) differs from r14 N1 only by two 11 mm bosses.


# Third pass (r15): tusks as ivory cones, shoulder spikes

The coordinator's reading of r14: the tusks read as batons (long straight splayed capsules with caps); in the reference they are thick ivory cones from under the pad, close together, widest at the root (4 to 5 cm across), a blunt point, a gentle curve, hanging mostly down. Brown spikes at the right shoulder in 3/4 to be fixed. One sheet, face unchanged.

## r15: thick curved tusk cones, narrower throat rolls

Changes: a new kind Tusk (a tapered round cone with its own satin ivory material, rough 0.55, albedo 0.40 against 0.50 before) replaces the capsule chains: eight tapered segments per tusk, root radius 22 mm (44 mm across) shrinking to 20 percent at the tip, roots 28 head-units (35 mm) either side of the groove so the cones almost touch, root hidden in the pad, path down with a sine bulge forward (3 cm) that returns at the tip and tips 3 cm apart, 13 cm long (tips at mid-chest, y about 0.12); right tusk gets a brass cap on the last eighth (radius +0.7 mm), left tusk is 8 percent shorter with a tarnished cap on its last eighth. Alternatives at the face camera: B 17 cm, 5 cm bulge, tips 5 cm apart, root 24 mm; C 10 cm, 1.5 cm bulge, tips 2 cm apart, root 21 mm. Throat rolls x radii 0.082, 0.088, 0.092 (were 0.100, 0.105, 0.110). Everything else as r14 N3. SHEET_AOVS=normal.
Cost: 16 rows of analytic round cones replace 8 capsule rows; the Hide is unchanged (derived L 1.008): no profile batch.
Prediction (before the sheet):
- Luma: the face-close-up tile has under 600 px in its largest region over 0.8 display luma (r14 N3: 1,729). The tusks are shorter (13 against 19 cm), darker (albedo 0.40) and satin, so the region falls to roughly 150 to 400 px; B (longer, more camera-facing area) around 500 to 800. The 3/4 tile stays at 250 to 350 (the lantern and the brass dominate).
- The tusks read as tusks: two fat cones close together under the moustache, widest where they leave the pad, ending near mid-chest with a small brass cap on the right one; the quills hang over the roots.
- Masks: the tusks are NOT visible in the 200 px front mask as two downward wedges: with roots 7 cm apart and 13 cm length they hang inside the chest outline (the torso is 26 to 30 cm wide at that height behind them), so the front mask is r14's snowman without the diagonals; the 3/4 mask likewise. This gives up the outline break the previous brief asked for.
- The shoulder spikes in the 3/4 tile are gone, and the normal channel shows a smooth coat shoulder with no sharp ridge; if they remain, they are not the throat rolls.
- Hide cost unchanged (L 1.008), frame in the same band as r14 (28 to 33 ms median).

Outcome r15 (view/r15.webp, 8 tiles with the normal channel; queued 25 min). Cold frame times 35 to 47 ms.
Picture: the tusks now read as tusks. In the 3/4 tile two fat ivory cones come out from under the moustache close together, widest at the root, taper to a blunt end near mid-chest and curve gently, with the small brass cap visible on the right one; the front tile shows the same pair under the pad and over the coat opening. In the face tile the camera crops them at the bottom of the frame, so A, B and C (13, 17 and 10 cm) cannot be told apart there; the choice has to be made in the 3/4 and front tiles, which I rendered only for A. The shoulder spikes are gone: the 3/4 tile shows a clean coat shoulder, and the normal channel of a_tq has no ridge or spike anywhere at the shoulder; the throat-roll radii were the cause.
Luma, measured on the saved 960x720 stills: face tile 1,744 px in the largest region over 0.8 (prediction under 600: WRONG), and b_face and c_face give the identical 1,744, so the tusks are not the source. The region (x 735 to 788, y 508 to 661, mean colour 0.84, 0.85, 0.82) is a bundle of overlapping cream quills at the right side of the moustache, lit by the key; r14's attribution to the tusks was my mistake (the r14 count did not move when I darkened the ivory either, I did not notice). The tusk is now dimmer than the quills. 3/4 tile 432 px, front 538 px, side 385 px (all quills and the lantern).
Masks: as predicted, the tusks are NOT visible in the 200 px front or 3/4 masks as downward wedges (r15/sil200.png: front aspect 1.00, 3/4 1.15): they hang inside the chest outline. The outline break of r14 is given up, as instructed.
Prediction scores: tusks read as tusks (yes); spikes gone and clean normal (yes); masks no wedges (yes); luma under 600 (NO, 1,744, wrong cause); frame band 28-33 ms (not measured, no kind changes).
r15/a_*: kept (A is the final tusk); r15/b_face, c_face: kept as the alternatives but not decisive at that camera.
Remaining one-line fix for the luma: dim the quill tint and cut the fibre lobe's diffuse (0.30) so no cluster of quills exceeds 0.8 over 30 px; not rendered (third pass was one sheet).


# Fourth pass (r16): the new character in the old staging

Votes: face r14/n3_face beat r09/face; 3/4 r14/n3_tq beat r09/tq; N3 beat N1 and N2; front r09/moon_hero beat r14/n1_hero and r15/a_front; tusks r14/n3_tq against r15/a_tq a tie. So the head and moustache stay and the front goes back to r09's staging.

## What differed between r09's and r15's front (the finding), diffed from the saved sources

- Hide material: IDENTICAL. The albedo formula (skin_c = mix(0.20/0.095/0.05, 0.30/0.15/0.11, belly) x (0.65 + 0.2 g + 0.5 big) x crease), the roughness, and the lobe stack (ggx + sheen 0.35 + sss 0.06) are the same text in r09's walrus_l2.loft and r15's walrus_a.loft. The only material addition since r09 is a warm emission term (lamp_glow, a falloff within 30 cm of the lantern); r09 had none.
- LIGHT (the whole difference): r09 moon_hero: key (sun) colour 0.50/0.68/1.00 from (0.55, 0.55, -0.62), sky zenith 0.03/0.055/0.12, horizon 0.09/0.13/0.19, and a STRONG WARM fill (the lantern as a directional light from low front-left) 1.70/0.95/0.40. r15 a_front: key 1.10/1.40/1.80 from (0.70, 0.50, -0.20) (2.2x the key, moved nearly to the side), zenith 0.10/0.16/0.30 and horizon 0.26/0.34/0.48 (3 to 4x the sky, which is also the background and the ambient), fill 0.50/0.62/0.85 (COOL). Result: in r09 the dominant light on the front of the figure is the warm orange fill on a nearly black blue ambient, so the hide is warm and saturated with a bright warm patch on the chest and a deep blue background; in r15 the front is lit by bright blue sky ambient and a cool fill, so the same albedo greys and everything is evenly lit.
- CAMERA: r09 eye (0.12, 0.22, 1.05) at (0, 0.24, 0.16), fov 34; r15 front eye (0.10, 0.28, 1.20) at (0, 0.26, 0.15), fov 36: r15 is 14 percent further back, 6 cm higher and 2 degrees wider, so the figure is smaller and the foreground flippers and ledger smaller; the r09 camera is lower and closer.
- CHARACTER (not staging): r15's head is higher (pivot 0.35 against 0.315) and larger, the body narrower, so with r09's camera the cap sits near the top of the frame.

## r16: six scenes, one change each (partners named)

1 s1_front_r09: r09's camera and r09's light (new cfg R09MOON, the values above) with the r15 character; partner r09/moon_hero. The main picture.
2 s2_front_r15light: r09's camera with r15's light (MOON2); partner s1 (isolates light).
3 s3_tq_r09light and s3_face_r09light: the r09 light at the 3/4 and face cameras; partners r15/a_tq and r14/n3_face.
4 s4_quills_dim: scene 1 with the quills dimmed (tint x0.8, fibre diffuse 0.30 to 0.18); partner s1.
5 s5_tusks_b: scene 1 with tusks B (17 cm, 5 cm bulge, tips 5 cm apart, root 24 mm); partner s1.
Prediction (before the sheet):
- s1 looks like r09/moon_hero with the new head: warm orange-brown hide, a bright warm patch on the chest and belly, near-black blue sky and water, the figure filling the frame with the ledger, claws and flippers large at the bottom, the cap near the top edge (about 3 cm clear). The moustache is warm cream; the tusk cones read, ivory not the brightest thing; the face is darker (eyes lost at 600 px except catchlights).
- s2 is greyer and bluer than s1 and evenly lit, like r15/a_front but closer.
- s3 are darker and warmer than r15/a_tq and r14/n3_face; the 3/4 loses the sky band; the face loses the pale-blue sky.
- Luma: s1 largest region over 0.8 is the warm fill on the quills and tusks: 300 to 900 px (the strong warm fill is 1.7 against r15's 0.5 on the front, but the key is 2x lower); s4 below s1 by about 30 to 50 percent and under 300 px; s2 around 500 to 800 as r15 a_front (538).
- s5: B tusks longer, curving; at this camera both tusks fully in frame; tips 5 cm apart.
- Risk: the strong warm fill (1.7) makes the quills near-white/orange and blows past 0.8 on the front-lit quills; the cap's top clips the frame.

Addition to r16 (owner: "the whiskers got better, face shape was odd"; the sheet was still in the queue, nothing had rendered, so three scenes were added to it before it ran): the quill moustache is a confirmed gain, the N3 face from the front is suspect (a small ball over a very wide pad).
6 s6_oldhead_r09: the r09 head (head H2, the first-pass face: bigger rounder skull 0.072 wide, pad 0.092 half-width, ratio 1.28, a dark nose ball, no bosses) carrying the new quills (re-rooted on its slab) and the version A tusks, scene 1's staging; partner s1 (N3 head, everything else the same). Isolates face shape.
7 s7_midhead_r09: a middle head: N3's eyes, brow, nostril bosses and pad (0.112 half-width) with a larger skull (0.090 half-width, 0.062 tall; N3 0.076 and 0.054), so the pad is 1.24 times the skull instead of 1.47; eyes and lids moved 6 mm forward to stay on the bigger skull's surface; scene 1's staging; partner s1.
8 s8_tq_midhead: scene 7's head at the level three-quarter camera with the r09 light; partner s3_tq_r09light (N3). I chose the middle head over the old head for this: the reference's pad is only a little wider than the head and carries a nose pad on top, which the middle head keeps and the old head replaces with a black ball.
Predictions (before the sheet): s6 reads as the first-pass walrus (big round head, nose ball) with the better moustache; its pad looks narrower, the head less a ball on a shelf; it will look more bear than walrus again. s7 has a clearly larger head, the pad only a little wider than the skull; at 600 px the face is bigger and easier to read, the eyes closer to the pad's width ratio of the reference; its cap sits as a small beanie on a big head (the cap was not scaled) and the skull's top is 4 mm lower than N3's (so no poke-through). s7 beats s1 for face shape in my reading; s6 beats s1 only on head size. Luma regions for s6 and s7 about as s1.

Outcome r16 (view/r16.webp, 9 tiles; queued about 1 h 50 min). Cold frame times 44 to 72 ms (s8 72: one cold sample).
Picture: the diff finding holds. s1 (r09 camera, r09 light, new character) is warm orange-brown against deep blue with a bright warm patch on the belly, close and large, the same family as r09/moon_hero; s2 (same camera, r15 light) is plainly the grey, bluer, evenly lit picture with a pale sky block: the light alone explains the vote, the hide albedo is the same. The cap's top is CLIPPED by the frame in every r09-camera tile (the r15 head is higher): prediction "3 cm clear" was WRONG; the camera needs to look 3 to 4 cm higher or back off 5 percent. s3 face and tq with the r09 light are warm and dark, the quills read as a pale curtain; luma regions 62 and 68 px.
Luma (largest region over 0.8): s1 257 px, s2 904, s3 62 and 68, s4 247, s5 257, s6 257, s7 257, s8 69. Predictions: s1 300 to 900 (257, slightly low), s2 500 to 800 (904, high), s4 30 to 50 percent below s1 (WRONG: 247 against 257; the dimming barely moves the largest region, it is probably lantern-lit quills and the lantern itself); s5 B tusks about as s1 (yes). The warm strong fill did not blow the quills.
Heads: s6 (old head) reads as the first-pass bear-like walrus: round big skull, a black nose ball, narrower pad, the new quills hang well on it. s7 (middle head): the head is clearly bigger and the pad only a little wider, nostril bosses kept; from the front it is no longer a small ball over a shelf: I judge it the better face of the three at this camera and the closest to the reference (head about as wide as the pad plus the quills). s8 shows the middle head from the 3/4: the head leans out over the coat with the moustache in front; it reads better than N3's 3/4 on proportion.
Scores: cap clear of the top (NO); s2 greyer than s1 (YES); s3 warmer and darker, the sky band gone (YES); s6 more bear than walrus (yes); s7 beats s1 on face shape (yes, my reading; the owner votes); s6 beats s1 on head size only (yes).
r16/s1..s5: kept; r16/s6: kept as the control (old head); r16/s7, s8: kept, the proposed new head.
Not changed in this pass: the module files (walrus.loft, odd.loft) still build the r15 character with the N3 head and MOON2 light; the final choice between N3 / middle head and MOON2 / R09MOON waits for the vote (cfg R09MOON and head h4m exist in tools/mod.py).


# Fifth pass (r17): the r09 character with only the hairs replaced

The owner, looking at r09/moon_hero beside r16/s1_front_r09: only the SHAPE of a whisker is better in the new one; the rest is better in r09; the new moustache is way less dense and forward-facing "like a weird flat broom". So: kept from the new work, the single curved tapered pale-to-amber quill; everything else is r09 exactly (head H2 with the nose ball and heavy lids, body J, capsule tusks, cap, camera, moon light). N3 and the middle head are parked in tools/mod.py.

## r17: build

The r09 module is used byte for byte (rounds/r17/walrus_l2.loft is a copy of rounds/r09/walrus_l2.loft) and the variants are r09's module with ONLY the hairs block replaced (and in scene 6 the tusk block). Hairs: r09's root layout, the same hash and the same distribution over the whole front of the rounded slab (u = normalize(sx (0.12 + 1.5|a|), 1.5 b + 0.15, 0.9); 520 per side = 1,040), but each hair is a four-segment curved tapered quill (the study's fibre lobe, harder knee), root radius 1.0 mm x (0.8 to 1.2) tapering to 8 percent (r09 rods 1.3 mm blunt, r15 quills 2.0 mm), rest direction 0.6 x surface normal + sideways outward (0.10 to 0.50 by distance from the centre) + down 0.35, curvature straight down 1.1 x (0.7 to 1.8 by a hash, so longer hairs droop more), length (30 + 30 x outer fraction) mm x (0.7 to 1.3) so longer at the outer sides, lengths and tints varied by hash (ivory to amber). A drape step pushes every point that would sit inside 2.4 mm of the slab surface back out along the slab's normal, so hairs lie over the pad and never in it. CPU check (not a render): all 4,160 segment points of the 1,040 hairs are outside the slab (without the drape step 759 of 4,160 were inside: the same defect as r11), and a front projection shows two bushy lobes parting at the groove, hairs leaving the whole front of both lobes, drooping, longer outward.
Light of the partners: r09/moon_hero is moon-lit (cfg R09MOON). r09/face and r09/tq were LANTERN-lit (walrus_l1: key 1.6/0.85/0.40 from behind his right, lantern 1.0/0.55/0.22), so they are not valid partners for moon-lit scenes; p_face and p_tq re-render the unmodified r09 module (walrus_l2) at r09's face and tq cameras with the r09 moon light, and the new scenes s2_face and s2_tq share that light.
Scenes (partner): 1 s1_front (r09/moon_hero; r09's camera, the cap does not clip with the r09 head); 2a s2_face (p_face); 2b s2_tq (p_tq); 3 s3_dense500 (s1; 250 per side); 4 s4_fine_long (s1; roots 0.7 mm, lengths x1.3); 5 s5_droop (s1; droop 1.8, down 0.55, normal 0.45: tips nearly straight down); 6 s6_tusks (s1; r09's tusk placement and length 18 cm / 16.6 cm, tapered cones (root 17 mm to 20 percent, gentle 2 cm forward bulge, tips 2 cm apart), caps on the last eighth). p_face and p_tq are partner renders. SHEET_AOVS=normal.
Cost prediction: r09 drew about 1,100 rod rows (65 rods are everything but hairs) and the profile of an r09-like figure was 28 to 33 ms with 85 to 90 percent in Vis (the hide's bound). Four-segment hairs make 4,160 analytic Quill rows (r12: 400 rows and the count showed no cost: 60 against 144 quills, 30.5 / 32.0 / 29.9 ms). The rows are drawn as bounds by the visibility pass and each costs a few instance draws, so I expect +3 to +8 ms: scene 1 about 36 to 42 ms warmed median, scene 3 (2,080 rows) about 34 to 38 ms, r09/moon_hero about 30 to 33 ms. I do not expect any of them to pass 60 ms; the 500 version is in the profile job anyway.
Prediction (before the sheet):
- s1 reads as r09/moon_hero with a fuller, softer moustache: two lobes of fine curved hairs parting around the tusks, drooping, longer at the outer edges, layered with depth; no flat broom and no level-cut brush ends because every hair tapers to a point.
- s3 (500) is visibly sparser but still reads as hair, not as the r15 broom; s4 is wispier and longer, reaching the tusk tips at the sides; s5 hangs as a curtain with the tips nearly vertical and may merge with the tusks at the centre; s6 shows two ivory cones instead of capsule rods, otherwise identical to s1.
- Luma: largest region over 0.8 for s1 within 150 to 500 px (r09/moon_hero had a bright warm brush; here finer hairs break up the regions); p_face and p_tq have no regions of note.
- Risks: hairs fighting the tusks (they hang in front of them), the hair roots visible as dots at the lobe tops, 4,000 rows slowing the cold frame to 60 ms or more.
Correction: rounds/r17/walrus_l2.loft equals rounds/r09/walrus_l2.loft except that its import line adds ray_round_cone (unused there); the partners p_face and p_tq therefore run the r09 character exactly.

Outcome r17 (view/r17.webp, 9 tiles, normal channel on; the sheet and the profile job were queued about 45 minutes each). Cold frame times 50 to 97 ms: partners 50 and 55, s1 74, s3 63, s4 88, s5 97, s6 92, s2_face 97, s2_tq 74. Over-0.8 largest regions: s1 434 px, s2_face 211, s2_tq 65, s3 273, s4 561, s5 267, s6 446, partners 26 and 65 (prediction for s1: 150 to 500: yes).
PROFILE (agent-build --gpu, loft profile, 120 frames, 960x720, Apple M4): scene 1 median 66.5 ms, p95 74.7 (Vis 61.6, Shade 3.3; contended False); scene 3 (500 hairs) median 46.5, p95 54.1 (Vis 42.2; contended True); r09/moon_hero median 39.8, p95 46.9 (Vis 35.8; contended True). PREDICTION WRONG: I said s1 36 to 42 ms and not over 60: it is 66.5, over 60. 1,040 hairs x 4 segments = 4,160 Quill rows cost about +27 ms over r09's 1,100 rod rows (the visibility pass grows with the row count, unlike r12 where 60 against 144 quills of 240 to 576 rows showed no step). The 500-hair version (2,080 rows) is +7 ms over r09 (contended, so uncertain). Fix when it matters: three segments per hair, or fewer hairs, or one looping kind as in the whisker study's muzloop (not tried).
Picture: s1 is r09/moon_hero with a finer moustache: two lobes of fine curved ivory-amber hairs part at the groove around the tusks, every hair ends in a point, they droop and fall a little longer toward the outer sides; no broom, no level-cut ends; the rest is r09 (round skull, nose ball, heavy lids, warm orange hide against deep blue). Honest faults: the hair mass starts about half-way down the pad, so the pad's top is bare and smooth (r09's rods covered more); the lobes are less bulky than r09's; the anchor still reads as an ankh on the r09 cap; hairs are slightly translucent-white at the tips.
Variants: s3 (500) is visibly sparser but still hair, not a broom; s4 (finer, 30 percent longer) is the wispiest and reaches the tusk tips at the sides (561 px bright region); s5 (droop) hangs as a parted curtain with nearly vertical tips and is the closest to the reference's weight; s6 (tapered curved tusks at r09's length) reads as ivory cones instead of capsule rods, otherwise as s1 (the normal channel shows them as tapered). The face (s2_face) with the new hairs reads as r09's face with a hair curtain; the 3/4 (s2_tq) shows the moustache as a soft mass in front of the coat.
Scores: reads as r09 with a fuller softer moustache (yes, softer; not fuller); s3 sparser but hair (yes); s4 reaches the tusk tips (yes); s5 merges with the tusks at the centre (no: parted); luma 150 to 500 for s1 (434); cost (NO, 66.5 ms).
r17/s1..s6, p_face, p_tq: kept; the partners are valid (same character and moon light).
