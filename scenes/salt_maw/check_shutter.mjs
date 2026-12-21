// Integrate optical depth from the actual rendered target. Captures for
// this check use the two byte diagnostic channel and a lossless readback.
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
const root=resolve(process.env.OUT||'out/sandworm_atlas','trails')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
function image(j){
 const file=resolve(root,j.args.out)
 const [w,h]=j.args.size.split('x').map(Number)
 const a=execFileSync('magick',['-limit','thread','1',file,'-depth','8','rgb:-'],{maxBuffer:w*h*4})
 assert.equal(a.length,3*w*h)
 let depth=0,coverage=0,peak=0
 for(let i=0;i<a.length;i+=3){
  const code=a[i]+256*a[i+1]
  const tau=.33*code/(65535-code)
  assert(code<65535&&a[i+2]===0,'Unrecognised depth encoding')
  depth+=tau;coverage+=1-Math.exp(-tau)
  peak=Math.max(peak,tau)
 }
 return {depth,coverage,peak}
}
const score=jobs.map(image)
const brackets=[]
for(let i=0;i<jobs.length;i+=7){
 const row=score.slice(i,i+5)
 assert.equal(score[i+5].depth,0,'Trails left in an empty frame')
 assert.deepEqual(score[i],score[i+6],'Additive target changed on seek')
 const t=jobs[i].args.t,ref=score[i].depth
 const error=Math.max(...row.map(x=>Math.abs(x.depth/ref-1)))
 console.log({t,ref,error,coverageRatio:row[4].coverage/row[0].coverage})
 brackets.push({t,error,row})
}
writeFileSync(resolve(root,'exposure.json'),JSON.stringify(brackets,null,2))
assert(brackets.every(x=>x.error<.04),'Optical depth changed with shutter duration')
