// A uniformly stretched spine has the right end point but the wrong
// step lengths. A tilted skin can have the right lengths and still
// open a crack across a support. Check both with every pose.
import {tables} from './tables.mjs'
import {reference,apex,swing,add,sub,dot,norm,scale} from './swing_profile.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('spanproof')
const {min,max,abs}=Math
const count=321*12,tail=count*314
const rest=read('Still','BurrowSpine')
assert.equal(rest.length,tail+314*12)
const point=(a,k)=>[a[k],a[k+1],a[k+2]]
const unpack=(a,tick)=>Array.from({length:321},(_,i)=>{
   const k=count*tick+i*12
   return {p:point(a,k),axis:point(a,k+4),across:point(a,k+8)}
})
for(const key of ['BurrowSpine','Shell','RunoffSurface'])same('Right','Rewind',key)
same('Still','No span','BurrowSpine')
const datum=apex(reference)
const s0=unpack(rest,0)
const start=max(...s0.map((r,i)=>norm(sub(r.p,datum.frame[i].p))))
function slice(job){
 const s=read(job,'BurrowSpine')
 const {live,t}=shot(job,'BurrowSpine')
 const lo=live.swing_start_m*4,hi=live.swing_end_m*4
 let changed=0,act=0,peak=0,distance=0,turn=0,chord=0,position=0,swingError=0
 let axis=0,normal=0,ortho=0,thickness=0,lengthError=0,envelope=0
 assert.equal(s.length,rest.length)
 for(let j=tail;j<s.length;j++)assert.equal(rest[j],s[j])
 const upright=swing(datum.frame,datum.length,t,live)
 for(let sample=0;sample<314;sample++){
    const clock=sample===0?t:(sample-1)/24
    const n=tail+sample*12
    const old=unpack(rest,sample),now=unpack(s,sample)
    const wanted=swing(old,s[n],clock,live)
    const control=clock<=2.28||clock>=5.66||s[n]<=hi/4+1
    let path=0
    for(let i=0;i<=320;i++){
       const a=old[i],b=now[i],w=wanted[i]
       const at=count*sample+12*i
       if(i<=lo||i>=hi||control){
         for(let k=0;k<12;k++)assert.equal(s[at+k],rest[at+k],job+' movement outside span at '+i+' on '+sample)
       }else{
         for(const k of [3,7,11])assert.equal(s[at+k],rest[at+k])
       }
       const shift=norm(sub(a.p,b.p))
       if(shift>.0001)changed++
       if(sample===0){
          if(shift>act){act=shift;distance=.25*i}
          if(i>lo&&i<=hi)turn=max(turn,4*norm(sub(b.axis,now[i-1].axis)))
          swingError=max(swingError,norm(sub(b.p,upright[i].p)))
       }
       peak=max(peak,shift)
       position=max(position,norm(sub(b.p,w.p)))
       axis=max(axis,norm(sub(b.axis,w.axis)))
       normal=max(normal,norm(sub(b.across,w.across)))
       ortho=max(ortho,abs(norm(b.axis)-1),abs(norm(b.across)-1),abs(dot(b.axis,b.across)))
       if(i===0)continue
       const step=norm(sub(b.p,now[i-1].p))
       chord=max(chord,abs(step-norm(sub(a.p,old[i-1].p))))
       if(!control&&i>lo&&i<=hi){
          envelope=max(envelope,4*norm(sub(b.axis,now[i-1].axis)))
          path+=hermite(now[i-1],b)-hermite(old[i-1],a)
       }
    }
    lengthError=max(lengthError,abs(path))
 }
 return {job,act,distance,peak,changed,radius:1/turn,minimum:1/envelope,chord,position,swingError,axis,normal,ortho,lengthError}
}
// The storage grid is sampled by a cubic between successive points.
// Three Gauss points resolve the norm of its nearly constant derivative.
function hermite(a,b){
 const v=sub(b.p,a.p)
 const velocity=u=>norm(add(scale(v,6*u*(1-u)),add(scale(a.axis,.25*(1-u)*(1-3*u)),scale(b.axis,.25*u*(3*u-2)))))
 return (5*(velocity(.1127016653792583)+velocity(.8872983346207417))+8*velocity(.5))/18
}
const rows=['Right','Left','Large','Odd'].map(slice)
const data=read('Right','BurrowSpine')
let timeline=0
for(const name of ['Release','After']){
  const q=read(name,'BurrowSpine')
  // Row zero of both the pose block and the trailing fit records
  // describes the current clock. Only schedule rows 1–313 are fixed.
  for(let i=count;i<tail;i++)assert.equal(q[i],data[i])
  for(let i=tail+12;i<q.length;i++)assert.equal(q[i],data[i])
  if(name==='Release'){
    for(let i=0;i<count;i++)timeline=max(timeline,abs(q[i]-q[85*count+i]))
    for(let i=tail;i<tail+12;i++)timeline=max(timeline,abs(q[i]-q[i+85*12]))
  }
}
const a=read('Still','Shell'),b=read('Right','Shell')
let lips=0,body=0
for(let i=0;i<150721;i++){
 const offset=norm(sub(point(a,8*i),point(b,8*i)))
 if(a[8*i+5]>=-.5||i>=139057)lips=max(lips,offset)
 body=max(body,offset)
}
const bare=read('Still','RunoffSurface'),flow=read('Right','RunoffSurface')
let outside=0,updated=0
for(let i=0;i<bare.length;i+=4){
 const t=1+Math.floor(i/(4*6144))/24
 const gap=norm(sub(point(bare,i),point(flow,i)))
 if(t<2.28||t>5.66)outside=max(outside,gap)
 updated=max(updated,gap)
}
report({start,rows,timeline,lips,body,outside,updated})
for(const [j,row] of rows.entries()){
 assert(row.changed>1000&&row.chord<.00005)
 assert(row.position<.0001&&row.swingError<.0003)
 assert(row.axis<.0001&&row.normal<.0001&&row.ortho<.000003)
 assert(row.minimum>9.5)
 if(j<3)assert(abs(row.act-[.9079,.9066,1.5190][j])<.0003)
}
assert(start<.0003&&timeline<.00002)
assert(lips<.0001&&body>.6&&updated>.6&&outside<.0001)
