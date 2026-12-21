import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {ground} from './framing.mjs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
const {read,shot,report,same}=tables('tripodproof')
const {abs,max,hypot}=Math
const control=read('Source','Shell'),angles=[]
const origin=f=>[0,1,2].map(j=>f[j]+f[12+j]*f[3]*f[7])
let error=0,orthogonal=0
function measure(label,shell){
 const f=read(label,'ViewFrame'),p=shot(label,'ViewFrame').live
 assert.equal(f[19],0,label)
 const [x,y,z]=origin(f)
 const floor=ground(shell,x,z)
 assert.notEqual(floor,null)
 const limit=max(p.eye_m>=0?p.eye_m:-Infinity,p.tripod_m>=0?floor+p.tripod_m:-Infinity)
 error=max(error,abs(y-limit))
 for(const i of [4,8,12])for(const j of [4,8,12]){
    const product=f[i]*f[j]+f[i+1]*f[j+1]+f[i+2]*f[j+2]
    orthogonal=max(orthogonal,abs(product-(i===j?1:0)))
 }
 const d=hypot(x-f[0],y-f[1],z-f[2])
 assert(abs(d-p.height*p.focal_mm/24)<.0001)
 const clearance=y-floor
 angles.push({label,x,y,z,floor,clearance})
 return f
}
for(let i=0;i<4;i++){
 const f=measure('Datum'+i,control)
 for(let j=0;j<4;j++)assert.deepEqual(measure('Leg'+i+'-'+j,control).slice(0,4),f.slice(0,4))
 measure('Rail'+i,control)
}
for(let j=0;j<6;j++)measure('Pass'+j,read('Pass'+j,'Shell'))
same('Repeat','Leg0-0','ViewFrame')
assert.equal(read('Poles','ViewFrame')[19],3)
assert.equal(read('Outside','ViewFrame')[19],5)
const unready=angles.filter(a=>a.clearance<0)
const snap=read('Packet','ViewFrame'),crumb=read('Packet','CrumbMotes')
const addr=shot('Packet','ViewFrame').live.mark_x-221184
assert.deepEqual(snap.slice(0,3),crumb.slice(addr*8,addr*8+3))
assert.equal(snap[19],0)
assert.equal(read('Grounded','ViewFrame')[19],4)
function total(label){
 const file=resolve(process.env.OUT||'out/sandworm_atlas','tripodproof',shot(label,'ViewFrame').out)
 const rgb=execFileSync('magick',['-limit','thread','1',file,'-depth','8','rgb:-'])
 return rgb.reduce((x,y)=>x+y,0)
}
const area=total('Packet')
assert(area>0&&total('Grounded')===0)
report({error,orthogonal,area,unready,angles})
assert.equal(unready.length,2)
assert(error<.0001&&orthogonal<.000003)
