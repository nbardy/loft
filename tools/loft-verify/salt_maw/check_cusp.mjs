// A projection that swallows a crown or turns the tip inside out
// must be caught even while the head is out of sight.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {crownSamples} from './geometry.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas','cuspproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const shell=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.webp','.bin')))
const frac=n=>n-Math.floor(n)
const smooth=(a,b,x)=>{const t=Math.max(0,Math.min(1,(x-a)/(b-a)));return t*t*(3-2*t)}
function measure(i){
 const {label,args:{live:v}}=jobs[i]
 const data=shell(i)
 const d=new Float32Array(data.buffer,data.byteOffset,data.length/4)
 assert(d.every(Number.isFinite))
 const u=k=>d[k*8+4]*24/Math.PI
 const y=k=>d[k*8+5]
 const z=(a,b,c)=>(u(b)-u(a))*(y(a)-y(c))-(u(c)-u(a))*(y(a)-y(b))
 let minArea=1,err=0,limit=0,tip=0,exposed=0,margins=0
 const height=Array(144).fill(0)
 for(const {v:k,ix,iy,tooth,margin,h,dist} of crownSamples(d)){
   if(ix<8&&iy<8)minArea=Math.min(minArea,z(k,k+1,k+9),z(k+10,k+9,k+1))
   const row=Math.floor(tooth/48),slot=tooth%48
   const age=frac(frac(v.tooth_cycle)+.618033989*slot+.311*Math.sin(slot*.734)+row/3)
   const growth=smooth(.041,.35,age)*(1-smooth(.71,.987,age))
   const rim=smooth(0,.17,Math.min(ix,8-ix)/8)*smooth(0,.32,iy/8)*(1-smooth(.89,1,iy/8))
   const head=(.058+.111*iy/8)*(1-.08*row)*(1+.096*Math.sin(7.23*tooth+.41))*v.teeth
   const lift=(head+.054)*rim*(1-v.renewal+v.renewal*growth)-.054
   err=Math.max(err,Math.abs(dist-Math.abs(lift)))
   limit=Math.max(limit,dist)
   if(margin){margins++;if(h>0)exposed++}
   if(ix===4&&iy===7){
      height[tooth]=Math.sign(h)*dist
      if(h>0)tip++
   }
 }
 const columns=height.slice(0,48).map((a,x)=>Math.max(a,height[x+48],height[x+96]))
 return {label,cusp:v.cusp,sweep:v.tooth_sweep,tip:v.tooth_tip,minArea,err,limit,exposed:exposed/margins,
    deployed:tip,coverage:columns.filter(x=>x>.072).length,minimum:Math.min(...columns)}
}
const rows=jobs.map((_,i)=>measure(i))
const loop=shell(0).equals(shell(12))
writeFileSync(resolve(root,'crowns.json'),JSON.stringify({rows,loop},null,2))
const min=key=>Math.min(...rows.map(x=>x[key])),max=key=>Math.max(...rows.map(x=>x[key]))
console.log({loop,area:min('minArea'),height:max('limit'),error:max('err'),tip:min('minimum'),exposed:max('exposed'),
  coverage:min('coverage'),active:rows.slice(0,13).map(r=>r.deployed)})
assert(loop,'End did not return exactly')
assert(rows.every(r=>r.minArea>.00059&&r.exposed<.035),'Folded a crown')
assert(rows.every(r=>r.limit<.129&&r.err<(r.label==='Moving'?.003:.0003)),'A tooth left its bed')
assert(rows.slice(0,13).every(r=>r.coverage===48&&r.deployed<135&&r.deployed>=48),'A column has no full-height projection')
