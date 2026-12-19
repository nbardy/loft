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
      // core, so the whole word reads (surface.wgsl signRelight). `finishes`
      // turns on the plate's relief and finishes (finish.wgsl plateFinish).
      light:{dark:.16,boost:2.4,spot:3,skirt:.15,skirtSpot:.5,finishes:true},
      // The strike, as [frame at 24 fps, level] breakpoints joined linearly
      // (see strike() in inserts.cjs): two false starts, a catch, a dim
      // warm-up and steady light. Colour runs from sodium orange at low
      // level to the lamp's own warm white at full; the warm-up shimmers 4%.
      strike:[[0,0],[9,0],[10,.9],[11,.15],[12,0],[18,0],[19,.6],[20,0],[21,.35],[22,0],
        [27,0],[28,1],[29,.2],[30,.15],[44,.55],[50,.9],[54,1],[65,1]]},
    {name:'cockpit', kind:'cockpit', graph:'extras', seconds:127/24, ends:[1,.6], clock:'film',
      line:'From the pilot\'s seat, looking out past the toys through the windows at the stars: a ghost glow gathers on the toys, the T. rex flickers, a ghost hand reaches for the launch throttle, grips it, and yanks it down; its lamps run and the launch lamp fires.',
      keys:[
        {u:0, eye:[.06,.45,1.94], look:[-.2,.16], lens:1.75, roll:0, aperture:0, near:.003, exposure:1, sun:'film', world:1},
        {u:1, eye:[.058,.448,1.945], look:[-.22,.14], lens:1.7, roll:0, aperture:0, near:.003, exposure:1, sun:'film', world:1}],
      // The canopy for this shot: clean glass, and optionally the blackened
      // members inside a box hidden (extras-place.wgsl).
      canopy:{clean:true},
      // A small warm lamp above the console (surface.wgsl), hull position and power.
      lamp:{at:[.0,.47,1.99],power:20},
      // Instruments and cabin lamps at twice the film's power: a lit panel.
      bus:2,
      // The launch throttle (parts.js throttles): one name swaps the design.
      throttle:'quadrant',
      // The end scene's sky and the baseline's planet, turned to a heading:
      // at 2.07 rad the planet's centre lies dead ahead, so its limb runs as
      // a bright horizon across the lower windscreen with the stars above. `time`: the film
      // second the sky is drawn at (its reveal is complete from 15.8 s).
      sky:{stars:'starlight-rich',planet:'moonlit-clean',heading:2.07,time:16},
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
    {name:'blocking', title:'Cockpit blocking: clay, every camera on today\'s cabin and the two reshaped canopies',
      line:'Clay (channel 1), 480 wide, frame 30. Over the shoulder from the left (L, behind the starboard seat) and the right (R, behind the port seat), at two heights and two distances, two lenses, and the two framings closest to the references. Under each tile: the fraction of the frame that sees sky through the glass (cabin-view.cjs). Canopy rake from vertical: today 54 degrees, modest 38, bold 22 (cabin.js).',
      blocking:{shot:'cockpit',frame:30,size:'480x208',channel:1,cabins:['film','modest','bold'],
        lens:{aperture:0,near:.003,exposure:1,sun:'film',world:1},
        cameras:[
      {name:'L-low-near-0.75',eye:[0.025,0.48,1.84],target:[0.0075,0.47,2.1],lens:0.75},
      {name:'L-low-near-1.0',eye:[0.025,0.48,1.84],target:[0.0075,0.47,2.1],lens:1.0},
      {name:'L-low-far-0.75',eye:[0.025,0.48,1.78],target:[0.0075,0.47,2.1],lens:0.75},
      {name:'L-low-far-1.0',eye:[0.025,0.48,1.78],target:[0.0075,0.47,2.1],lens:1.0},
      {name:'L-high-near-0.75',eye:[0.025,0.52,1.84],target:[0.0075,0.45,2.1],lens:0.75},
      {name:'L-high-near-1.0',eye:[0.025,0.52,1.84],target:[0.0075,0.45,2.1],lens:1.0},
      {name:'L-high-far-0.75',eye:[0.025,0.52,1.78],target:[0.0075,0.45,2.1],lens:0.75},
      {name:'L-high-far-1.0',eye:[0.025,0.52,1.78],target:[0.0075,0.45,2.1],lens:1.0},
      {name:'R-low-near-0.75',eye:[-0.025,0.48,1.84],target:[-0.0075,0.47,2.1],lens:0.75},
      {name:'R-low-near-1.0',eye:[-0.025,0.48,1.84],target:[-0.0075,0.47,2.1],lens:1.0},
      {name:'R-low-far-0.75',eye:[-0.025,0.48,1.78],target:[-0.0075,0.47,2.1],lens:0.75},
      {name:'R-low-far-1.0',eye:[-0.025,0.48,1.78],target:[-0.0075,0.47,2.1],lens:1.0},
      {name:'R-high-near-0.75',eye:[-0.025,0.52,1.84],target:[-0.0075,0.45,2.1],lens:0.75},
      {name:'R-high-near-1.0',eye:[-0.025,0.52,1.84],target:[-0.0075,0.45,2.1],lens:1.0},
      {name:'R-high-far-0.75',eye:[-0.025,0.52,1.78],target:[-0.0075,0.45,2.1],lens:0.75},
      {name:'R-high-far-1.0',eye:[-0.025,0.52,1.78],target:[-0.0075,0.45,2.1],lens:1.0},
      {name:'ref1',eye:[.02,.48,1.84],target:[.02,.47,2.1],lens:.75},
      {name:'ref2',eye:[-.035,.53,1.80],target:[.03,.43,2.08],lens:.8}]}},
    {name:'sign', title:'Sign: round 2 paint with the light widened, and the relief on top of it',
      line:'Left: round 2\'s paints with the skirt only (0.15 of the core under a cos^0.5 cone, out to 0.30). Right: the same, plus relief: the lettering and rings slightly raised with a bevel that catches the lamp and a thin shadow below each stroke, the disc a shallow dome, bare steel only at the rim and fasteners. Lamp steady, frame 60.',
      stills:[{caption:'round 2 paint, light widened',shot:'sign',frame:60,patch:{light:{dark:.16,boost:2.4,spot:3,skirt:.15,skirtSpot:.5,finishes:false}}},
        {caption:'with relief',shot:'sign',frame:60}]},
    {name:'framing', title:'Cockpit: over the shoulder, after the two references',
      line:'Behind and beside the port seat (the seat back in the lower right), console in the middle, the windscreen beyond with the planet\'s limb ahead (heading 2.07) and the end scene\'s stars (drawn at 16 s). Instruments at twice the film\'s power and a small warm lamp over the pedestal. Positions found with cabin-view.cjs. Frame 30.',
      stills:[{caption:'reference 1',image:'out/serenity-studies/inserts-round3/reference/cockpit-ref-1.jpg'},
        {caption:'reference 2',image:'out/serenity-studies/inserts-round3/reference/cockpit-ref-2.jpg'},
        {caption:'like reference 1: wide, level, window across the top',shot:'cockpit',frame:30,camera:{eye:[.02,.48,1.84],target:[.02,.47,2.1],lens:0.75,aperture:0,near:.003,exposure:1,sun:'film',world:1}},
        {caption:'like reference 2: higher, down along the console to the window',shot:'cockpit',frame:30,camera:{eye:[-.035,.53,1.80],target:[.03,.43,2.08],lens:0.8,aperture:0,near:.003,exposure:1,sun:'film',world:1}},
        {caption:'own: further back, level, the start of a slow push',shot:'cockpit',frame:30,camera:{eye:[0,.5,1.78],target:[0,.455,2.1],lens:0.9,aperture:0,near:.003,exposure:1,sun:'film',world:1}}]},
    {name:'silhouette', title:'The yank against the window: the four best framings at the start and the end of the pull',
      line:'Beauty at 480 wide, frames 120 (the held grip, just before the yank) and 124 (the lever on its stop), today\'s cabin, the quadrant throttle where it stands now.',
      stills:['Cockpit-A','Cockpit-B','Cockpit-C','Cockpit-D'].flatMap(c=>[120,124].map(f=>({caption:c+', frame '+f,shot:'cockpit',frame:f,size:'480x208',camera:{cam:c,...{aperture:0,near:.003,exposure:1,sun:'film',world:1}}})))},
    {name:'beauty', title:'Cockpit: the top three framings in full',
      line:'Today\'s cabin, the end scene\'s sky at 16 s with the planet ahead, the lit console and the warm lamp over the pedestal; frame 100 (the hand on the throttle).',
      stills:['Cockpit-A','Cockpit-B','Cockpit-C'].map(c=>({caption:c,shot:'cockpit',frame:100,camera:{cam:c,...{aperture:0,near:.003,exposure:1,sun:'film',world:1}}}))},
    {name:'nose', title:'What the reshaped canopy does to the outside',
      line:'The Canopy, Bridge and Head close-up cameras, each on today\'s cabin, the modest reshape and the bold one (frame 0 of the cockpit shot, so the sky is the end scene\'s).',
      stills:['Canopy','Bridge','Head'].flatMap(v=>['film','modest','bold'].map(cabin=>({caption:v+', '+cabin,shot:'cockpit',frame:0,patch:{cabin},camera:{view:v}})))},
  ]
}
