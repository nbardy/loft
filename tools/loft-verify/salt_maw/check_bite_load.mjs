// Preserve the actual Float32 positions of both skins on either side
// of the cut. A 16-bit display mesh can change a small projected area.
import {faces} from './shell_faces.mjs'
import {tables} from './tables.mjs'
import {jobs} from './vellum.mjs'
import {resolve} from 'node:path'
import {readFileSync,writeFileSync,renameSync} from 'node:fs'
import assert from 'node:assert/strict'
const {abs,min,max,hypot}=Math
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const truth=JSON.parse(readFileSync(resolve(root,'strainproof0/report.json'))).values
const chip={x:124,y:416,w:41,h:31}
const positions=[],frames=[],tails=[],receipts=new Map()
function measurement(set){
   if(!receipts.has(set))receipts.set(set,tables(set))
   return receipts.get(set)
}
function read(set,{id,label}){
   const key=set||id.slice(0,-3)
   return measurement(key).read(label,'Shell')
}
function patch(a){
   const data=Buffer.alloc(12*chip.w*chip.h)
   let p=0
   for(let j=chip.y;j<chip.y+chip.h;j++)for(let i=chip.x;i<chip.x+chip.w;i++){
      const r=8*(i+241*j)
      for(let k=0;k<3;k++){
         data.writeFloatLE(a[r+k],p)
         assert.equal(data.readFloatLE(p),a[r+k])
         p+=4
      }
   }
   positions.push(data)
}
function compare(a,b){
   let lateral=0,vertical=0,affected=0
   for(let i=0;i<8*150721;i+=8){
      const d=hypot(a[i]-b[i],a[i+2]-b[i+2])
      if(d>0)affected++
      lateral=max(lateral,d)
      vertical=max(vertical,abs(a[i+1]-b[i+1]))
   }
   return {lateral,vertical,affected}
}
for(const i of [0,16,32,48]){
   const tag='softbite'+i
   const plan=jobs(tag)
   for(let j=0;j<plan.length;j+=2){
      const entries=plan.slice(j,j+2)
      const frame=24*entries[0].t
      assert.equal(frame,24*entries[1].t)
      assert(entries[0].live.brow_flex===0&&entries[1].live.brow_flex===1)
      const hard=entries.map(e=>read(null,e.source))
      const soft=entries.map(e=>read(tag,e))
      for(const a of [...hard,...soft])patch(a)
      const [old,now]=[faces(...hard),faces(...soft)]
      const prior=truth.find(v=>v.frame===frame).full
      assert.equal(old.least,prior.least)
      assert.deepEqual(old.where,prior.where)
      const r=compare(hard[1],soft[1])
      frames.push({frame,old,now,...r})
      for(const surface of [old,now]){
         const [x,y]=surface.where??[]
         if(surface.least<.4&&(x<=chip.x||x>=chip.x+chip.w-1||y<=chip.y||y>=chip.y+chip.h-1))tails.push({frame,x,y})
      }
   }
}
const lows=key=>frames.reduce((a,b)=>a[key].least<b[key].least?a:b)
const result={
   prior:lows('old'),current:lows('now'),tails,
   negative:frames.filter(f=>f.now.least<=0).map(f=>f.frame),
   change:max(...frames.map(f=>f.lateral)),height:max(...frames.map(f=>f.vertical)),
   tested:frames.reduce((s,f)=>s+f.now.tried,0),frames
}
writeFileSync(resolve(root,'softbite0/report.json'),JSON.stringify(result,null,2))
console.log('before',result.prior.frame,result.prior.old)
console.log('after',result.current.frame,result.current.now)
console.log('outside',tails,'negative',result.negative,'change',result.change,'height',result.height,'tested',result.tested)
assert.equal(frames.length,61)
assert(frames.every(({frame},i)=>!i||frames[i-1].frame<frame))
assert(result.change<=.49*1.52/4+.00001)
assert.equal(result.prior.frame,178.25)
assert(abs(frames.find(f=>f.frame===178.25).now.least-.11)<.001)
assert(abs(frames.find(f=>f.frame===177.75).now.least-.154)<.001)
const data=Buffer.concat(positions)
const values={chip,frames,xyz:data.toString('base64')}
assert(Buffer.from(values.xyz,'base64').equals(data))
const target=resolve(root,'softbite0/surface.js')
writeFileSync(target+'.part','window.BiteSurface='+JSON.stringify(values)+';\n')
renameSync(target+'.part',target)
