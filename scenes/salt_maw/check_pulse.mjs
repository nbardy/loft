import {tables} from './tables.mjs'
import {solid} from './geometry.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('pulseproof')
const {cos,sin,PI,max,min,abs,hypot,floor}=Math
same('Passing','Return','Shell')
same('Passing','Return','Girth')
function act(s,sec,l){
 const a=min(1,max(0,min((s+54)/12,(-18-s)/12)))
 const e=a*a*(3-2*a)
 const f=6*a*(1-a)*(s< -36?1:-1)/12
 const k=2*PI/l.wave_m
 const theta=k*(s+18+sec*l.wave_mps)+l.wave_phase
 return [s-l.shorten*e*sin(theta)/k,1-l.shorten*(f*sin(theta)/k+e*cos(theta))]
}
function position(axis,q){
 const x=min(80,max(0,q)),i=min(319,floor(4*x)),t=4*x-i
 return [0,1,2].map(j=>{
    const n=12*i+j
    const d=axis[n+12]-axis[n]
    return axis[n]+d*t*t*(3-2*t)+.25*t*(1-t)*((1-t)*axis[n+4]-t*axis[n+16])+(q-x)*axis[n+4]
 })
}
function section(tag){
 const a=read(tag,'Shell'),raw=read(tag+' free','Shell'),g=read(tag,'Girth'),zero=read(tag+' free','Girth')
 const {t,live:l}=shot(tag,'Shell')
 const b=read(tag,'BurrowSpine')
 assert(a.every(Number.isFinite)&&g.every(Number.isFinite))
 const root=b[100794*12]
 const stride=241*8
 let centre=0,spacing=100,low=10,high=0,maxJ=0,changed=0,area=0,seam=0,fixed=0
 for(let j=0;j<257;j++){
   const k=stride*j,s=a[k+5],prior=raw[k+5]
   const [q,J]=act(s,t,l)
   assert.equal(prior,s)
   const p=position(b,q+root)
   centre=max(centre,hypot(...p.map((v,r)=>g[j*8+r]-v)))
   low=min(low,J);high=max(high,J)
   const [next]=act(a[k+stride+5],t,l)
   const [prev]=act(a[max(0,k-stride)+5],t,l)
   const numeric=(act(s+.0001,t,l)[0]-act(s-.0001,t,l)[0])/.0002
   maxJ=max(maxJ,abs(numeric-J))
   const tang=position(b,.5*(q+next)+root+.01).map((x,i)=>x-position(b,.5*(q+next)+root-.01)[i])
   const length=hypot(...tang)
   area=max(area,abs(g[j*8+6]*J/zero[j*8+6]-1))
   seam=max(seam,hypot(...[0,1,2].map(r=>a[k+r]-a[k+240*8+r])))
   for(let m=k;m<k+stride;m+=8){
      for(let v=4;v<8;v++)if(a[m+v]!==raw[m+v])changed++
      const dx=a[m+stride]-a[m],dy=a[m+stride+1]-a[m+1],dz=a[m+stride+2]-a[m+2]
      const step=(tang[0]*dx+tang[1]*dy+tang[2]*dz)/length
      spacing=min(spacing,step)
      if(s<=-54||s>=-18)fixed=max(fixed,abs(a[m]-raw[m]),abs(a[m+1]-raw[m+1]),abs(a[m+2]-raw[m+2]))
   }
   assert(abs(g[8*j+4]+14+.5*(q+next))<.0001)
   assert(abs(g[8*j+5]+14+.5*(q+prev))<.0001)
 }
 const ml=241*257*8
 assert.deepEqual(a.subarray(ml,150721*8),raw.subarray(ml,150721*8))
 const volume=solid(a,g),start=solid(raw,zero)
 return {tag,centre,low,high,maxJ,spacing,area,seam,fixed,changed,start,volume,delta:volume-start,frac:abs(volume/start-1)}
}
const cases=['Tall','Reverse','Short','Passing','Peak','Falling','Meal'].map(section)
const g=read('Heavy','Girth')
const difference=solid(read('Heavy','Shell'),g)-cases.at(-1).volume
let net=0
for(let i=0;i<257;i++)net+=g[8*i+7]
report({cases,net,difference})
for(const c of cases){
 assert(c.centre<.0005&&c.spacing>0&&c.maxJ<.00001,c.tag)
 assert(c.changed===0&&c.fixed===0&&c.seam<.001,c.tag)
 assert(c.frac<.0035&&c.low>.708&&c.high<1.292,c.tag)
}
assert(difference>100&&abs(difference-net)<.01)
