// The engine study's added parts, as one mesh fitting (the same call shape as ../../orbital_burn/collar.js): the feed
// tubes of a TUBES row and the relief vent of a VENTS row, in rest coordinates. bake.cjs warps the whole mesh,
// these parts included, by the shape afterwards, so they follow the bulb exactly as the swarm's copy does.
'use strict'
const S=require('./shape.js')
const REST=S.byName(S.SHAPES,'today','shape')
const tipGlow=[235,120,35,0,3] // markerLight: constant warm emission (paint^2.2 x 2.6)
const ventGlow=[190,72,22,0,3]
const sub=(a,b)=>a.map((x,i)=>x-b[i]), add=(a,b)=>a.map((x,i)=>x+b[i]), mul=(a,k)=>a.map(x=>x*k)
const unit=a=>mul(a,1/Math.hypot(...a))
module.exports=(tube,vent)=>function engineFitting({pipe,grid,carbon,steel,gold,copper}) {
  const fg=S.feedGeometry(REST,tube)
  for(const c of fg.chains) {
    const ref=c.closed?[0,0,1]:[1,0,0], sl=c.r<.008?6:10
    if(c.glass) {
      // Copper up to the sight glass and after it; the span itself has no wall, held by two collars.
      const [i,j]=c.glass, a=c.points[i], b=c.points[j], d=unit(sub(b,a))
      pipe(c.points.slice(0,i+1),c.r,copper,ref,sl)
      pipe(c.points.slice(j),c.r,copper,ref,sl)
      for(const p of [a,b])pipe([sub(p,mul(d,.006)),add(p,mul(d,.006))],c.r*1.4,gold,ref,sl)
    } else pipe(c.points,c.r,copper,ref,sl)
    if(c.tip) {
      // A glowing collar at the mouth, a little proud of the tube.
      const m=c.points.at(-1), d=unit(sub(m,c.points.at(-2)))
      pipe([sub(m,mul(d,.012)),add(m,mul(d,.002))],c.r*1.3,tipGlow,ref,c.r<.008?6:10)
    }
  }
  const vg=S.ventGeometry(REST,vent)
  if(vg) {
    const {a,b}=vg, n=unit(sub(b,a)), e1=[0,0,1], e2=[n[1]*e1[2]-n[2]*e1[1],n[2]*e1[0]-n[0]*e1[2],n[0]*e1[1]-n[1]*e1[0]]
    const r=vent.r, tau=2*Math.PI
    pipe([a,sub(b,mul(n,.004))],r,steel,e1,12)
    pipe([sub(b,mul(n,.008)),b],r*1.22,gold,e1,12)
    pipe([add(a,mul(n,.018)),add(a,mul(n,.032))],r*1.35,carbon,e1,12)
    // The hot throat seen down the chimney: an annulus just inside the lip.
    const c=sub(b,mul(n,.006))
    grid(12,1,(u,v)=>{const k=r*(.12+.86*v);return add(c,add(mul(e1,k*Math.cos(tau*u)),mul(e2,k*Math.sin(tau*u))))},ventGlow,true)
  }
}
