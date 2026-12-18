// Round 3: `beside` opened and closer, as a self-contained shot of about 5 s
// that also works as an opening. Settings are round 2's (see round2.js), plus
// `arms`: [opening, release start, release end]. The opening is the swarm's
// hinge units (0 closed, 1 fully swung: the arms turn by .79 rad at 1). The film
// opens them only later (about .02 at 2 s, .06 at 4 s, .74 at 10 s).
'use strict'
const {FILM,S:R2,validate}=require('./round2.js')
const set=over=>Object.freeze({...FILM,...over})
// The release is after the 5 s shot, so the arms ease back to the swarm's own
// opening before the camera rejoins the film at 7.8 s.
const arms=a=>[a,5.2,7.2]
const S={
  little:set({...R2.best,arms:arms(.2)}),
  half:set({...R2.best,arms:arms(.45)}),
  wide:set({...R2.best,arms:arms(.75)}),
}
const variants=[
  {name:'clear-bold',path:'beside',timing:'slow-small-even',settings:R2.clearBold,reference:['camera-round2','clear-bold'],line:'Round 2 clear-bold, copied in.'},
  {name:'open-little',path:'close',timing:'rim',settings:S.little,line:'Closer, in the widest gap; arms open .2; film timing, rim spread; round 2 best settings.'},
  {name:'open-half',path:'close',timing:'rim',settings:S.half,line:'The same with the arms open .45.'},
  {name:'open-wide',path:'close',timing:'rim',settings:S.wide,line:'The same with the arms open .75, about as open as the film gets at 10 s.'},
  {name:'open-half-slow',path:'close',timing:'slow-small-rim',settings:S.half,line:'Arms .45 on the slow-small timing with the rim spread, for comparison.'},
]
const stillsOnly=[
  {name:'closed',path:'close',timing:'rim',settings:set({...R2.best}),line:'Stills: the new framing with the arms where the film has them (closed).'},
  {name:'half-unfilled',path:'close',timing:'rim',settings:set({...R2.best,station:null,arms:arms(.45)}),line:'Stills: arms .45 on rim without the filled bulb, to see whether fill still helps.'},
]
const drives=[['rim',FILM],['rim',R2.fill],['slow-small-rim',FILM]]
module.exports={FILM,S,variants,stillsOnly,axial:[],drives,validate}
