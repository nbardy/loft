// Compare a sorted list of intercepts with the shader's incremental
// grid traversal. Include exact edges, corners and negative directions.
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {ground,shell} from './framing.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas','airproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const cell=(x,y,z)=>4*(x+128*(y+24*z))
const size=[128,24,112]
function integrate(field,origin,direction){
 const crossings=[0]
 let exit=Infinity
 for(let i=0;i<3;i++){
   const v=direction[i]
   if(!v)continue
   const n=v>0?size[i]:0
   exit=Math.min(exit,(n-origin[i])/v)
   for(let c=1;c<size[i];c++){
     const t=(c-origin[i])/v
     if(t>0)crossings.push(t)
   }
 }
 crossings.push(exit)
 crossings.sort((a,b)=>a-b)
 let sum=0
 for(let j=1;j<crossings.length;j++){
   const a=crossings[j-1],b=crossings[j]
   if(a>=exit)break
   if(b-a<1e-10)continue
   const v=origin.map((o,k)=>Math.floor(o+direction[k]*(a+b)/2))
   sum+=(b-a)*field[cell(...v)]
 }
 return 1.5*sum
}
let base,rootError=0,pairError=0,columnError=0,beamError=0,shadowError=0,rays=0,columns=0
const events=[]
for(let j=0;j<jobs.length;j+=2){
 const {args:{live:p,out},label}=jobs[j]
 const bytes=readFileSync(resolve(root,out.replace('.png','.bin')))
 const v=new Float32Array(bytes.buffer,bytes.byteOffset,bytes.length/4)
 assert.equal(v.length,344064*4)
 const vertices=shell('airproof',j+1)
 const {dust,dust_path_m:L,dust_height_m:H,sun,altitude}=p
 if(j===0)base=v
 if(j===2)assert(Buffer.from(base.buffer,base.byteOffset,base.byteLength).equals(bytes),'Camera moved dust')
 const direction=[Math.cos(sun)*Math.cos(altitude),Math.sin(altitude),-Math.sin(sun)*Math.cos(altitude)]
 let shadow=0,light=0,penumbra=0,peak=0
 for(let i=0;i<v.length;i+=4){
   const sigma=v[i],tr=1-v[i+2],coverage=v[i+3]
   assert(sigma>=0&&tr>=0&&tr<=1&&coverage>=0&&coverage<=1)
   shadowError=Math.max(shadowError,Math.abs(v[i+1]-sigma*tr*coverage))
   peak=Math.max(peak,1-tr)
   if(sigma>.0001){
     if(coverage===0)shadow++
     else if(coverage===1)light++
     else penumbra++
   }
   if(j===4){
     pairError=Math.max(pairError,Math.abs(2*sigma-base[i]))
     rootError=Math.max(rootError,Math.abs(tr-Math.sqrt(1-base[i+2])))
   }
 }
 for(let i=0;i<2400;i++){
   const a=(i*71023+j*137)%344064
   const origin=[a%128,Math.floor(a/128)%24,Math.floor(a/3072)].map(x=>x+.5)
   const optical=integrate(v,origin,direction)
   beamError=Math.max(beamError,Math.abs(Math.exp(-dust*optical)-(1-v[4*a+2])))
   rays++
 }
 if(p.gusts===0){
   for(let z=6;z<106;z++)for(let x=6;x<122;x++){
     const y=ground(vertices,-102+1.5*(x+.5),-74+1.5*(z+.5))
     if(y===null)continue
     const target=H/L*(Math.exp(-Math.max(0,-9-y)/H)-Math.exp(-Math.max(0,27-y)/H))
     let tau=0
     for(let k=0;k<24;k++)tau+=1.5*v[cell(x,k,z)]
     columnError=Math.max(columnError,Math.abs(target-tau))
     columns++
   }
 }
 events.push({label,shadow,penumbra,light,peak})
}
const evidence={rays,columns,beamError,columnError,shadowError,rootError,pairError,events}
console.log(evidence)
assert(rays>=24000&&columns>50000&&beamError<.0002&&columnError<.000005&&shadowError<1e-7&&rootError<.00001&&pairError<1e-7)
assert(events.some(row=>row.shadow>1000&&row.penumbra>1500&&row.light>10000))
writeFileSync(resolve(root,'result.json'),JSON.stringify(evidence,null,2))
