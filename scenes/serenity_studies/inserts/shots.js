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
  film:'out/serenity-cinema/Serenity-Cinema-48.mp4', cut, fps:24, size:'1200x520',
  // Story time for the simulation inside every insert: the cut point.
  time:cut,
  shots:[
    {name:'hinge', kind:'metal', seconds:2, ends:[1,1],
      line:'Mid close-up of a hinge pin, its service lamp and the copper lines: a sideways drift with a slight push.',
      keys:[{u:0,view:'Hinge',move:[.045,.01,-.01],look:[.02,0]},{u:1,view:'Hinge',move:[-.045,-.01,.06],look:[-.02,0]}]},
    {name:'studs', kind:'metal', seconds:2, ends:[1,1],
      line:'Extreme close-up along a row of domed studs on scored steel: a track along the row; highlights slide over the domes.',
      keys:[{u:0,view:'Studs',move:[.09,.01,0],look:[.12,0]},{u:1,view:'Studs',move:[-.09,-.01,.05],look:[-.12,0]}]},
    {name:'sign', kind:'sign', seconds:2.75, ends:[.6,.3],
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
    {name:'cockpit', kind:'cockpit', seconds:3.75, ends:[.7,.25],
      line:'From the chairs, back along the cabin and in on the toys on the glareshield; a ghost hand pushes the throttle forward.',
      keys:[
        {u:0,   eye:[0,.452,1.93], target:[0,.43,1.74], lens:.9, roll:0, aperture:.016, near:.0025, exposure:1.24},
        // Swing out to the right of the lever before passing it.
        {u:.2,  eye:[.04,.444,1.965], target:[.02,.428,1.76], lens:1, roll:-.005, aperture:.016, near:.0022, exposure:1.22},
        {u:.45, eye:[.05,.424,2.035], target:[.02,.42,1.85], lens:1.2, roll:-.01, aperture:.016, near:.0018, exposure:1.2},
        {u:1,   eye:[.046,.41,2.07], target:[.026,.417,1.99], lens:1.1, roll:-.02, aperture:.01, near:.0015, exposure:1.2}],
      // The throttle lever this study adds: pivot (hull), length, and its
      // angle in radians (forward, toward the nose, is positive).
      lever:{pivot:[.02,.41,1.993], length:.024, back:-.4, forward:.6},
      // The hand, in hull units: its length, the grip it lands on, and the
      // timeline in shot seconds. See hand() in inserts.cjs.
      hand:{size:.025, appear:[1.75,2.3], land:2.7, push:[2.7,2.98], settle:3.3, fade:[3.35,3.75]}}
  ]
}
