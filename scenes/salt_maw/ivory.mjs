// Rank working enamel by the light received over the entire insert.
// A close camera still has to clear the opposite wall in the actual print.
import {tables} from './tables.mjs'
import './sculpt_mesh.js'
import {cutFrame,sequence,weather,rushes} from './edit.mjs'
import {writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {read,shot}=tables('dentalproof')
const {sub,add,mul,cross,unit,dot,body}=globalThis.Sculpt
const {floor,abs,min,max,sqrt,sin,cos,asin,atan2}=Math
const line=n=>Array.from({length:n},(_,i)=>i)
const mean=a=>a.reduce((x,y)=>x+y,0)/a.length
const quantile=(a,f)=>a.toSorted((x,y)=>x-y)[floor((a.length-1)*f)]
const root=resolve(process.env.OUT||'out/sandworm_atlas')
function inspect(k){
 const label='Crown '+k
 const {live:{altitude,sun},t}=shot(label,'Shell')
 const light=[cos(sun)*cos(altitude),sin(altitude),-sin(sun)*cos(altitude)]
 const surface=read(label,'SurfaceMap')
 const mesh=read(label,'Shell')
 const point=i=>[mesh[8*i],mesh[8*i+1],mesh[8*i+2]]
 assert.equal(mesh.length,8*220826)
 assert.equal(surface.length,24*220826)
 return line(144).map(index=>{
   const start=body+81*index
   const centre=start+40
   const tangent=unit(sub(point(centre+1),point(centre-1)))
   const normal=unit(cross(sub(point(centre+9),point(centre-9)),tangent))
   const up=unit(cross(normal,tangent))
   const nl=dot(normal,light)
   const mirror=sub(mul(normal,2*nl),light)
   const yaw=atan2(dot(mirror,tangent),dot(mirror,normal))
   const elevation=asin(min(1,max(-1,dot(mirror,up))))
   const edge=[],root=[],direct=[],total=[]
   for(let i=1;i<8;i++)for(let j=1;j<8;j++){
       const v=start+j*9+i,p=24*v
       assert.equal(mesh[v*8+3],-2)
       const e=.25*surface[p+20]+.65*surface[p+21]+.1*surface[p+22]
       assert(Number.isFinite(e)&&e>=0)
       total.push(e)
       direct.push(surface[p+11])
       if(j<3)root.push(e)
       if(j>=5&&i>1&&i<7)edge.push(e)
   }
   return {index,t,root:mean(root),edge:mean(edge),sun:mean(direct),field:mean(total),yaw,elevation,nl}
 })
}
const series=line(7).map(inspect)
const report=line(144).map(i=>{
   const directions=[-1,1]
   const come=offset=>48*floor(i/48)+(i+offset+48)%48
   const row=series.map(g=>g[i])
   const a=row.map((v,j)=>{
      const neighbours=directions.map(x=>series[j][come(x)].field)
      const relief=Math.abs(v.edge-v.root)
      return .38*v.edge+.32*v.field+.3*mean(neighbours)+.46*relief
   })
   return {i,score:quantile(a,.25),low:min(...a),high:max(...a),direct:mean(row.map(g=>g.sun)),row}
}).sort((x,y)=>y.score-x.score)
const best=[]
for(const record of report){
   const at=x=>x.i%48+.5*floor(x.i/48)
   const far=b=>{const d=abs(at(record)-at(b));return min(d,48-d)>=1.5}
   if(best.every(far))best.push(record)
   if(best.length===6)break
}
assert.equal(best.length,6)
for(const {i,score,direct,row} of best)console.log(i,...[score,direct,row[3].yaw,row[3].elevation].map(x=>x.toFixed(4)),row.map(v=>v.field.toFixed(3)).join(' '))
const folder=resolve(root,'dentalproof')
writeFileSync(resolve(folder,'illumination.json'),JSON.stringify({picks:best.map(g=>g.i),report}))
const strip=5
import {enamel} from './inserts.mjs'
const captures=best.flatMap(({i})=>line(3).flatMap(j=>{
   const list=sequence.map((a,k)=>k===strip?['Tooth '+i+'  ·  '+(j+1),...a.slice(1,4),enamel(i,j)]:a)
   return [0,14,28].map(k=>cutFrame(strip,k,list,weather))
}))
rushes('brighttooth',captures,9,3)
