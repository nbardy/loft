// A trilinear cell and c·grad(f) are both multi-affine. Nonnegative
// one-sided corners therefore suffice for the entire exposure interval.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {root} from './umber.mjs'
function inspect(a){
 let white=Infinity,radial=Infinity,whiteCount=0,radialCount=0
 const edges=[1,33,1089]
 for(let k=0;k<32;k++)for(let j=0;j<32;j++)for(let i=0;i<32;i++){
    const base=1089*k+33*j+i
    for(let corner=0;corner<8;corner++){
       const r=corner&1,g=corner>>1&1,b=corner>>2&1
       const xy=base+r+33*g+1089*b
       const dx=a[xy+(1-r)*edges[0]]-a[xy-r*edges[0]]
       const dy=a[xy+(1-g)*edges[1]]-a[xy-g*edges[1]]
       const dz=a[xy+(1-b)*edges[2]]-a[xy-b*edges[2]]
       const dir=(dx+dy+dz)/3
       white=Math.min(white,dir);whiteCount++
       const n=i+r+j+g+k+b
       if(n>0){
         const change=(dx*(i+r)+dy*(j+g)+dz*(k+b))/n
         radial=Math.min(radial,change);radialCount++
       }
    }
 }
 assert(whiteCount===262144&&radialCount===262143)
 return {white,radial,whiteCount,radialCount}
}
const reports=[]
for(const name of ['Oxide','Umber','Camera']){
 const lines=readFileSync(resolve(root,'grades',name+'.cube'),'utf8').trim().split('\n').slice(4)
 const lut=lines.map(row=>{
   const [r,g,b]=row.split(' ').map(Number)
   return 255*(.25*r+.65*g+.1*b)
 })
 assert.equal(lut.length,35937)
 reports.push({name,format:'cube',...inspect(lut)})
 if(!process.argv.includes('--gpu'))continue
 const stock=JSON.parse(readFileSync(resolve(root,'grades/swatches.json'))).findIndex(([n])=>n===name)
 const data=readFileSync(resolve(root,'cubeproof','cubeproof'+String(stock).padStart(3,'0')+'.bin'))
 assert.equal(data.length,lut.length*4)
 const decoded=lut.map((_,i)=>{
    const v=data.readUInt32LE(i*4)
    return 255/1023*(.25*(v&1023)+.65*(v>>10&1023)+.1*(v>>20&1023))
 })
 reports.push({name,format:'packed',...inspect(decoded)})
}
console.table(reports)
for(const {name,format,white,radial} of reports){
 const bound=format==='cube'?.299:.05
 assert(white>bound&&radial>bound,name+' '+format+' tone reversal')
}
if(process.argv.includes('--gpu'))writeFileSync(resolve(root,'grades/response.json'),JSON.stringify(reports,null,2))
