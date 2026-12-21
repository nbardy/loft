import {tables} from './tables.mjs'
import {faces} from './shell_faces.mjs'
import assert from 'node:assert/strict'
const {read,report}=tables('roundproof')
const trial=tables('yieldproof')
const {abs,max,min,sqrt}=Math
// The .44 contact can recover the unsaturated lift without having to
// simulate the moving bank again. Test both horizontal coordinates.
function travel(zero,light,hard,b,k){
   let tests=0,worst=0,change=0,caught=0
   for(let i=0;i<8*150721;i+=8){
      const x=zero[i]+31.5,z=zero[i+2]-1.1,r=x*x+z*z
      const dx=b[i]-hard[i],dz=b[i+2]-hard[i+2]
      change=max(change,sqrt(dx*dx+dz*dz))
      if(r<.25)continue
      const scale=.49/sqrt(.21+r)
      const low=((light[i]-zero[i])*x+(light[i+2]-zero[i+2])*z)/(r*scale)
      if(low>=2.9999||low<.0001)continue
      const lift=low*.8/.44
      let distance=lift
      if(lift>=3+k)distance=3
      else if(lift>3-k){
          // Integrate min(lift,h) in h over the two parts of the range.
          const lo=3-k,hi=3+k
          distance=(.5*(lift*lift-lo*lo)+lift*(hi-lift))/(hi-lo)
          caught++
      }
      const a=scale*distance
      worst=max(worst,abs(b[i]-zero[i]-x*a),abs(b[i+2]-zero[i+2]-z*a))
      tests++
   }
   return {worst,tests,caught,change}
}
const results=[]
for(const frame of [177.75,178.25]){
   const snapshot=(p,k,i)=>p(frame+' at '+k+' '+i,'Shell')
   const prior=[0,1].map(i=>[0,.44,.8].map(k=>snapshot(trial.read,k,i)))
   for(const k of [0,.26,.48,.93,1.52,2.41,3]){
      const pair=[0,1].map(i=>snapshot(read,k,i))
      const obs=pair.map((b,i)=>{
         if(k===0)assert(b.subarray(0,8*150721).every((v,j)=>v===prior[i][2][j]))
         return travel(...prior[i],b,k)
      })
      const surface=faces(...pair)
      console.log(frame,k,surface.least.toFixed(5),surface.where?.slice(0,2),
                  obs[1].caught,obs[1].change.toFixed(6),max(...obs.map(m=>m.worst)))
      results.push({frame,k,obs,...surface})
   }
}
const stamps=tables('printproof')
const state=label=>stamps.read(label,'FlightStamp')
const marks=['Clean','Change','Coated','Spread','Twice','Again'].map(label=>{
   const q=state(label)
   return {label,stamp:q[36],layer:q[4*22+1],softness:q[4*29+1]}
})
report({results,marks})
for(const i of [1,2,3,4,5]){
   const p=marks[i]
   assert.equal(p.stamp,[1,0,1,1,0,1][i],p.label)
   assert.equal(p.softness,Math.fround(i===3||i===4?1.52:0),p.label)
}
assert(results.filter(v=>v.k>=.48).every(v=>v.least>0))
for(const {k,obs} of results)for(const v of obs){
   assert(v.tests>0&&v.worst<.0001)
   assert(v.change<=.49*k/4+.00001)
}
