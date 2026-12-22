// The jet study's variants. Each row names a gas handler in jets.wgsl (the main
// launch exhaust, 12.96-15 s) and a plume handler in plumes.wgsl (the two side
// jets, 8.2-12.65 s), and says in one line what it changes. span is 'launch'
// (the film's jet pass, cut at 14.81 s; clips 12.9-15 s) or 'linger' (the pass
// runs to the end of the film; clips 12.9-18 s). See SPANS in study.cjs.
const variants=[
  {name:'original', gas:'gasOriginal', plume:'plumeOriginal', span:'launch',
   line:'The film as shipped (commit b01fb0fa).'},
  {name:'warp', gas:'gasWarp', plume:'plumeOriginal', span:'launch',
   line:'The owner\'s idea alone: two levels of curl-noise domain warp that grow with the gas\'s age; width and colour unchanged.'},
  {name:'selfsim', gas:'gasSelfsim', plume:'plumeOriginal', span:'launch',
   line:'Eddy size follows the local radius, and the radius grows with the gas\'s age: fine near the ship, big and cooler by the camera.'},
  {name:'pairing', gas:'gasPairing', plume:'plumeOriginal', span:'launch',
   line:'Discrete shear rollers that pair up (spacing doubles) as they age, with calm and violent stretches.'},
  {name:'throttle', gas:'gasThrottle', plume:'plumeOriginal', span:'launch',
   line:'Uneven engine pulses at emission: bright swelling knots, thin gaps and misfires, carried with the gas.'},
  {name:'billows', gas:'gasBillows', plume:'plumeOriginal', span:'launch',
   line:'The jet breaks up after half a second into separate puffs that cool to ember red and dark soot.'},
  {name:'mix', gas:'gasMix', plume:'plumeScaled', span:'launch',
   line:'Self-similar eddies, one level of age-growing warp, gentle throttle knots, cooling with age and soot in the oldest gas.'},
  // Round 2, A: the mix leaning toward the warp and the throttle knots.
  {name:'warpmix', gas:'gasWarpmix', plume:'plumeOriginal', span:'launch',
   line:'mix with a much stronger two-level curl warp; fine strands take only a third of it (no marble), and flame tips come in ragged clusters (no even comb).'},
  {name:'knots', gas:'gasKnots', plume:'plumeOriginal', span:'launch',
   line:'mix with full throttle knots and misfire gaps that keep swelling as they age, so they stay distinct all the way to the camera.'},
  {name:'knotwarp', gas:'gasKnotwarp', plume:'plumeOriginal', span:'launch',
   line:'Both: the strong warp and the carried knots together.'},
  {name:'ribbon', gas:'gasRibbon', plume:'plumeOriginal', span:'launch',
   line:'Bold: the white-hot core is its own ribbon, whipped sideways by the warp inside a softer flame, with knots riding on it.'},
  // Round 2, B: the trail stays where it was laid and breaks into billows.
  {name:'linger-short', gas:'gasLingerShort', plume:'plumeOriginal', span:'linger',
   line:'World-fixed exhaust that cools from ember to lit smoke, widens to about 1 hull and fades within about 1.5 s after the ship has gone.'},
  {name:'linger-long', gas:'gasLingerLong', plume:'plumeOriginal', span:'linger',
   line:'The same trail hangs to the end of the film, widening to about 1.4 hull and breaking into separate billows.'},
  {name:'linger-big', gas:'gasLingerBig', plume:'plumeOriginal', span:'linger',
   line:'Large, slow billows: a big launch cloud that swells to about 2.2 hull with eddies 1.7 times larger, still there at the end.'},  // Round 3, A: knotwarp with the original's volume given back in steps.
  {name:'kw-core', gas:'gasKwCore', plume:'plumeOriginal', span:'launch',
   line:'knotwarp with a little volume back: a third less dimming between knots, the centre cone partly back on the axis under the folds.'},
  {name:'kw-full', gas:'gasKwFull', plume:'plumeOriginal', span:'launch',
   line:'Fuller: gaps nearly as bright as the original, the core cone on the axis and 15% wider, the warp kept off the core.'},
  {name:'kw-fullest', gas:'gasKwFullest', plume:'plumeOriginal', span:'launch',
   line:'Fullest: no thinning or dimming between knots, a 22% wider centre cone, no soot; folds still on the silhouette and knots still brighter.'},
  // Final round: the original's straight young jet, then kw-full's waves (jetOnset).
  {name:'onset-short', gas:'gasOnsetShort', plume:'plumeOriginal', span:'launch',
   line:'Original for the youngest gas: body hands over to kw-full at 0.06-0.18 s of age, waves and knots grow over 0.10-0.35 s.'},
  {name:'onset-long', gas:'gasOnsetLong', plume:'plumeOriginal', span:'launch',
   line:'A long straight jet: body hands over at 0.25-0.5 s of age, waves and knots grow over 0.35-0.9 s.'},
  {name:'onset-growth', gas:'gasOnsetGrowth', plume:'plumeOriginal', span:'launch',
   line:'Shear-layer growth: ripples grow e-fold every 0.07 s from 1% at birth and saturate by 0.45 s; body hands over at 0.2-0.4 s.'},
  // The finalized jet: onset-growth's settings, jetOnset(w0 .2, w1 .4, g0 .3, tau .07) over kw-full (fill .7).
  {name:'final', gas:'gasOnsetGrowth', plume:'plumeOriginal', span:'launch',
   line:'Final: the original jet for gas younger than 0.2 s (and for the whole launch until 13.16 s); body hands over to kw-full by 0.4 s; kw-full\'s waves and knots grow from 1% ripples, e-folding every 0.07 s, centred at 0.3 s of age.'},
  {name:'final-tamed', gas:'gasFinalTamed', plume:'plumeOriginal', span:'launch',
   line:'Final with near-camera distance attenuation (z < 10.5 hull): keeps final\'s onset, waves and knots down the trail while taming radius bloat, sideways curl lobes and knot glare as old gas passes the lens at 14 s.'},
  {name:'final-staged', gas:'gasFinalStaged', plume:'plumeOriginal', span:'linger',
   line:'Collimated ignition with aging, expanding shear layers that cool independently of thrust.'},
  {name:'final-volumetric', gas:'gasFinalVolumetric', plume:'plumeOriginal', span:'linger',
   line:'Ray-marched plasma and absorbing smoke with three-dimensional curl and independent parcel cooling.'},
  {name:'final-fibre3d', gas:'gasFinalFibre3d', plume:'plumeOriginal', span:'linger',
   line:'Staged Mach diamonds opening into rolling sheets of incandescent fibres and backlit smoke pockets.'},
  // Round 3, B: the knotwarp jet itself stays behind (no volume).
  {name:'stay', gas:'gasStay', plume:'plumeOriginal', span:'linger',
   line:'Failed attempt (round 3, not shown): the kw-full jet stays, swells, separates into puffs and cools. Near the camera the swollen beam turns into stripes and its end cut shows as a straight line.'},
]
// Not shown on the page: the measurement's gas-free baseline.
const instruments={bare:{gas:'gasNone',plume:'plumeNone',span:'launch',line:'No main jet and no side plumes.'}}
// Variants whose side plumes are filmed at 10.25 s and 9.5-11.5 s.
const plumeShots=['original','mix']
module.exports={variants,instruments,plumeShots}
