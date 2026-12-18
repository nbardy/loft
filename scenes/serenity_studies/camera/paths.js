// The camera paths of the study, as named data: one entry per path, one line
// saying what it does. `kind` picks the handler in studies.cjs:
//   film    the film's camera (fitted-lens.js), unchanged
//   retime  the film's camera on a new clock tau(t): the same places in the
//           same order, at new times. tau(t) = t outside `span`
//   side    a new path from keyframes, blended into the film's camera
//
// Retime knobs. The clock is solved so the picture moves at a planned rate:
// with m(tau) the film's peak motion (px per 48 fps frame at 2400 wide, see
// motion.js) the new clock obeys dtau/dt = g(t)/m(tau), where g eases from
// the film's own rate at both ends of `span` to a flat top. `ease` is the
// fraction of the span spent in each ease (smootherstep). Exactly one of
// `span` ends may be null; it is then solved so the flat top equals `cap`.
//
// Side knobs. `keys` are [t, eye, target, vertical field in degrees, roll],
// or [t, 'film'] for the film's camera at t; the path is a C1 cubic through
// them that starts at rest and runs on straight after the last key. `join` = [a, b]: from a to b the camera
// blends into the film's with a smootherstep weight (position, aim, roll and
// lens), so from b on it is the film's camera exactly. `leave` = [a, b], if
// given, blends out of the film into the keys at the start.
// Hull frame: +z is forward, the nozzle lip is at z=-2.252, the glass bulb
// runs from r=.433 at z=-1.354 to r=.143 at z=-2.127, the cage of eight arms
// reaches r=.6, and nothing of the ship stands beyond r=.62 aft of z=-1.3.
'use strict'
const C=[0,0,-1.75] // middle of the glass bulb
const paths=[
  {kind:'film',name:'original',line:'The film\'s camera: on the axis in the throat, out of the nozzle at 4 s, pulled back fast to the reveal.'},
  {kind:'retime',name:'gentle',span:[2.75,7.25],ease:.45,
    line:'The same move over the same span, eased so the motion rises and falls slowly to a flat top.'},
  {kind:'retime',name:'long',span:[3,8.1],ease:.3,
    line:'A slower, longer pullback that runs on to 8.1 s, taking the time from the arc after it.'},
  {kind:'retime',name:'capped',span:[null,7.5],ease:.2,cap:16,
    line:'Starts the move early so the picture never moves more than 16 px per frame (48 fps, 2400 wide).'},
  {kind:'side',name:'round',leave:[1.4,2.2],join:[6.4,8.1],
    keys:[[1.8,[0,0,-2.19],C,66,.05],[3.2,[0,0,-2.262],C,64,.05],[4.2,[-.02,.01,-2.36],C,62,.03],
          [5,[-.25,.11,-2.55],C,54,-.02],[5.8,[-.7,.3,-2.66],C,46,-.08],[6.4,[-.88,.38,-2.72],C,44,-.1],[8,'film']],
    line:'Backs slowly out of the nozzle early and drifts round to a three-quarter view through the glass, then pulls out to the reveal.'},
  {kind:'side',name:'beside',join:[6.2,7.8],
    keys:[[0,[-.8,.03,-1.98],[0,0,-1.84],38,0],[3,[-.8,.07,-2.24],[0,0,-1.9],38,.02],
          [5,[-.98,.25,-2.72],[0,0,-1.95],40,-.04],[7.4,'film']],
    line:'Starts beside the glass between two arms, drifts aft along the bulb towards the nozzle, then lifts away to the reveal.'},
  {kind:'side',name:'low',join:[6.2,7.8],
    keys:[[0,[-.7,-.38,-2.18],[0,0,-1.82],40,.15],[3,[-.75,-.46,-2.45],[0,0,-1.84],40,.1],
          [5.2,[-1.2,-.7,-3.1],[0,0,-1.7],38,.04],[7.4,'film']],
    line:'Low on the port side looking up into the bulb, sinking aft and away so the ship opens up above the glowing glass.'},
  {kind:'side',name:'orbit',join:[6.2,7.8],
    keys:[[0,[.62,.68,-2.55],[0,0,-1.85],40,.1],[2.7,[-.05,.92,-2.6],[0,0,-1.85],40,0],
          [5.4,[-.85,.45,-2.62],[0,0,-1.85],40,-.1],[7.4,'film']],
    line:'A steady 19 degree per second orbit three-quarters behind the bulb, starboard over the top to port: parallax shows depth.'},
  {kind:'side',name:'close',join:[5.8,7.8],
    keys:[[0,[-.95,.1,-1.88],[0,0,-1.68],30,0],[2.5,[-.94,0,-1.95],[0,0,-1.69],30,0],[5,[-.93,-.1,-2.02],[0,0,-1.7],30,0],
          [5.8,[-1.05,-.08,-2.2],[0,0,-1.72],32,0],[7.6,'film']],
    line:'Round 3: beside moved to the widest gap between two arms (straight to port), .95 from the axis with a 30 degree lens, looking a little forward along the bulb, sliding .2 across the gap.'},
]
const KINDS=['film','retime','side']
const vec=v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite)
function validate(p) {
  if(!KINDS.includes(p.kind))throw Error(`${p.name}: unknown kind ${p.kind}`)
  if(!/^[a-z0-9-]+$/.test(p.name)||!p.line)throw Error('Each path needs a slug name and one line')
  if(p.kind==='retime') {
    const [a,b]=p.span
    if((a===null)+(b===null)!==(p.cap===undefined?0:1))throw Error(`${p.name}: give a cap exactly when one span end is null`)
    if(a!==null&&b!==null&&!(a>=0&&b>a&&b<=8.2))throw Error(`${p.name}: span must lie in 0..8.2 s`)
    if(!(p.ease>0&&p.ease<=.5))throw Error(`${p.name}: ease is a fraction of the span, up to .5`)
  }
  if(p.kind==='side') {
    if(!(p.join[0]<p.join[1]&&p.join[1]<=8.2))throw Error(`${p.name}: join must end by 8.2 s, before the launch build-up`)
    if(p.leave&&!(p.leave[0]<p.leave[1]&&p.leave[1]<=p.join[0]))throw Error(`${p.name}: leave must end before join`)
    for(const k of p.keys)if(!(k.length===2&&k[1]==='film')&&!(k.length===5&&Number.isFinite(k[0])&&vec(k[1])&&vec(k[2])&&k[3]>10&&k[3]<100))throw Error(`${p.name}: bad key ${k}`)
    for(let i=1;i<p.keys.length;i++)if(!(p.keys[i][0]>p.keys[i-1][0]))throw Error(`${p.name}: keys out of order`)
  }
  return p
}
module.exports={paths,validate,C}
