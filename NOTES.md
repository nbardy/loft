# heist_scene_v1 · Robin Hood's NVIDIA GPU Heist (spec `robinhood_gpu_heist`)

An 8.0 s, three-beat diorama short written in pure Loft. Robin Hood lifts two glowing NVIDIA GPU blades out of
Sam Altman's chrome AI vault, swings across the chasm on a rope arrow, and hands them to a golden Hugging Face
mascot, who hugs them.

- Scene: `scenes/robinhood_gpu_heist/main.loft` (897 lines), with rig and primitive helpers in `kit.loft` (84 lines).
- Preview and audit: `scenes/robinhood_gpu_heist/cpu_preview.py`.
- Contact sheet: `renders/robinhood_heist_4beat.webp`, archived under
  `out/rollouts/robinhood_gpu_heist/20261208_claude_parallel/heist_scene_v1-opus55/`.
- `crates/` diff: 0 lines.

## Verification status (read this first)

- `./target/lab/loft check` passes with exit 0 on both `main.loft` and `kit.loft`. Derived Lipschitz constant per kind:

  | Kind | Derived L |
  |---|---|
  | Vault | 2.0 |
  | Courtyard | 2.414 |
  | Rope | 1.0 |
  | Robin | 1.0 |
  | Sam | 1.25 |
  | HuggingFace | 1.55 |
  | Blades | 2.0 |

  Every kind also has a finite proven extent.
- **No GPU frame was rendered.** For the whole session the GPU was held by a 7-hour ML training job with four more
  jobs queued behind it, and host memory sat at 5–9% available under a pressure warning.
- The contact sheet therefore comes from the CPU preview, which does not re-author the scene.
  - `cpu_preview.py` mechanically translates every `fn`, `param`, kind `shape`, `map` pipeline and `union … with`
    block of `kit.loft` + `main.loft` into NumPy, then sphere-traces the result.
  - Geometry, rig, animation, materials, zone fills, sky and camera are the same expressions the Loft scene evaluates.
  - The stdlib pieces the scene imports are mirrored line for line from source: the `sdf::solid` primitives, the
    `materials::bsdf` lobes, the 1 sun + 12 Fibonacci sky patch loop of `integrators::direct::sun_sky`, and Narkowicz
    `loft_aces` followed by sRGB.
  - Known differences from a GPU beauty frame: a soft-shadow march replaces ShadowMap + contact shadows, a 5-tap
    normal AO replaces Loft's AO, there is no Kulla–Conty multiscatter term, and there is no TAA.
  - The first real Loft GPU frame is still owed. Run it when the GPU frees up:
    `agent-build --gpu-burst --max-minutes 3 -- ./target/lab/loft still scenes/robinhood_gpu_heist/main.loft out/heist_t3.8.png --size 1600x900 --t 3.8 --set sim_time=3.8` (the hero close-up adds `--set shot=1`),
    or the `loft-tools serve /render` route with `"audit_hdr": 0`.

## Story and timing (24 fps, 192 frames)

| Beat | Time | Action |
|---|---|---|
| 1 Vault heist | 0.00–2.60 s | Robin crouches at the open rack (glass door swung ~100°) and slides the two-blade stack out (0.50–0.92 s). Turns, gathers, and sprints along the vault deck (1.42–2.35 s). Sam does a double-take (eyes and mouth snap open at 1.55–1.70 s), then lunges with a reaching arm (1.90–2.40 s). Robin leaps at 2.35 s, cuts the tie-back cord and grabs the rope. |
| 2 Across the divide | 2.60–5.20 s | Pendulum swing from the arrow at `[0, 3.70, 0.55]`, 3.10 m rope, ±38°, a half-cosine over 2.4 s. Blades held aloft in the free hand, cape dragged by angular speed. Sam chases to the platform edge (2.60–3.60 s) and waves both arms (3.50–3.90 s onward). The key light runs from cool cyan vault fill on the left to golden sun on the right. |
| 3 Delivery | 5.20–8.00 s | Robin drops into a superhero kneel at x = 1.72 (5.00–5.32 s, 2.5 cm settle dip). Blade thrust 5.45–6.15 s, toss 5.80–6.30 s (parabolic 0.45 m arc with one yaw spin), then a "ta-da" flourish. The Hugging Face mascot raises open palms (5.60–5.90 s), catches, hugs (6.30–6.60 s) and bounces (6.45 s onward), with a head wiggle. |

