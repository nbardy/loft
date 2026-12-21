// The small diagram accompanying each exposure records real projections
// of the surviving material onto the deformed triangle's normal.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {crownSamples} from './geometry.mjs'
const home=resolve(process.env.OUT||'out/sandworm_atlas')
const main=resolve(home,'renew')
const shots=JSON.parse(readFileSync(resolve(main,'manifest.json')))
const sun=JSON.parse(readFileSync(resolve(home,'renewlight','manifest.json')))
assert.equal(shots.length,48)
assert.equal(sun.length,48)
const tips=shots.map(({args},i)=>{
 assert.equal(args.live.tooth_cycle,i/48)
 for(const k of Object.keys(args.live)){
  if(!['sun','altitude','cards','lamp_grid'].includes(k))assert.equal(args.live[k],sun[i].args.live[k],k)
 }
 const b=readFileSync(resolve(main,args.out.replace('.webp','.bin')))
 const d=new Float32Array(b.buffer,b.byteOffset,b.length/4)
 const heights=[]
 let count=0
 for(const {tooth,ix,iy,h} of crownSamples(d)){
   if(ix===4&&iy===7){
     heights.push(Math.round(h*10000)/10)
     if(h>0)count++
     assert.equal(heights.length,tooth+1)
   }
 }
 assert.equal(heights.length,144)
 const coverage=heights.slice(0,48).map((q,k)=>Math.max(q,heights[k+48],heights[k+96]))
 assert(coverage.every(q=>q>0),'Missing a position at '+i)
 return {heights,count}
})
writeFileSync(resolve(main,'projections.json'),JSON.stringify(tips))
console.log({min:Math.min(...tips.map(x=>x.count)),max:Math.max(...tips.map(x=>x.count)),peak:Math.max(...tips.flatMap(x=>x.heights))})
