// Evaluate the affine terrain along the entire terminal polygon. Each
// triangle is linear, so a minimum is attained at an edge crossing or
// a vertex, even when one hoop crosses several sizes of terrain cells.
import {tables} from './tables.mjs'
import {ground} from './framing.mjs'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {max,min,abs,sin,cos,hypot,acos}=Math
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const {read,same,report,shot}=tables('tunnelproof')
const shots=JSON.parse(readFileSync(resolve(root,'tunnelproof.json'))).filter(s=>s.dump==='Shell')
const stride=241*8
const mix=(a,b,t)=>a+(b-a)*t
function depth(a){
 const x=Array.from({length:257},(_,i)=>a[8*(150721+i)])
 const z=Array.from({length:193},(_,i)=>a[8*(150721+257*i)+2])
 let gap=Infinity,n=0
 for(let j=0;j<240;j++){
    const k=8*j
    const cut=[0,1]
    for(const [grid,id] of [[x,k],[z,k+2]])for(const v of grid){
      const q=(v-a[id])/(a[id+8]-a[id])
      if(q>0&&q<1)cut.push(q)
    }
    cut.sort((a,b)=>a-b)
    const point=(d,t)=>mix(a[k+d],a[k+d+8],t)
    const score=t=>{
       const h=ground(a,point(0,t),point(2,t))
       assert(h!==null)
       gap=min(gap,h-point(1,t))
       n++
    }
    score(0)
    for(let e=1;e<cut.length;e++){
       const lo=cut[e-1],hi=cut[e],t=.5*(lo+hi)
       if(hi-lo<1e-10)continue
       const i=x.findIndex(y=>y>point(0,t))-1,m=z.findIndex(y=>y>point(2,t))-1
       assert(i>=0&&m>=0)
       const diagonal=t=>(point(0,t)-x[i])/(x[i+1]-x[i])+(point(2,t)-z[m])/(z[m+1]-z[m])-1
       const l=diagonal(lo),h=diagonal(hi)
       if(l*h<0)score(mix(lo,hi,l/(l-h)))
       score(hi)
    }
 }
 return {gap,n}
}
function geometry({label,t}){
 const a=read(label,'Shell'),b=read(label,'BurrowSpine'),g=read(label,'Girth')
 const l=shot(label,'Shell').live
 const r=b[100794*12],length=l.tunnel_m
 for(const f of [a,b,g])assert(f.every(Number.isFinite))
 const beta=acos(max(-1,min(1,b[5])))
 const horiz=hypot(b[4],b[6])
 const k=length>7?1/22:0
 function position(q){
    if(k===0)return [0,1,2].map(i=>b[i]+q*b[i+4])
    const d=min(-q,beta/k),h=beta-d*k
    const u=(cos(h)-cos(beta))/k+(-q-d)*sin(h)
    const y=(sin(beta)-sin(h))/k+(-q-d)*cos(h)
    return [b[0]-u*b[4]/horiz,b[1]-y,b[2]-u*b[6]/horiz]
 }
 const tag=depth(a)
 let seam=0,step=0,err=0,forward=Infinity
 for(let i=0;i<85;i++){
   const m=i*stride
   for(let j=0;j<3;j++)seam=max(seam,abs(a[m+j]-a[m+240*8+j]))
   const s=a[m+5]
   step=max(step,a[m+stride+5]-s)
   // Below -54 the pump is identically at rest.
   if(s> -54 || s+r>0)continue
   const c=position(s+r)
   err=max(err,hypot(...c.map((v,j)=>v-g[8*i+j])))
   const axis=[0,1,2].map(j=>g[8*(i+1)+j]-g[8*i+j])
   const length=hypot(...axis)
   for(let w=0;w<240;w++){
      const q=m+w*8
      const dot=axis.reduce((v,x,j)=>v+x*(a[q+stride+j]-a[q+j]),0)
      forward=min(forward,dot/length)
   }
 }
 return {label,t,station:a[5]+r,...tag,seam,step,err,forward}
}
same('Long','Again','Shell')
same('Long','Again','Girth')
const a=read('Long','Shell'),b=read('Short','Shell')
for(let i=85*241;i<150721;i++)for(let j=3;j<8;j++)assert.equal(a[8*i+j],b[8*i+j])
const result=shots.map(geometry)
report(result)
assert(result[0].gap< -2)
for(const s of result.slice(1)){
 assert(s.seam<.001 && s.err<.0005,s.label+' position')
 assert(s.gap>8 && s.station<= -35.999,s.label+' tunnel exposed')
 assert(s.forward>0,s.label+' fold')
 if(['Break','Check','Below','Long'].includes(s.label))assert(s.step<.673)
}
