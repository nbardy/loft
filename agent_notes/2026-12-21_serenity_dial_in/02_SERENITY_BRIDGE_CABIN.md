# Lane 2 Brief — True *Serenity* Bridge Cabin Shape Rebuild

## Owner Critique (Exact Signal)

- *"Also the bridge has a ways to go — the classic cabin shape is not like the reference."*
- Earlier approved look notes to **preserve**:
  - Owner liked the **moody chiaroscuro lighting**, warm tungsten gooseneck pools, cyan ghost-hand outline/reflection (`ghost.wgsl`), glowing dinosaurs, and smoother 127f dolly motion from `6cec2803`.
  - Owner also said: *"keep in mind we want to match the show and we want nice framing for our cinematics and to take visual liberty."*

---

## Root Cause Diagnosis (Look Directly at `ref1`, `ref2`, `ref3`)

Inspect ALL 3 reference photos right now before writing a single line of geometry:
- `/Users/nicholasbardy/git/loft/out/serenity-studies/inserts-round3/refs/ref1_serenity_bridge.jpg` (set close-up: heavy angled blue brow beam, chrome grab handle, perforated acoustic ceiling, angled side windows wrapping back, chunky weathered steel-blue box console + seat)
- `/Users/nicholasbardy/git/loft/out/serenity-studies/inserts-round3/refs/ref2_serenity_bridge.jpg` (deck & wrap-around station view: grated floor, pedestal console with wide L-wing, chunky tan bucket seat)
- `/Users/nicholasbardy/git/loft/out/serenity-studies/inserts-round3/refs/ref3_serenity_bridge.jpg` (THE signature wide movie silhouette!)

Compare `ref3_serenity_bridge.jpg` against our previous `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-synthesis/stills/bridge-wide.png`. Here are the **4 exact structural errors** that broke the *Serenity* silhouette:

1. **WRONG WINDSCREEN TOPOLOGY (3 panes instead of 2!):**
   - Previous build had a narrow fighter-jet **3-pane symmetrical bay window** (two A-pillars framing a flat center pane).
   - **Real *Serenity* (`ref3`)** has **ONE MASSIVE RIBBED / CORRUGATED CENTER SPINE MULLION** tilting forward/down at the nose, splitting **TWO HUGE RAKED TRAPEZOIDAL FORWARD WINDOWS** (left port window + right starboard window, sweeping wide and high around both stations like an armored helicopter / freighter gunship canopy!).
   - Above and wrapping around the sides (`ref1`), a **heavy angled steel-blue brow girder** sweeps outward and downward, complete with the **chrome grab bar**, Chinese industrial brow stencil, and **overhead angled side glazing / corrugated acoustic headliner**.
2. **WRONG CONSOLE LAYOUT (joined center desk instead of split twin pods!):**
   - Previous build joined both seats onto **one continuous horizontal airliner desk** right across the center.
   - **Real *Serenity* (`ref3`, `ref2`)** has **TWO SEPARATE, WIDER-SPACED L-SHAPED CONSOLE STATIONS** — **Port Co-Pilot Station (left)** and **Starboard Pilot Station (Wash, right)** — separated right down the centerline by an **OPEN SUNKEN CENTER NOSE WELL / WALKWAY**!
   - Down in that open sunken center nose well sit the **stacked dark industrial equipment cases** directly beneath the giant center window spine — completely visible between the two inner console bulkheads (`ref3`)!
3. **WRONG SEAT SPACING & CONSOLE MASSING:**
   - Move the two canvas-tan bucket seats **wider apart** so each pilot sits inside their own roomy L-shaped wrap-around cockpit pod (with heavy chamfered Prussian-blue painted steel pedestal walls facing the center aisle, an angled inboard side-deck wing, and tiered forward switch/CRT bays — NOT sleek curved symmetrical sci-fi piping).
   - Keep **Wash's dinosaurs** lined up along the **inboard-front brow of the starboard pilot console** (just like `ref3`, with zero clipping and clean contact), and hang **two paired overhead CRT displays** on the starboard brow + **one overhead CRT** on the port brow (`ref3`)!
4. **CINEMATIC FRAMING & GHOST HAND INTEGRATION:**
   - Because the `LAUNCH` throttle + ghost hand are the hero story beat of our orbital-burn insert, place the **`LAUNCH` throttle quadrant** cleanly on the **inboard-center edge of the Starboard (Wash) pilot station** (angled slightly toward the aisle/camera so the opening wide shot establishes the full unmistakable *Serenity* dual-window + center-spine + split-console silhouette with the planet glowing through BOTH giant trapezoidal windows, and the smooth dolly tracks naturally right across the open aisle onto Wash's dinosaurs and `LAUNCH` throttle grip!).
   - Keep 100% sightline clearance across all 127 frames (no chair headrest, truss, or monitor clipping the camera path).

---

## Lighting, Materials & Motion (Preserve What Already Won!)

- **Material craft (`ref1`):** Weathered, chipped, riveted **industrial Prussian-blue / slate-blue painted steel** on the heavy chamfered console boxes and overhead brow beams (scuffed bare-metal chamfer wear, bolt heads, recessed louvers), warm aged tan canvas-leather bucket seats (`"LOCK SEAT IN FLIGHT"` placards), grated steel floor deck, and dusty glass panes with faint interior reflection.
- **Lighting (`6cec2803` chiaroscuro foundation):** Deep moody cockpit shadow trough so the cabin feels atmospheric and grounded; focused warm **amber gooseneck pools** on both console desks; **cool orbital earthshine** pouring through the two giant trapezoidal windows onto the chamfered blue bulkheads and seat shoulders; luminous backlit green/amber annunciator banks and crisp overhead CRTs; refined **cyan ghost-hand outline + dinosaur bounce** (`ghost.wgsl`).
- **Planet through the windows:** Wire in Lane 1's new `iss-night-sunglint` (`id 43`) once ready (and render with `id 35` or `43` cleanly).

---

## Owned Files & Renders

- **Edit only:** `scenes/serenity_studies/inserts/{cabin.js,cabin-mesh.wgsl,parts.js,set.js,shots.js,cameras.js,surface.wgsl,lamps.wgsl,ghost.wgsl,watch.cjs}` (keep `pipe-embers.wgsl` untouched — owned by Lane 3!).
- **Render to `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/`** (via `agent-build --gpu-share` / `--gpu-burst`):
  - `stills/bridge-wide-v3.png` (establishing dual-station V-nose silhouette — MUST immediately read as *Serenity* next to `ref3`!)
  - `stills/bridge-oblique-v3.png` (3/4 interior probe showing split center aisle, stacked crates, and L-consoles)
  - `stills/bridge-beat44-v3.png` (cyan flash + dinosaurs)
  - `stills/bridge-shoulder-v3.png` (over-the-shoulder Wash station framing)
  - `stills/bridge-beat84-v3.png` (grip beat)
  - `stills/bridge-beat124-v3.png` (ignition beat)
  - `cockpit-v3.mp4` (full 127-frame smooth motion clip, H.264)
- **Self-Critique Gate:** Place `bridge-wide-v3.png` right next to `ref3_serenity_bridge.jpg` and `ref1_serenity_bridge.jpg`. Ask ruthlessly: *"If you showed this to a Firefly fan with zero caption, would they instantly say 'That's Serenity's bridge'?"* Do NOT settle until the giant 2-pane raked windscreen, thick corrugated center spine, split twin L-stations, sunken center crate aisle, and weathered blue steel cabin read unmistakably as *Serenity*.
