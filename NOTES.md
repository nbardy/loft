# Face 05: Razor Fang Berserker (`face_05_razor_fang_berserker`) — Design & Critique Log

## Art Brief (Visual Art Direction)

- **Subject & ONE Focal Point:** A terrifying obsidian gorilla berserker head carved from razor-sharp, fractured jet-black volcanic glass. The single focal point is the ferocious mid-face — razor-angled brow shelf plunging down into deep sunken sockets over a forward-thrust prognathic snout and a snarling upper lip that parts at Roar Peak to bare jagged obsidian fangs/canines framed by fiery crimson maw/socket radiance.
- **Light & Cause:** Four studio softboxes (cool-white overhead key, warm-white front-left raking key, cool blue-slate rear rim, crisp front-right kicker) slice razor-sharp specular reflections across intersecting conchoidal glass cleavage planes. At Rest (0), the obsidian is 100% cold, pitch-dark glass — zero lava emission anywhere. At Roar Peak (3), volcanic crimson-orange radiance erupts strictly inside the carved orbital fissures, deep eye sockets, and recessed inner maw throat, backlighting the jagged obsidian fangs and catching secondary specular glints off the glass cheeks and snout.
- **Value Plan (3 Groups):**
  1. *Abyssal Dark (~70%):* Jet-black volcanic obsidian glass body & shadowed hollows (`albedo 0.0022–0.0040`), deep recessed eye sockets, pitch-black shadow planes under the overhanging brow.
  2. *Mid-Tone Cool Sheen (~20%):* Grazing Fresnel reflections and faceted conchoidal shard tilts catching the dark studio fill (`roughness 0.04–0.11`) plus tiny 5% matte charcoal-black volcanic rind accents (`albedo 0.006`, `roughness 0.58`) hugging fracture rims.
  3. *Razor Light Accents (~10%):* Crisp white-silver specular slices along razor cleavage ridges, brow bevels, and obsidian fangs; and during Roar Peak, concentrated blazing orange→crimson molten channels strictly inside carved orbital fissures, eye sockets, and inner maw throat.
- **Quiet Budget (~45%):** Broad, smooth conchoidal obsidian mirror planes across the cranium, cheeks, forearms, and dark studio backdrop stay uncluttered and deep black so the sharp shard edges, brow silhouette, fangs, and roar-peak crimson glow read immediately even at 25% thumbnail scale.
- **Palette as Relationships:** Jet-black obsidian glass (`#040507`) mirrors the cool neutral studio softboxes; tiny matte volcanic rind stays deep charcoal-black (`#0b0c0e`) — **ZERO pale grey granite anywhere**; crimson-amber roar fire (`1550 K` → deep crimson shift on peak) lives exclusively in recessed sockets, carved fissures, and inner roar throat.

---

## Baseline Audit (Code + GPU Queue Diagnosis)
- Baseline preview render timed out at 10m waiting behind the shared GPU queue (all 5 Wave 1 face workers queued simultaneously while an external training job holds the primary GPU slot). Rather than burning another GPU burst slot on an unmodified v3 render, we audited the v3 shaders directly (`stdlib/materials/granite_obsidian.wgsl`, `scenes/monolith_golem/main.loft`, `molten.wgsl`, `socket_cut.wgsl`):
  1. **Grey Granite Failure Mode:** `obsidian_phases()` allocated ~20% pale granitic fault fill (`phase.z`, albedo ~0.04–0.06, high roughness) + wide matte rind (`phase.x`, albedo `0.017–0.020`, `rough = 0.63`), which under 12-intensity studio softboxes + ACES tonemapping read as medium-light grey stone with narrow dark stripes.
  2. **Rest Glow Leak:** `socket_ember()` in `molten.wgsl` kept a `0.025` baseline emission even when `rumble_signal = 0, roar_peak_signal = 0`, violating v4's strict zero-glow-at-rest requirement.
  3. **Sorrowful / Flat Base Sculpt:** `head_sculpt()` in `main.loft` explicitly modeled *"sorrowfully falling outer corners"* (`+0.26*a` drooping outer brow), a flat snout (`z ~ 0.44`), and a shallow closed lip slot with no fangs or snarl curl.

---

## Attempt 1 — Hypothesis & Architecture

