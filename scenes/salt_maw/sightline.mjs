// Protect a small reserve around the traveller's face while moving
// a lens relative to the rig. All distances in the image use its height.
import {tables} from './tables.mjs'
import {witness} from './camera_runs.mjs'
import {writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const sub=(p,q)=>p.map((x,i)=>x-q[i])
const add=(p,q)=>p.map((x,i)=>x+q[i])
const mul=(p,q)=>p.map(x=>x*q)
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a]
const unit=p=>mul(p,1/Math.hypot(...p))
const range=n=>Array.from({length:n},(_,i)=>i)
const obstacles=[12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,47]
function rig(points,t){
    const at=i=>points[(209162+i)*8]
    const part=k=>range(81).map(i=>range(3).map(j=>points[8*(209162+k*81+i)+j]))
    assert(at(0)!==0)
    const head=[...part(34),...part(35),...part(36)]
    const centre=range(3).map(j=>{
        const v=head.map(p=>p[j])
        return .5*(Math.min(...v)+Math.max(...v))
    })
    const lines=obstacles.map(part)
    const delta=witness.skiff_mps*(t-4)
    const shift=[witness.skiff_x+Math.cos(witness.skiff_heading)*delta,0,
                 witness.skiff_z+Math.sin(witness.skiff_heading)*delta]
    // Each tube repeats its seam. Average exactly one turn at its end.
    const end=(k,j)=>range(3).map(a=>part(k).slice(9*j,9*j+8).reduce((s,p)=>s+p[a]/8,0))
    const z=unit(sub(end(46,8),end(46,0)))
    const mast=sub(end(12,8),end(12,0))
    const strut=sub(end(31,8),end(31,0))
    const raw=sub(mul(add(mast,mul(z,.104)),.586),mul(sub(strut,mul(z,.047)),3.991))
    const y=unit(cross(z,raw))
    const x=cross(y,z)
    const boom=sub(end(14,8),end(14,0))
    const want=add(add(mul(x,-2.371),mul(y,1.059)),mul(z,-.617))
    assert(Math.hypot(...sub(boom,mul(want,witness.reef)))<.0001)
    return {t,head,centre,lines,shift,boom:want}
}
function reefed(rig,reef){
    // Predict movement of cable centrelines. The cable section can
    // also rotate by up to its full diameter. Remeasure in the film.
    const delta=mul(rig.boom,reef-witness.reef)
    const lines=rig.lines.map((pts,i)=>pts.map((p,j)=>{
        const x=(j%9)/8,y=Math.floor(j/9)/8
        const k=obstacles[i]
        switch(k){
          case 13:case 23:case 26:return add(p,mul(delta,1-y))
          case 14:return add(p,mul(delta,y))
          case 15:case 16:case 17:case 18:{
             const u=(x+(k-15)%2)/2,v=(y+Math.floor((k-15)/2))/2
             return add(p,mul(delta,u*(1-v)))
          }
          default:return p
        }
    }))
    return {...rig,lines}
}
function nearest(x,y,u,v){
    const a=u-x,b=v-y
    const t=Math.max(0,Math.min(1,-(a*x+b*y)/Math.max(1.e-15,a*a+b*b)))
    return (x+t*a)**2+(y+t*b)**2
}
function side(a,b,c){
    const p=a[0]*b[1]-a[1]*b[0],q=b[0]*c[1]-b[1]*c[0],r=c[0]*a[1]-c[1]*a[0]
    if(Math.abs(p+q+r)>1.e-12&&((p>=0&&q>=0&&r>=0)||(p<=0&&q<=0&&r<=0)))return 0
    return Math.min(nearest(a[0],a[1],b[0],b[1]),nearest(b[0],b[1],c[0],c[1]),nearest(c[0],c[1],a[0],a[1]))
}
function envelope(rig,yaw,pitch,focal=51.7/24,height=2.19){
    const ca=Math.cos(yaw),sa=Math.sin(yaw),cb=Math.cos(pitch),sb=Math.sin(pitch)
    const w=[ca,0,-sa],u=[-sa*sb,cb,-ca*sb],v=[sa*cb,sb,ca*cb]
    const centre=rig.centre
    const view=p=>{
        const a=p[0]-centre[0],b=p[1]-centre[1],c=p[2]-centre[2]
        const s=focal/(height*focal-(v[0]*a+v[1]*b+v[2]*c))
        return [s*(w[0]*a+w[2]*c),s*(u[0]*a+u[1]*b+u[2]*c)]
    }
    const head=rig.head.map(view)
    const radius=Math.sqrt(Math.max(...head.map(([x,y])=>x*x+y*y)))
    let d=10,hit=-1
    for(const [id,part] of rig.lines.entries()){
        if(d===0)break
        const pts=part.map(view)
        const l=Math.sqrt(d)
        if(pts.every(p=>p[0]>l)||pts.every(p=>p[0]<-l)||pts.every(p=>p[1]>l)||pts.every(p=>p[1]<-l))continue
        for(let k=0;k<72;k++){
            if(k%9===8)continue
            const low=side(pts[k],pts[k+1],pts[k+9])
            const high=side(pts[k+10],pts[k+1],pts[k+9])
            if(Math.min(low,high)<d){d=Math.min(low,high);hit=obstacles[id]}
        }
    }
    const field=head.map(q=>q[1])
    return {radius,height:Math.max(...field)-Math.min(...field),hit,margin:Math.sqrt(d)-radius}
}
const {read}=tables('portproof')
const frames=[.84,1.623].map(t=>rig(read('Fold '+t,'Shell'),t))
const target=frames.map(({t,centre,shift})=>[t,sub(centre,shift)])
console.log('Target',target)
const sweep=process.argv[2]==='sweep'
const candidates=[]
for(const reef of sweep?[.438,.49,.534,.592,.632,.718,.817,1.097]:[witness.reef]){
 const poses=frames.map(p=>reefed(p,reef))
 for(let a=-36;a<=38;a+=2){
  for(let b=sweep?-3:-10;b<=(sweep?10:19);b++){
    const yaw=a*.03,pitch=b*.04
    const trials=poses.map(rig=>envelope(rig,yaw,pitch))
    const margin=Math.min(...trials.map(m=>m.margin))
    candidates.push({yaw,pitch,margin,trials,reef})
  }
 }
}
const reference=frames.map(r=>envelope(r,.428,.056,51.7/24,2.85))
console.log('Reference',reference)
candidates.sort((a,b)=>b.margin-a.margin)
const good=candidates.filter(c=>c.margin>=.02)
console.log('Clear',good.length,'of',candidates.length)
for(const [a,b] of [[-1.1,-.61],[-.61,-.21],[-.21,.21],[.21,.61],[.61,1.17]]){
  const j=candidates.find(c=>a<c.yaw&&c.yaw<=b&&c.pitch>=-.16)
  console.log(j.reef,j.yaw,j.pitch,j.margin,j.trials.map(m=>[m.hit,m.height]))
}
writeFileSync(resolve(root,sweep?'checks/reefs.json':'checks/sightline.json'),JSON.stringify({target,reference,candidates}))
