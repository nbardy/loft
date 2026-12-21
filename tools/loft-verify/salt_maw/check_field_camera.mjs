import {tables} from './tables.mjs'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const at=f=>resolve(root,f),read=f=>JSON.parse(readFileSync(at(f+'.json')))
const {max,abs,hypot}=Math
function small(file){
  const rgb=execFileSync('magick',['-limit','thread','1',at(file),'-filter','Box','-resize','96x54!','-depth','8','rgb:-'])
  assert.equal(rgb.length,96*54*3)
  return rgb
}
function check(key){
 const plan=read(key),sample=tables(key)
 const results=plan.map(({label,sourceSet,sourceFrame,t,shutter_s,live},i)=>{
    const source=read(sourceSet+'/manifest')[sourceFrame-1].args
    const target=read(key+'/manifest')[i].args
    const bounds=read(sourceSet+'/bounds')[sourceFrame-1]
    assert.equal(source.t,t)
    assert.equal(target.t,source.t)
    assert.equal(target.size,'2448x1377')
    assert(abs(target.live.shutter*live.samples-shutter_s)<=Number.EPSILON*shutter_s)
    const data=sample.read(label,'ViewFrame')
    assert.equal(data.length,live.samples*24)
    const view=data.subarray(24*((live.samples-1)/2))
    for(let j=0;j<live.samples;j++)assert.equal(data[24*j+19],0)
    function diff(a,b){return hypot(...a.map((v,k)=>v-b[k]))}
    const camera=[0,1,2].map(k=>view[k]+view[k+12]*view[3]*view[7])
    const error=diff(camera,bounds.camera)
    const aim=diff([...view.subarray(0,3)],bounds.aim)
    const orient=diff([...view.subarray(12,15)],bounds.back)
    const a=small(sourceSet+'/'+source.out),b=small(key+'/'+target.out)
    const mean=[0,0,0]
    for(let k=0;k<a.length;k++)mean[k%3]+=abs(a[k]-b[k])/(96*54)
    return {label,t,error,aim,orient,mean}
 })
 writeFileSync(at(key+'/agreement.json'),JSON.stringify(results,null,2))
 for(const r of results)console.log(r.label,r.error.toFixed(6),r.aim.toFixed(6),r.orient.toFixed(6),r.mean.map(y=>y.toFixed(2)).join(' '))
 for(const r of results){
    assert(r.error<.0005&&r.aim<.0005&&r.orient<.00005)
    assert(max(...r.mean)<9)
 }
}
for(const key of process.argv.slice(2))check(key)
