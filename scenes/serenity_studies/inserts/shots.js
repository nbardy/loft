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
  out:'inserts-round2',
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
    // The studs shot was rejected; the owner picked Rivets: push in while
    // panning down the plate onto the rivet row, eased at both ends.
    {name:'rivets', kind:'metal', seconds:2.25, ends:[.2,.2],
      // Path traced: the live renderer's reflections are harsher on this plate.
      samples:32,
      line:'The riveted strap on the drive collar: a push in that pans down the scored plate onto the row of domed rivets.',
      keys:[{u:0,view:'Rivets',move:[.02,.07,-.14],look:[.02,.16],zoom:1.06},{u:1,view:'Rivets',move:[-.01,-.05,.2],look:[-.02,-.06],zoom:.98}]},
    {name:'sign', kind:'sign', seconds:2.75, ends:[.6,.3],
      // The shot before fades to black over its last `dip` frames.
      dip:6,
      line:'The name plate in the dark; its lamp strikes, stutters and warms to a steady pool of light. A slow push in.',
      keys:[{u:0,view:'Registry',move:[.05,.01,-.04],look:[.04,0]},{u:1,view:'Registry',move:[-.01,0,.08],look:[0,0]}],
      // Everything but the name lamp is multiplied by `dark`. The lamp's
      // light is `boost` times the original at full strike, narrowed by a
      // cone exponent `spot` about its axis.
      light:{dark:.16,boost:2.4,spot:3},
      // The strike, as [frame at 24 fps, level] breakpoints joined linearly
      // (see strike() in inserts.cjs): two false starts, a catch, a dim
      // warm-up and steady light. Colour runs from sodium orange at low
      // level to the lamp's own warm white at full; the warm-up shimmers 4%.
      strike:[[0,0],[9,0],[10,.9],[11,.15],[12,0],[18,0],[19,.6],[20,0],[21,.35],[22,0],
        [27,0],[28,1],[29,.2],[30,.15],[44,.55],[50,.9],[54,1],[65,1]]},
    {name:'cockpit', kind:'cockpit', seconds:127/24, ends:[1,.6], clock:'film',
      line:'From the pilot\'s seat, looking out past the toys through the windows: a ghost glow gathers on the toys, the T. rex flickers, a ghost hand reaches for the stick, grips it, and yanks it down.',
      keys:[
        {u:0, eye:[.055,.485,1.80], target:[.05,.39,2.06], lens:1.05, roll:0, aperture:.006, near:.0015, exposure:1.2, sun:'film', world:1},
        {u:1, eye:[.051,.48,1.825], target:[.046,.386,2.05], lens:.96, roll:0, aperture:.006, near:.0015, exposure:1.2, sun:'film', world:1}],
      // The study's own throttle (none exists in the baked mesh), at the
      // seated pilot's right hand on the pedestal: pivot in hull units, length, angles in
      // radians (0 upright, negative aft: toward the viewer and down).
      lever:{pivot:[0,.41,1.905], length:.032, rest:.15, wind:.28, pulled:-.85},
      // Hand length; `from` is where the reach starts, in hand lengths from
      // the grip (to the pilot's right, below, behind).
      hand:{size:.027, from:[-.6,-1.2,-1.4]},
      // Beats in frames (24 fps) from the start of the shot:
      //   glow     rises [0..1], holds, falls [2..3]
      //   flicker  the T. rex lights on these frames
      //   reach    the hand fades in below the frame and eases onto the grip
      //   grip     the fingers close; then a held beat to wind
      //   wind     anticipation: the lever eased forward, grip tightening
      //   yank     the pull, accelerating into the stop at its last frame
      // The shot ends two frames after the stop (frame 126).
      beats:{glow:[16,40,66,80], flicker:{44:1,45:.5,47:1,48:.25}, reach:[56,80], grip:[80,88], wind:[104,114], yank:[120,124]}}
  ]
}
