// Hold the crossing to three rules. Each shoe meets the triangle
// directly below it, the mast stays rigid, all triangles cast shadows.
import {tables} from './tables.mjs'
import {ground} from './framing.mjs'
import assert from 'node:assert/strict'
const {read,shot,report,same}=tables('fleetproof')
const {abs,max,hypot}=Math
const head=209162,stations=3888
let contact=0,points=0,rigid=0,length=0,seam=0,coincident=0
const norm=(a,b)=>hypot(...a.map((x,k)=>x-b[k]))
for(const label of ['First','Alone','Second','Leeward','Home','Single']){
 const shell=read(label,'Shell')
 assert(shell.length===220826*8&&shell.every(Number.isFinite))
 const f=read(label,'Rigs')
 const {live:p,t}=shot(label,'Shell')
 assert.equal(f.length,96)
 for(let i=0;i<3;i++){
    const base=8*(head+i*stations)
    const start=i*32
    if(i>=p.skiffs){
       assert(f.slice(start,start+32).every(v=>v===0))
       assert(shell.subarray(base,base+stations*8).every(v=>v===0))
       continue
    }
    const xyz=(j,u,v)=>Array.from(shell.subarray(base+8*(j*81+u+v*9),base+8*(j*81+u+v*9)+3))
    for(let j=0;j<3;j++){
       const [x,y,z]=xyz(j,4,4)
       const bed=ground(shell,x,z)
       contact=max(contact,abs(y+.019-bed));points++
       const b=start+16+4*j
       coincident=max(coincident,norm([x,y+.019,z],f.slice(b,b+3)))
    }
    const stern=xyz(12,0,0),bow=xyz(12,0,8),a=xyz(12,4,0),b=xyz(12,4,8)
    const mean=(u,v)=>u.map((x,k)=>.5*(x+v[k]))
    rigid=max(rigid,abs(norm(mean(stern,a),mean(bow,b))-hypot(.853-.32,4.517-.526,.196-.092)))
    for(let k=0;k<=8;k++)for(const [j,m] of [[15,16],[17,18],[27,28]]){
        seam=max(seam,norm(xyz(j,8,k),xyz(m,0,k)))
    }
    for(let k=0;k<=8;k++)for(const [j,m] of [[15,17],[16,18],[19,20]]){
        seam=max(seam,norm(xyz(j,k,8),xyz(m,k,0)))
    }
    const pos=p.skiff_mps*(t-4)-[0,1,1.81][i]*p.skiff_spacing
    const side=[0,.23,-.46][i]*p.skiff_spacing
    const c=Math.cos(p.skiff_heading),s=Math.sin(p.skiff_heading)
    length=max(length,hypot(p.skiff_x+pos*c-side*s-f[start],p.skiff_z+pos*s+side*c-f[start+2]))
 }
}
same('First','Home','Shell')
same('First','Home','Rigs')
const tree=read('First','QuadBvh',Uint32Array)
const shell=read('First','Shell',Uint32Array)
const slots=Array(9216).fill(0)
let faces=0
for(let n=39168;n<41472;n++){
 const leaf=65536+n,a=4*(2*leaf-1)
 const row=tree[a+3]-0x80000000
 assert(row===262144+24*n&&tree[a+7]===8)
 for(let j=0;j<4;j++){
   const v=4*(row+6*j),first=tree[v+3]
   const d=first-head
   assert(d>=0&&d<11664&&d%9<8&&d%81<72)
   slots[Math.floor(d/81)*64+8*Math.floor((d%81)/9)+d%9]++
   for(const [k,delta] of [0,1,9,1,10,9].entries()){
     const id=first+delta
     assert(tree[v+4*k+3]===id)
     for(let x=0;x<3;x++)assert.equal(tree[v+4*k+x],shell[id*8+x])
   }
   faces+=2
 }
}
assert(slots.every(x=>x===1))
const full=read('First','SurfaceMap'),none=read('Alone','SurfaceMap')
let dimmed=0,peak=0
for(let i=150721;i<200322;i++){
 const gap=none[24*i+11]-full[24*i+11]
 if(gap>.005)dimmed++
 peak=max(peak,gap)
}
assert(none.subarray(200322*24).every(x=>x===0))
report({faces,contact,coincident,points,rigid,length,seam,dimmed,peak})
assert(contact<.0001&&coincident<.0001&&length<.0001&&seam<.0001&&rigid<.0001)
assert(faces===18432&&dimmed>2&&peak>.01)
