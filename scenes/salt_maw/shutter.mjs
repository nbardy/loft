// The last pupil sample of an odd exposure is centred. Pair the
// rest across both the aperture and time, restoring the centre pose
// before the camera, sound source and lip tables are read.
import assert from 'node:assert/strict'
import {cutFrame} from './edit.mjs'
export function expose(j,k,list,sky,count,angle,pupil){
    assert(Number.isInteger(count)&&count>0&&count<256&&count%2===1)
    assert(Number.isInteger(k)&&k>=0&&k<list[j][1])
    assert(angle>=0&&angle<=360&&pupil>=0&&pupil<=278)
    const [,n,a,b]=list[j],shot=cutFrame(j,k,list,sky)
    const span=shot.t===0?0:angle/360
    const shutter_s=span*(b-a)/n
    const live={...shot.live,subframe:1,samples:count,aperture_mm:pupil,subpixel:1,shutter:shutter_s/count}
    if(count===1)return {...shot,live,shutter_s}
    const path=Array.from({length:count},(_,i)=>{
      const dt=i===count-1?0:(count>>1)-(i>>1)
      const step=(i&1?-1:1)*span*dt/count
      const q=cutFrame(j,k+step,list,sky)
      const changes=Object.fromEntries(Object.entries(q.live).filter(([key,value])=>shot.live[key]!==value))
      return {t:q.t,live:changes}
    })
    return {...shot,live,shutter_s,path}
}
export function checkPath({live,t,shutter_s,path},defaults){
    const n=live.samples
    assert(n>1&&n%2===1&&n===path.length)
    assert(shutter_s>=0&&Number.isFinite(shutter_s)&&shutter_s<=.5)
    assert.deepEqual(path.at(-1),{t,live:{}})
    const d=path.map(p=>p.t-t)
    for(const [j,p] of path.entries()){
       assert(p.t>=0&&p.t<=13)
       const expected=(j===n-1?0:((n>>1)-(j>>1))*(j&1?-1:1))*shutter_s/n
       assert(Math.abs(d[j]-expected)<1.e-10)
       for(const [key,value] of Object.entries(p.live)){
          assert(Object.hasOwn(defaults,key)&&Number.isFinite(value))
          assert(!['subframe','samples','channel','aperture_mm','shutter'].includes(key))
       }
    }
    const variance=d.reduce((s,v)=>s+v*v,0)/n
    assert(Math.abs(variance-(1-1/n**2)*shutter_s**2/12)<1.e-12)
    assert(Math.abs(d.reduce((s,v)=>s+v,0))<1.e-10)
}
