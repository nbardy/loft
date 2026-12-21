// The engine study's added parts, as one mesh fitting (the same call shape as ../../orbital_burn/collar.js), in rest
// coordinates; bake.cjs warps the whole mesh, these parts included, by the shape afterwards.
//   ports (round 2): the outside copper feed pipes over the coupling ring, in the inserts study's style
//     (inserts/parts.js sightGlasses: brass collars with a rolled lip and a steel clamp band at each end of a sight
//     glass). The sight glass itself is left open here: the glass material is reserved for the bulb and windscreen
//     draws of the baked mesh, so the span shows the embers inside between its two collars.
//   tubes, ring (round 1, history): feed tubes inside the bulb.
'use strict'
const S=require('./shape.js')
const REST=S.byName(S.SHAPES,'today','shape')
const tipGlow=[235,120,35,0,3] // markerLight: constant warm emission (paint^2.2 x 2.6)
const brass=[177,140,93,119]
const sub=(a,b)=>a.map((x,i)=>x-b[i]), add=(a,b)=>a.map((x,i)=>x+b[i]), mul=(a,k)=>a.map(x=>x*k)
const unit=a=>mul(a,1/Math.hypot(...a))
// The clear wall is traced analytically in pipe-embers.wgsl. Turn sleeves,
// gaskets and rolled trim about exactly the axis that carries the embers.
function cartridges(pg,{grid,pipe,copper,steel,gold,carbon}) {
  const [[a,b]]=pg.spans
  const nickel=[164,166,158,152], bronze=[164,91,42,154]
  for(const {az,run,entry} of pg.pipes) {
    const d=unit(sub(run[4],run[0])), y=[-Math.sin(az),Math.cos(az),0]
    const x=[-d[2]*y[1],d[2]*y[0],d[0]*y[1]-d[1]*y[0]]
    const at=t=>add(run[0],mul(d,(1-t)/d[2]))
    function turn(t,sign,profile,material,n=24) {
      grid(n,profile.length-1,(u,v)=>{
        const [h,r]=profile[Math.round(v*(profile.length-1))]
        const p=add(at(t),mul(d,sign*h)), th=u*2*Math.PI*sign
        return add(p,add(mul(x,r*Math.cos(th)),mul(y,r*Math.sin(th))))
      },material,true)
    }
    for(const [t,s] of [[a,-1],[b,1]]) {
      turn(t,s,[[-.002,.012],[-.002,.021],[-.001,.024],[.001,.026],[.010,.026],[.012,.024],[.012,.019]],steel)
      turn(t,s,[[.002,.0256],[.003,.027],[.006,.027],[.007,.0256]],bronze)
      turn(t,s,[[.011,.019],[.012,.022],[.019,.022],[.020,.018]],nickel,8)
      turn(t,s,[[-.003,.020],[-.003,.022],[-.001,.022]],carbon)
    }
    const mid=(a+b)/2
    turn(mid,1,[[-.005,.021],[-.004,.024],[.004,.024],[.005,.021]],steel)
    turn(mid,1,[[-.0018,.023],[-.001,.025],[.001,.025],[.0018,.023]],gold)
    pipe([at(.985),at(a-.012)],.019,copper,y,20)
    pipe([at(b+.012),at(1.151),run[4],...run.slice(5),...entry.slice(1)],.019,copper,y,20)
    pipe(entry.slice(1),.026,bronze,y,12)
  }
}
module.exports=(tube,shape=REST)=>function engineFitting(h) {
  if(shape.cartridge)return cartridges(S.pipeGeometry(shape,tube),h)
  const {pipe,lathe,band,steel,gold,copper}=h
  if(tube.kind==='ports') {
    const pg=S.pipeGeometry(REST,tube), r=pg.radius, [t0,t1]=pg.rest.t
    for(const p of pg.pipes) {
      const [cx,cy]=p.run[0]
      // Copper between the sight glasses, from the body drum's aft lip to the ring.
      const cuts=[.99,...pg.spans.flat(),t1]
      for(let k=0;k<cuts.length;k+=2)lathe(cx,cy,[[-cuts[k],r],[-cuts[k+1],r]],copper,20)
      lathe(cx,cy,[[-.985,r*1.5],[-.985,r*1.0],[-.995,r*1.0],[-.995,r*1.5]],steel,20)
      for(const [za,zb] of pg.spans)for(const [e,s] of [[-za,1],[-zb,-1]]) {
        lathe(cx,cy,[[e-s*.0005,r*.95],[e-s*.0005,r*1.22],[e+s*.004,r*1.22],[e+s*.005,r*1.12],[e+s*.006,r*1.04]],brass,20)
        band(cx,cy,e+s*.0085,r*1.06,.0025,steel,20)
      }
      // Into the ring: an elbow down to the band, a gold flange where it enters.
      pipe(p.entry,r,copper,[0,0,1],12)
      const m=p.entry.at(-1), d=unit(sub(m,p.entry.at(-2)))
      pipe([sub(m,mul(d,.006)),add(m,mul(d,.004))],r*1.45,gold,[0,0,1],12)
    }
    return
  }
  const fg=S.feedGeometry(REST,tube)
  for(const c of fg.chains) {
    const ref=c.closed?[0,0,1]:[1,0,0], sl=c.r<.008?6:10
    if(c.glass) {
      const [i,j]=c.glass, a=c.points[i], b=c.points[j], d=unit(sub(b,a))
      pipe(c.points.slice(0,i+1),c.r,copper,ref,sl)
      pipe(c.points.slice(j),c.r,copper,ref,sl)
      for(const p of [a,b])pipe([sub(p,mul(d,.006)),add(p,mul(d,.006))],c.r*1.4,gold,ref,sl)
    } else pipe(c.points,c.r,copper,ref,sl)
    if(c.tip) {
      const m=c.points.at(-1), d=unit(sub(m,c.points.at(-2)))
      pipe([sub(m,mul(d,.012)),add(m,mul(d,.002))],c.r*1.3,tipGlow,ref,c.r<.008?6:10)
    }
  }
}