### Hypothesis
1. **95% Razor-Sharp Mirror-Black Obsidian Shards + 5% Matte Black Volcanic Rind (0% Grey Granite):**
   - Rewrite `obsidian_phases()` and `granite_obsidian()` in `stdlib/materials/granite_obsidian.wgsl` to set `phase.z = 0.0` (zero grey granite!), restrict `phase.x` (matte jet-black volcanic rind, `albedo 0.0055`, `roughness 0.58`) to ~5% narrow oxidized selvage ribbons along fracture edges, and dedicate ~95% (`phase.y`) to mirror-black volcanic obsidian glass (`albedo 0.0020–0.0033`, `roughness 0.040–0.115`).
   - Add a 3D Voronoi conchoidal shard cleavage layer (`obsidian_shard_cell`) inside `granite_obsidian()` that gives each obsidian shard a crisp faceted normal tilt (`~10°`), sharp micro-chipped fracture ridges (catching knife-edge specular glints), and concentric Wallner fracture ripples radiating across the mirror glass — bandlimited by `fp.width_m` for clean anti-aliasing.
   - Increase dielectric obsidian specular (`specular = 0.58`, `F0 = 0.0464` matching rhyolitic obsidian IOR ~1.54) in `composite_part.wgsl` and `composite_studio.wgsl`.
2. **Berserker Gorilla Head Sculpt with Forward-Thrust Snout, Snarling Upper Lip & Jagged Obsidian Fangs:**
   - Replace the drooping sorrowful brow with a ferocious **V-angled razor brow ridge** plunging down over the glabella and sweeping up-and-out into angular obsidian brow blades, backed by a faceted silverback **sagittal crest**.
   - Thrust the **prognathic gorilla snout/muzzle** boldly forward (`z` to `~0.56`) with faceted obsidian cheek/snout planes, broad flattened gorilla nasal bridge, and deeply carved **flared nostrils**.
   - Sculpt a **snarling upper lip arch** that curls upward over the upper canine roots (amplifying with `gape`) plus a cavernous deep-carved mouth interior when `mouth_open` rises (`gape` up to `0.115`, `drop` up to `0.068`).
   - Union **jagged obsidian fangs/canines** (hero upper canines, interlocking lower canines moving with jaw drop, jagged central incisors, and side premolar fangs) AFTER subtracting the mouth cavity so every fang stands in crisp, sharp obsidian silhouette across the gaping maw at 128³ voxel resolution (~3.5-voxel base radius, ~10-voxel canine length, blade-tapered tips).
   - Expand `HEAD_MIN.y` (`1.32`) and `HEAD_MAX.z` (`1.52`) in `main.loft` and `ray_bounds.wgsl` so the forward snout + wide jaw gape + `look_up = 1` never clip the volume box.
3. **Zero Glow at Rest -> Blazing Crimson Orbital Fissures, Sockets & Maw Glow at Roar Peak:**
   - Zero out `socket_ember()` completely when `opening <= 0.0` (100% pitch-black volcanic glass eyes at Rest and Settle, with dark glossy obsidian eye specular when unlit).
   - Upgrade `socket_cut.wgsl` with a twin-branch razor tectonic fracture (`max` of an upward brow-cleaving fissure and a downward cheek-snarl fissure, strictly preserving `FRACTURE_LIP = 2.90`).
   - Pass `mouth_open` in `signals().w` and add a **deep inner-maw crimson volcanic glow** strictly inside the rear throat cavity behind the obsidian fangs (`p.z < 0.36`, `n.z > 0.15`, gated by `roar_peak_signal * smoothstep(0.25, 0.85, mouth_open)`) so 3-bounce path tracing backlights the razor obsidian fangs with real physical crimson reflections at Roar Peak while guaranteeing 0.0 emission at Rest.

### Alternatives Rejected
- *Keeping low-opacity granite streaks (`phase.z = 0.05`):* Rejected — even 5% diffuse grey granite breaks the pure mirror-black obsidian shard aesthetic mandated for Study 05.
- *Carving fangs smaller than 1.5 cm radius:* Rejected — at `128³` `VolField` resolution (~11.3 mm voxels), sub-1.5 cm teeth blur into rounded nubs; scaling hero canines to 3.4–3.8 cm base × 10–11.5 cm height matches a 20-ton colossal titan gorilla AND guarantees razor-sharp silhouette readability.
- *Flat sinusoidal bump without Voronoi cleavage planes:* Rejected — smooth wavy black surfaces read like wet black rubber/oil rather than fractured volcanic obsidian shards.

