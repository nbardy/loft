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
    {name:'feed', kind:'feed', graph:'extras', seconds:4, ends:[.15,.1],
      line:'Down the drive collar from the riveted strap to the copper feed line: through its sight glasses the fireflies stream aft into the engine.',
      keys:[{u:0,view:'Rivets',move:[.02,.07,-.14],look:[.02,.16],zoom:1.06},
        {u:.4,view:'Rivets',move:[-.01,-.05,.2],look:[-.02,-.06],zoom:.98},
        {u:.72,eye:[.588,.232,-1.032],target:[.4836,.1454,-1.084],lens:.6,roll:.1,aperture:.08,near:.02,sun:0,world:0},
        {u:1,eye:[.586,.230,-1.036],target:[.4836,.1454,-1.087],lens:.58,roll:.1,aperture:.08,near:.02,sun:0,world:0}],
      // Embers along the whole line (only those inside a sight glass show):
      // count, mean speed in hull units per second (toward the line's `to`
      // end, the engine), clock offset. The move settles on the glass from
      // u .72 (2.9 s), so the stream runs through it for the last second.
      embers:{count:44,speed:.065,start:3}},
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
    {name:'cockpit', kind:'cockpit', graph:'extras', seconds:127/24, ends:[1,.72], clock:'film',
      line:'From the pilot\'s seat, looking out past the toys through the windows at the stars: a ghost glow gathers on the toys, the T. rex flickers, a ghost hand reaches for the launch throttle, grips it, and yanks it down; its lamps run and the launch lamp fires.',
      keys:[
        {u:0,eye:[-.052,.557,1.471],target:[.016,.409,2.018],lens:.849,roll:-.016,aperture:0,near:.003,exposure:1.23,sun:'film',world:1},
        {u:84/126,eye:[.078,.533,1.712],target:[-.006,.442,2.026],lens:.912,roll:.005,aperture:.017,near:.003,exposure:1.23,sun:'film',world:1},
        {u:1,eye:[.05,.519,1.828],target:[-.014,.428,2.031],lens:.901,roll:0,aperture:0,near:.003,exposure:1.23,sun:'film',world:1}],
      // The canopy for this shot: clean glass, and optionally the blackened
      // members inside a box hidden (extras-place.wgsl).
      canopy:{clean:true},
      // Warm overhead cabin dome lamp above the console/throttle (surface.wgsl), hull position and power.
      lamp:{at:[.044,.482,1.984],power:169},
      // Instruments and cabin lamps at twice the film's power: a lit panel.
      bus:2,
      // The launch throttle (parts.js throttles): one name swaps the design.
      throttle:'quadrant',
      // The set's hero throttle is larger (parts.js throttlesAt).
      throttleScale:2.4,
      // The cockpit set (set.js proportions) instead of the ship's cabin.
      set:'wide',
      // One attitude for the whole dolly. At 420 km the tangent dips 20.26°
      // below horizontal. Put it above the grip, with the peninsula beyond
      // the console. Angles in radians, time at the end sky's full reveal.
      sky:{stars:'starlight-v4',planet:'iss-night',heading:.075,pitch:.305,altitudeKm:420,time:16},
      // Hand length; `from` is where the reach starts, in hand lengths from
      // the grip (to the pilot's right, below, behind).
      hand:{size:.056, from:[-.6,-1.2,-1.4]},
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
    {name:'setblock', title:'The cockpit set, in clay: two proportions, eight cameras over each shoulder',
      line:'An interior built for the camera (set.js), not the ship\'s nose: the ship\'s own console and toys copied in, a nearly upright windscreen of panes behind thin struts, walls with pipes and lamp boards, an overhead panel, the pilot\'s seat in the foreground. Wide: windscreen half width 0.22, top 0.68, 12 degrees back. Tall: half width 0.19, top 0.73, 7 degrees back. R: over the right shoulder (seat lower right), L: over the left. Under each tile, the share of the frame that is glass (cabin-view.cjs). Clay (channel 1), frame 30.',
      blocking:{shot:'cockpit',frame:30,size:'480x208',channel:1,
        variants:[{name:'wide',caption:'set: wide',patch:{set:'wide'},cast:'set:wide'},{name:'tall',caption:'set: tall',patch:{set:'tall'},cast:'set:tall'}],
        lens:{aperture:0,near:.003,exposure:1,sun:'film',world:1},
        cameras:[
          {name:'R-a',eye:[0.03, 0.53, 1.72],target:[0, 0.47, 2.1],lens:0.75},
          {name:'R-b',eye:[0.02, 0.51, 1.76],target:[0, 0.47, 2.1],lens:0.85},
          {name:'R-c',eye:[0.04, 0.55, 1.7],target:[0, 0.45, 2.1],lens:0.7},
          {name:'R-d',eye:[0.01, 0.5, 1.74],target:[0, 0.49, 2.1],lens:1.0},
          {name:'L-a',eye:[-0.12, 0.53, 1.72],target:[-0.03, 0.47, 2.1],lens:0.75},
          {name:'L-b',eye:[-0.11, 0.51, 1.76],target:[-0.03, 0.47, 2.1],lens:0.85},
          {name:'L-c',eye:[-0.13, 0.55, 1.7],target:[-0.02, 0.45, 2.1],lens:0.7},
          {name:'L-d',eye:[-0.1, 0.5, 1.74],target:[-0.03, 0.49, 2.1],lens:1.0}]}},
    {name:'refs', title:'The references and the real cabin',
      line:'The owner\'s two references (composition and light only) and round 3\'s best framing inside the ship\'s real cabin (Cockpit-B).',
      stills:[{caption:'reference 1',image:'out/serenity-studies/inserts-round3/reference/cockpit-ref-1.jpg'},
        {caption:'reference 2',image:'out/serenity-studies/inserts-round3/reference/cockpit-ref-2.jpg'},
        {caption:'real cabin, Cockpit-B (round 3)',image:'out/serenity-studies/inserts-round3/decide/realcabin-cockpit-b.webp'}]},
    {name:'sign', title:'Sign: metal, yellow paint and the red circle',
      line:'Earlier: the polished-metal rework (letters went dark) and the gold relief (sign-1). New: each letter a yellow-gold painted face with a polished brass bevel, the paint worn through at the edges and in chips; the rings bare polished brass; the red disc as it was. Lamp steady, frame 60. The base-colour and roughness channels show the three finishes are distinct.',
      stills:[{caption:'earlier: polished metal rework',image:'out/serenity-studies/inserts-round3/decide/sign-metal-rework.webp'},
        {caption:'earlier: gold with relief (sign-1)',image:'out/serenity-studies/inserts-round3/decide/sign-relief-gold.webp'},
        {caption:'new: metal, yellow paint, red circle',shot:'sign',frame:60},
        {caption:'new, base colour channel',shot:'sign',frame:60,patch:{channel:1}},
        {caption:'new, roughness channel',shot:'sign',frame:60,patch:{channel:3}}]}
  ]
}

// Keep the cut on its old set. The watch starts just to starboard of
// the new aisle and comes in over the inboard rail of Wash's console.
// Three keys keep both velocity and acceleration continuous at the grip.
const cockpit=module.exports.shots.find(s=>s.name==='cockpit')
const key=(i,eye,target,lens)=>({...cockpit.keys[i],eye,target,lens})
module.exports.watch={...cockpit,name:'watch',set:'watch',clamped:true,
  keys:[
    key(0,[.079,.488,1.451],[.153,.410,2.065],.852),
    key(1,[.068,.532,1.735],[.001,.438,2.026],.854),
    key(2,[.048,.519,1.831],[-.011,.428,2.031],.877)
  ],
  sky:{...cockpit.sky,planet:'iss-night-sunglint',pitch:.351}}
