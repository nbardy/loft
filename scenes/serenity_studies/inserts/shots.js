// The insert sequence as named data. inserts.cjs has one handler per `kind`:
//   metal    a close-up camera from ../../orbital_burn/framing.js on a small
//            move, in the film's own lighting
//   sign     the name plate with the surroundings darkened and its lamp
//            striking on as a spotlight
//   cockpit  a path through the cabin; a ghost hand pushes a throttle lever
//
// Camera keys, at `u` (0..1 of the shot):
//   {u, view, move:[right,up,forward], look:[right,up], zoom}
//     a framing.js preset. `move` shifts the eye in the preset's camera frame
//     in units of its range (a dolly: the lens angle is kept, so a push
//     reframes with real parallax). `look` shifts the aim point in units of
//     the frame height. `zoom` scales the lens angle (<1 is tighter).
//   {u, eye, target, lens, roll, aperture, near, exposure}
//     hull coordinates. `lens` is frame height / distance at the target
//     (2 tan of half the vertical angle).
// Keys are joined by a C1 cubic through every key; `ends` gives the speed at
// the first and last key as a fraction of the mean (0 settles, 1 moves through
// the cut).
const cut=10.625 // film seconds: the film's tightest framing; it zooms out from here
module.exports={
  // Round 2 writes to its own folder; round 1 is out/serenity-studies/inserts.
  out:'inserts-round3',
  film:'out/serenity-cinema/Serenity-Cinema-48.mp4', cut, fps:24, size:'1200x520',
  // Where the film comes back: 0.46 s before the drive ignites (preview.js
  // launch starts at 12.96 s), after the side jets have died (12.65 s).
  resume:12.5,
  // Story time for the simulation inside every insert: the cut point.
  time:cut,
  shots:[
    {name:'hinge', kind:'metal', seconds:2, ends:[1,1],
      line:'Mid close-up of a hinge pin, its service lamp and the copper lines: a sideways drift with a slight push.',
      keys:[{u:0,view:'Hinge',move:[.045,.01,-.01],look:[.02,0]},{u:1,view:'Hinge',move:[-.045,-.01,.06],look:[-.02,0]}]},
    // Round 3: Rivets becomes the start of a move down the drive collar to
    // the copper feed line, where sight glasses show the fireflies streaming
    // toward the engine (parts.js feedLine and sightGlasses, pipe-embers.wgsl).
    {name:'feed', kind:'feed', graph:'extras', seconds:4, ends:[.15,.15],
      line:'Down the drive collar from the riveted strap to the copper feed line: through its sight glasses the fireflies stream aft into the engine.',
      keys:[{u:0,view:'Rivets',move:[.02,.07,-.14],look:[.02,.16],zoom:1.06},
        {u:.4,view:'Rivets',move:[-.01,-.05,.2],look:[-.02,-.06],zoom:.98},
        {u:1,eye:[.585,.245,-1.045],target:[.4815,.1526,-1.09],lens:.62,roll:.1,aperture:.12,near:.02,sun:0,world:0}],
      // Embers along the whole line (only those inside a sight glass show):
      // count, mean speed in hull units per second, clock offset.
      embers:{count:110,speed:.06,start:3}},
    {name:'sign', kind:'sign', seconds:2.75, ends:[.6,.3],
      // The shot before fades to black over its last `dip` frames.
      dip:6,
      line:'The name plate in the dark; its lamp strikes, stutters and warms to a steady pool of light. A slow push in.',
      keys:[{u:0,view:'Registry',move:[.10,.02,-.05],look:[.06,0]},{u:1,view:'Registry',move:[-.05,-.01,.08],look:[-.02,0]}],
      // Everything but the name lamp is multiplied by `dark`. The lamp's
      // light is `boost` times the original at full strike, narrowed by a
      // cone exponent `spot` about its axis (the core). The skirt is the same
      // lamp to a wider cutoff under a cos^skirtSpot cone at `skirt` of the
      // core, so the whole word reads (surface.wgsl signRelight).
      light:{dark:.16,boost:2.4,spot:3,skirt:.32,skirtSpot:.7},
      // The strike, as [frame at 24 fps, level] breakpoints joined linearly
      // (see strike() in inserts.cjs): two false starts, a catch, a dim
      // warm-up and steady light. Colour runs from sodium orange at low
      // level to the lamp's own warm white at full; the warm-up shimmers 4%.
      strike:[[0,0],[9,0],[10,.9],[11,.15],[12,0],[18,0],[19,.6],[20,0],[21,.35],[22,0],
        [27,0],[28,1],[29,.2],[30,.15],[44,.55],[50,.9],[54,1],[65,1]]},
    {name:'cockpit', kind:'cockpit', graph:'extras', seconds:127/24, ends:[1,.6], clock:'film',
      line:'From the pilot\'s seat, looking out past the toys through the windows at the stars: a ghost glow gathers on the toys, the T. rex flickers, a ghost hand reaches for the launch throttle, grips it, and yanks it down; its lamps run and the launch lamp fires.',
      keys:[
        {u:0, eye:[.062,.478,1.905], target:[.026,.418,2.04], lens:1.22, roll:0, aperture:.006, near:.003, exposure:1.2, sun:'film', world:1},
        {u:1, eye:[.058,.475,1.915], target:[.03,.414,2.04], lens:1.14, roll:0, aperture:.006, near:.003, exposure:1.2, sun:'film', world:1}],
      // The launch throttle (parts.js throttles): one name swaps the design.
      throttle:'quadrant',
      // The seat the camera sits in is cut for this shot (extras-place.wgsl).
      seat:{min:[.022,.28,1.84],max:[.135,.56,1.975]},
      // The end scene's sky and the baseline's planet, turned to a heading:
      // at 1.57 rad the galaxy band crosses the upper windscreen and the
      // planet's limb rises at the bottom of the left pane.
      sky:{stars:'starlight-rich',planet:'moonlit-clean',heading:1.57},
      // Hand length; `from` is where the reach starts, in hand lengths from
      // the grip (to the pilot's right, below, behind).
      hand:{size:.027, from:[-.6,-1.2,-1.4]},
      // Beats in frames (24 fps) from the start of the shot:
      //   glow     rises [0..1], holds, falls [2..3]
      //   flicker  the T. rex lights on these frames
      //   reach    the hand fades in below the frame and eases onto the grip
      //   grip     the fingers close; the armed lamp blinks from here; held beat
      //   wind     anticipation: the lever eased forward, grip tightening
      //   yank     the pull, accelerating into the stop at its last frame;
      //            travel lamps light as it passes, all flare and the launch
      //            lamp fires at the stop
      // The shot ends two frames after the stop (frame 126).
      beats:{glow:[16,40,66,80], flicker:{44:1,45:.5,47:1,48:.25}, reach:[56,80], grip:[80,88], wind:[104,114], yank:[120,124]}}
  ],
  // Stills for the owner's choices (inserts.cjs decide; the page shows them
  // as rows). A still is a shot frame, with a patch and/or a camera, or an
  // existing image (path from ~/git/loft).
  decisions:[
    {name:'throttle', title:'Decision: the launch throttle',
      line:'Three designs, each real geometry in parts.js with the ship\'s own metals and lamps, from the shot\'s camera (hand on the grip, frame 100) and from a close three-quarter view. The shot uses the one named in shots.js (`throttle`); swapping is one name.',
      stills:['quadrant','latch','dring'].flatMap(t=>[
        {caption:t+': from the seat, frame 100',shot:'cockpit',frame:100,patch:{throttle:t}},
        {caption:t+': three-quarter, lever at rest',shot:'cockpit',frame:8,patch:{throttle:t},
          camera:{eye:[-.034,.462,2.0],target:[0,.432,1.965],lens:.75,near:.002,aperture:.004,exposure:1.25,sun:'film',world:1}}])},
    {name:'framing', title:'Cockpit framing: round 2 and round 3',
      line:'Round 2 sat behind the seat back (the padded leather in the lower frame was the seat\'s own head restraint) at eye height 0.485; round 3 cuts the seat, sits at a seated eye (0.478, z 1.905, where the seat back stood) with a wider lens.',
      stills:[{caption:'round 2, frame 100',image:'out/serenity-studies/inserts-round2/frames/cockpit/0100.png'},
        {caption:'round 3, frame 100',shot:'cockpit',frame:100}]},
    {name:'sign', title:'Sign: round 2 and round 3, lamp steady',
      line:'Round 3 adds the skirt (the whole word lit, the core still the hot spot) and distinct finishes: gloss enamel disc with crazing and chips to primer, gold metallic lettering, satin black field with dust, bare worn steel frame, polished brass ring.',
      stills:[{caption:'round 2, frame 60',image:'out/serenity-studies/inserts-round2/frames/sign/0060.png'},
        {caption:'round 3, frame 60',shot:'sign',frame:60}]}
  ]
}