How the animation is built:
- **Robin:** one sequencer (`rb_seq` / `rb_seqf`) blends five pose keys (crouch-pull, turn, sprint, swing, kneel)
  with smoothstep windows. Hands and feet are IK goals solved analytically (`ik_end` reach clamps; knee and elbow
  poles), so no limb ever stretches.
- **Ground contact:** in every ground phase the feet are keyed in world height (`0.07 − root.y`), not
  root-relative, so a bobbing pelvis can never push a foot through the deck.
- **Sam and the Hugging Face mascot:** the same pattern, with their own windows.

## Sculpt choices

Each character is meant to read as a silhouette before materials. Proportions are chibi-heroic, with heads at about
1/5 of height so faces read from the 5 m director camera.

- **Robin Hood:**
  - **Hat:** a pointed Lincoln-green cap with a tilted brim, a turned-up peak and a red feather (a tapered
    `round_cone`; a static radius, so it is safe).
  - **Costume:** a cape on its own hinged frame, so it drags behind the swing; a belted tunic with buckle and
    strap; a quiver with three fletched shafts across the back.
  - **Face:** moustache, goatee, grin.
  - **Limbs:** brown leather boots, bracers and gloves. Two-capsule tapered thighs (0.066 → 0.054 m).
- **Sam Altman:** tall and slender: charcoal crewneck, jeans and white sneakers. A clean geometric head with short
  swept hair and a quiff, and a glowing tablet on its own tilted frame. The double-take is in the face: the whites
  scale up, the brows lift and the mouth capsule morphs into an "O".
- **Hugging Face mascot:**
  - **Head and face:** a cushion head (ellipsoid 0.41 × 0.385 × 0.38) with merged rosy cheeks. The 🤗 face is built
    as three capsule `^^` arc eyes per side and a wide open grin carved with `smax` against a parabola
    (`y + 0.055 − 1.1x²`), with a tongue inside.
  - **Hands:** two golden mittens (a palm plus four fingers and a thumb) on their own yaw and roll frames, so they turn
    from a wave into a cradle.
  - **Body:** an orange open-source hoodie with drawstrings.
- **GPU blades:** two 0.33 × 0.064 × 0.21 m blades.
  - Champagne-gold DGX-style shroud with machined fin slots that expose an aluminium core.
  - Two fan bays with chrome rims.
  - 18 mm emissive NVIDIA-green light bars on both long faces, plus a status window.
  - The blades also cast a green glow onto nearby surfaces through `zone_fill`.
- **Sets:**
  - **Vault:** chrome and brushed white, four black racks with emerald LED rows, a glass door and a cyan floor grid.
    The canopy roof shades it from the sun.
  - **Courtyard:** timber-framed cottage wall with a lit window, a sloped tile roof and a round timber podium.
    Around it: crates, terracotta pots, bushes and a lantern post.
  - **Background:** the sky carries a distant skyline. Blocky server towers with green windows on the cool side and
    rolling hills on the warm side, so the chasm reads as depth.

## Material palette

| Element | Lobes |
|---|---|
| Robin tunic, cape, hat | `cloth` = GGX 0.85 + sheen + fill emission; Lincoln greens from `[0.15, 0.44, 0.10]` (hat) to `[0.05, 0.17, 0.055]` (cape lining) |
| Leather, quiver, boots | `mat` GGX with warm browns |
| Skin | `skin` = GGX 0.48 + `sss([0.75, 0.22, 0.12], 0.12)` |
| Sam | charcoal sweater `[0.055, 0.056, 0.062]`, denim `[0.10, 0.17, 0.33]`, white sneakers; tablet screen `emit_lobe` cyan UI bars |
| HF mascot | `glossy` = GGX 0.32 + coat 0.6 on golden `[0.98, 0.66, 0.06]`; blush and dark mouth interior are masks in `hf_head_mat`; orange hoodie `[0.80, 0.24, 0.09]` |
| Vault | chrome GGX 0.10 metal; white enamel walls; rack LEDs `emit_lobe` emerald; floor grid cyan emission |
| Courtyard | timber, plaster, terracotta, leaf green; window warm emission |
| Narrative light | one warm sun `[2.7, 2.15, 1.55]` from front-right. The canopy shadows the vault. Albedo-weighted fills: cool vault fill fading out by x = 0.6, warm timber bounce, rack emerald spill, and blade glow `1/(1 + 28 r²)` that travels with the stack. |

## Lipschitz engineering (what made `loft check` pass with practical L)

- **Typed primitives in map frames.** The animated kinds use stdlib typed primitives (`capsule`, `sphere`,
  `ellipsoid`, `round_box`) on points inside `map` frames (`move |> rot_y |> rot_x`). The compiler certifies these
  at L = 1 even with animated endpoints and angles. The same helpers on plain `rgb` derived L ≈ 1e17, and a hand
  rotation helper derived 3.58.
