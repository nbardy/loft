import {tables} from './tables.mjs'
import {faces,minus,sample,dot} from './shell_faces.mjs'
import assert from 'node:assert/strict'
const {read,report}=tables('yieldproof'),test=tables('strainproof39')
const {sqrt,hypot,min,max,abs}=Math
const at=(x,y)=>8*(241*y+x)
const results=[]
for(const [frame,col,row,k] of [[177.75,140,431,44],[178.25,141,433,45]]){
   const pair=name=>[0,1].map(i=>read(frame+' '+name+' '+i,'Shell'))
   const air=pair('at 0'),arc=pair('at 0.8')
   const before=test.read('Held '+k,'Shell')
   const after=test.read('Tied '+k,'Shell')
   // Air and contact differ by a radial motion around the bite,
   // limiting the outward response above three metres of engagement.
   function pressure(free,held){
      let offAxis=0,saturated=0
      const patch=[]
      for(let y=row-1;y<row+3;y++)for(let x=col-1;x<col+3;x++){
         const id=at(x,y),p=sample(free,id)
         const d=minus(sample(held,id),p)
         const r=[p[0]+31.5,0,p[2]-1.1],square=dot(r,r)
         const axial=dot(d,r)/square
         const lift=axial*sqrt(.21+square)/.49
         offAxis=max(offAxis,abs(d[0]-r[0]*axial),abs(d[2]-r[2]*axial))
         if(lift>2.9999)saturated++
         patch.push(lift)
      }
      assert(offAxis<.00001)
      return {min:min(...patch),max:max(...patch),saturated,offAxis}
   }
   for(const [a,b] of [[before,arc[0]],[after,arc[1]]]){
      assert(a.subarray(0,8*150721).every((v,i)=>v===b[i]))
   }
   const tests=['at 0','at 0.44','at 0.65','at 0.8','planted','free'].map(name=>{
      const [a,b]=pair(name)
      return {name,...faces(a,b)}
   })
   results.push({frame,low:pressure(air[0],arc[0]),high:pressure(air[1],arc[1]),tests})
}
report({results})
for(const {tests} of results){
   assert(tests[0].least>.5)
   assert(tests[1].least>0&&tests[2].least>0&&tests[3].least<0)
   assert(tests[4].least>0&&tests[5].least>0)
}
