// Round 2: what is seen through the glass from `beside` and `orbit`. Each
// variant is a path from paths.js, a swarm timing from ../embers/variants.js
// and named settings. Every setting defaults to the film (FILM below).
//   gas     density and glow of the gas seen through the glass (1 = film)
//   local   0..1: keep the gas only near the swarm's light clusters
//   haze    the soft glow drawn around each of the swarm's 16 light clusters
//   size    ember size factor (ember settings apply only once the lens is
//           outside the throat, so the axial opening keeps the film's embers)
//   gain    ember brightness factor
//   cue     depth cue exponent: size and brightness go as (d0/d)^cue, with
//           d0 the depth of the bulb's middle (0 = none)
//   strike  brightness of the marks where embers hit the glass; above 1 it
//           also hides marks on the far side of the bulb
//   arms    [opening, release start, release end]: the folding arms held at
//           this opening (0 closed .. 1, the swarm's hinge units), blending back
//           to the swarm's own opening over the release (film seconds); null = film
//   station [middle, half range] of where flies circulate along the bulb
//           (+z down the engine); null = the film's [1.743, .25]
// Gas settings reach only the eye's view of the glass, never the light the
// gas throws on the hull. Embers and strikes are drawn by motes.wgsl, the
// station by swarm.wgsl (this changes the swarm itself).
'use strict'
const FILM=Object.freeze({gas:1,local:0,haze:1,size:1,gain:1,cue:0,strike:1,station:null,arms:null})
const set=over=>Object.freeze({...FILM,...over})
const S={
  clearSmall:set({gas:.4}),
  clearBold:set({gas:.15,local:1,haze:.5}),
  embers:set({size:1.6,gain:2.2,cue:1,strike:3}),
  fill:set({station:[1.74,.34]}),
}
S.best=set({...S.clearBold,...{size:S.embers.size,gain:S.embers.gain,cue:S.embers.cue,strike:S.embers.strike},station:S.fill.station})
const variants=[
  {name:'beside',path:'beside',timing:'slow-small-even',settings:FILM,reference:['camera','beside'],line:'Round 1 beside, copied in.'},
  {name:'orbit',path:'orbit',timing:'slow-small-even',settings:FILM,reference:['camera','orbit'],line:'Round 1 orbit, copied in.'},
  {name:'clear-small',path:'beside',timing:'slow-small-even',settings:S.clearSmall,line:'beside, gas through the glass at 40%: the same fire, thinner.'},
  {name:'clear-bold',path:'beside',timing:'slow-small-even',settings:S.clearBold,line:'beside, gas at 15% and only around the burning clusters, their haze halved: clear glass between embers.'},
  {name:'embers',path:'orbit',timing:'slow-small-even',settings:S.embers,line:'orbit, embers 1.6x larger and 2.2x brighter with a depth cue, near-side strikes 3x.'},
  {name:'fill',path:'beside',timing:'slow-small-even',settings:S.fill,line:'beside, flies circulate from z -1.40 to -2.08 instead of -1.49 to -1.99: the whole bulb holds embers.'},
  {name:'best',path:'beside',timing:'slow-small-even',settings:S.best,line:'beside with clear glass, readable embers and the filled bulb.'},
  {name:'best-film',path:'beside',timing:'even',settings:S.best,line:'The same on the film\'s timing with the even spread: more happens before 3 s.'},
]
// Stills only: the best settings on orbit, and the axial view (the film's
// path at 2 and 3.9 s) for every setting that changes the glass or the swarm.
const stillsOnly=[{name:'best-orbit',path:'orbit',timing:'slow-small-even',settings:S.best,line:'orbit with the best settings (stills).'},
  {name:'no-gas',path:'beside',timing:'slow-small-even',settings:set({gas:0}),line:'Diagnosis: beside with no gas behind the glass at all (stills).'}]
const axial=[['film',FILM],['clear-small',S.clearSmall],['clear-bold',S.clearBold],['embers',S.embers],['fill',S.fill],['best',S.best]]
function validate(s,name) {
  for(const k of Object.keys(FILM))if(!(k in s))throw Error(`${name}: missing ${k}`)
  for(const k of Object.keys(s))if(!(k in FILM))throw Error(`${name}: unknown setting ${k}`)
  if(!(s.gas>=0&&s.haze>=0&&s.local>=0&&s.local<=1&&s.size>0&&s.gain>0&&s.cue>=0&&s.strike>0))throw Error(`${name}: setting out of range`)
  if(s.arms!==null&&!(s.arms[0]>=0&&s.arms[0]<=1&&s.arms[2]>s.arms[1]))throw Error(`${name}: arms is [opening 0..1, release start, release end]`)
  if(s.station!==null&&!(s.station[1]>0&&s.station[0]-s.station[1]>=1.354&&s.station[0]+s.station[1]<=2.2))
    throw Error(`${name}: station must stay inside the bulb, 1.354 to 2.2`)
  return s
}
const drives=[['slow-small-even',FILM],['slow-small-even',S.fill],['even',FILM],['even',S.fill]]
module.exports={FILM,S,variants,stillsOnly,axial,drives,validate}