- **No `round_cone` on IK limbs.** It divides by a segment length that interval analysis cannot keep away from
  zero. Tapered limbs became two capsules.
- **No `floor` or `fract` in fields.** Rack repetition is an explicit 4-rack min. Fin and groove slots use a
  1-Lipschitz sine groove `(P/π)|sin(πu/P)|`, which stays a lower bound on the true distance. `floor` and `fract`
  remain in materials only.
- **Bound spheres.** Every animated member is wrapped in `max(member, world bound sphere)`. Interval rotation by a
  time-dependent angle otherwise lets far-away boxes contain the origin (E212).
- **Clamps for extent.** The clock is clamped to [0, 8]. Commented no-op clamps on IK results and on `blade_center`
  give the extent prover a box it can use.

## Visual self-critique

See the bottom section, written after inspecting the final sheet.

## Motion audit (CPU, all 192 frames at 24 fps)

`cpu_preview.py audit` evaluates two things every frame: all seven kinds at 4096 random points around the action,
plus every rig and prop function (roots, yaws, blade centre, rope end, carry point), checked for NaN/Inf; and each
character's own field on a 161 × 161 grid of points 3 mm below the deck top (or below the podium top under the
Hugging Face mascot), spaced 1.5 cm around its root. Result: `renders/robinhood_heist_audit.json`.

The audit caught three clips, all fixed and commented at the code site:

| Clip | Depth | Cause | Fix |
|---|---|---|---|
| Robin's kneeling right knee | 1.5 cm static, 5.9 cm at the settle dip | analytic IK with thigh = shin = 0.42 m and a down-forward pole put the knee capsule below the deck at pelvis 0.53 | kneel pelvis 0.58, dip 2.5 cm |
| Robin's boots mid-swing (t = 3.42 s) | 4.2 cm | the pendulum root is only 0.76 m up as it passes the vault edge | swing legs tucked (feet −0.58/−0.52 m) |
| Hugging Face mascot's legs | 1.2 cm | the leg capsules ended 2 cm below the shoe soles and poked into the podium whenever the hop reached 0 | leg capsules end 5 cm higher, inside the shoes |

## Visual self-critique (from the final CPU contact sheet)

What reads:
- **All three beats work as silhouettes.**
  - Robin is crouched with the gold-and-green stack beside the open rack while Sam stands unaware.
  - Robin swings on the rope with the stack held aloft while Sam throws both arms up at the vault edge.
  - Robin kneels in a "ta-da" while the mascot beams and hugs the glowing stack.
- **The Hugging Face mascot** is the strongest design: `^^` eyes, a huge open grin with a tongue, rosy cheeks and
  splayed golden palms read as 🤗 at thumbnail size.
- **The cool/warm split carries the story.** The chrome vault sits on the left, the dark chasm with distant server
  towers in the middle, and the timber cottage in golden sun on the right.
- **The hero close-up (t = 5.75 s)** catches the actual hand-off: Robin's arm is extended with the stack into the
  mascot's raised hands.

What is weak, in priority order:
1. **Robin's face is too small to read.** The hat brim shades it, and at 800 px panels the eyes and grin disappear.
   His head should be ~15% larger, with the brim tilted up, and the eyes need a specular catch-light.
2. **The swing cape is a stiff plank.** It is one thin ellipsoid on a hinge, and at full trail it sticks out
   horizontally like a green board. It needs two or three chained segments with a lag, or a wider, flared,
   curved sheet.
3. **The vault is white, not cool cyan.** The sun enters under the canopy from the front-right, so the walls clip
   toward white under ACES. The canopy should overhang further toward the camera, or the vault fill should be
   cyan-tinted at lower intensity, so the left half reads cold. The glass rack door reads as an opaque teal slab.
4. **Beat 1 has about 35% dead frame on the right.** The cottage side wall and the chasm sit there. The beat-1
   camera target should move ~0.6 m left, or the chasm edge should come into frame at a lower angle.
5. **The blades are still small beside the characters.** The light bars are 18 mm, readable but thin. The stack
   could scale 1.25×, with the grip offsets adjusted.
6. **Sam's double-take is not in any panel.** It happens at 1.55–1.70 s, and t = 1.0 shows him calm. A t = 1.8
   still would show the shock face and the lunge.

Preview caveat: these are CPU frames of the same SDF and material expressions, not GPU beauty frames. The ShadowMap,
contact shadows and TAA will soften and ground the result somewhat differently.
