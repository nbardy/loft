// Work on the two triangles sharing the recorded diagonal of each cell.
import assert from 'node:assert/strict'
const {min,max,floor,hypot}=Math
const limit=x=>max(0,min(1,x))
const smooth=(a,b,x)=>{const u=limit((x-a)/(b-a));return u*u*(3-2*u)}
const minus=(a,b)=>a.map((v,k)=>v-b[k])
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const cross=([a,b,c],[x,y,z])=>[b*z-c*y,c*x-a*z,a*y-b*x]
const sample=(u,i)=>[u[i],u[i+1],u[i+2]]
function valve({action,jaw,roll},t){
   const bow=smooth(1.42,3.58,t),check=smooth(3.42,4.7,t),fill=smooth(1.32,3.66,t)
   if(action>2.5){
      const close=smooth(4.56,6.66,t)
      return [roll+.24*bow-.66*close,(1-close)*(.14+(jaw-.14)*(fill-.38*check))+.102*close]
   }
   const strike=smooth(4.8,7.84,t),end=smooth(9.1,12.6,t)
   const want=fill-.38*check+.55*smooth(5.7,7.44,t)
   const bite=smooth(7.95,9.92,t)-.42*smooth(10,12.3,t)
   return [roll+.24*bow-.49*strike+.14*end,.14+(jaw-.14)*want-.78*bite]
}
// The normal moves quadratically as a function of the weight. A
// comparison of the final triangles alone misses a folded middle.
function faces(a,b,start=416){
   let least=1,turn=1,minimum=Infinity,tried=0,where
   const point=(d,i)=>sample(d,8*i)
   const changed=i=>b[8*i]!==a[8*i]||b[8*i+1]!==a[8*i+1]||b[8*i+2]!==a[8*i+2]
   function face(i,j,k){
      if(!changed(i)&&!changed(j)&&!changed(k))return
      const x=point(a,i),y=point(b,i)
      const A=minus(point(a,j),x),B=minus(point(a,k),x)
      const C=minus(point(b,j),y),D=minus(point(b,k),y)
      const n=cross(A,B),m=cross(C,D)
      const denom=dot(n,n)
      assert(denom>0)
      const c=dot(n,cross(minus(C,A),minus(D,B)))/denom
      const l=dot(n,m)/denom-1-c
      const u=c>0?limit(-l/(2*c)):Number(l+c<0)
      const v=1+u*(l+u*c)
      if(v<least){least=v;where=[i%241,floor(i/241),u]}
      minimum=min(minimum,hypot(...m)*.5)
      turn=min(turn,dot(n,m)/(hypot(...n)*hypot(...m)))
      tried++
   }
   for(let i=start*241;i<576*241;i++){
      if(i%241===240)continue
      face(i,i+1,i+241);face(i+242,i+241,i+1)
   }
   return {least,where,minimum,turn,tried}
}
export {faces,minus,sample,dot,smooth,limit,valve}
