import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas','dayproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const num=200322
const bytes=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.webp','.bin')))
function floats(i,n){
 const b=bytes(i)
 const a=new Float32Array(b.buffer.slice(b.byteOffset,b.byteOffset+b.byteLength))
 assert.equal(a.length,(jobs[i].args.live.skiffs===undefined?num:220826)*n)
 assert(a.subarray(num*n).every(v=>v===0),'Inactive survey rig emitted light')
 assert(a.every(Number.isFinite))
 return a
}
const lamps=floats(0,16),first=floats(1,12),second=floats(2,4),through=floats(3,4)
const weak=floats(4,4),strong=floats(5,4)
assert(bytes(6).equals(bytes(7))&&bytes(6).equals(bytes(11)),'Camera or history altered a world-space light')
// The sixth vec4 is the outgoing radiance sampled by the wet surface.
const map=floats(6,24),bare=floats(8,12),off=floats(9,4),point=floats(10,16)
assert(off.every(x=>x===0),'Second field not cleared')
assert(first.every(x=>x>=-1e-6)&&second.every(x=>x>=-1e-6)&&map.every(x=>x>=-1e-6))
const key={...jobs[0].args.live}
const d=[Math.cos(key.sun)*Math.cos(key.altitude),Math.sin(key.altitude),-Math.sin(key.sun)*Math.cos(key.altitude)]
const perp=(1+Math.cos(key.sun_disc))*.5
let active=0,ledgerError=0,maxCos=0,lit=0,trans=0,maxTrans=0,zeroth=0
const maxima=[0,0,0],next=[0,0,0],reflectance=[0,0,0]
const totals={}
for(let i=0;i<num;i++){
 const p=i*16,a=i*12,j=i*4
 assert(bare[a+11]===0&&bare[a+8]===0&&bare[a+9]===0&&bare[a+10]===0,'Isolated mesh received ground light')
 if(lamps[p+7]===0)continue
 active++
 const cosine=d[0]*lamps[p+4]+d[1]*lamps[p+5]+d[2]*lamps[p+6]
 const litPart=lamps[p+11],full=lamps[p+15]
 maxCos=Math.max(maxCos,Math.abs(point[p+15]-Math.max(0,cosine)))
 assert(litPart>=0&&litPart<1.000001&&litPart<=full+1e-5)
 if(cosine>.999){
    zeroth++
    assert(Math.abs(full-perp)<.003,'Disk integral on a nearly perpendicular normal')
 }
 if(litPart>0)lit++
 ledgerError=Math.max(ledgerError,Math.abs(first[a+3]+first[a+7]+first[a+11]-1))
 if(through[j]>0){
   trans++
   maxTrans=Math.max(maxTrans,through[j])
   assert(i<139057&&through[j+3]>.035&&through[j+3]<10.01)
   assert(through[j]>=through[j+1]&&through[j+1]>=through[j+2]&&through[j]<=1)
 }
 for(let c=0;c<3;c++){
   assert(weak[j+c]>=through[j+c]&&strong[j+c]<=through[j+c],'Absorption raised transmission')
   const total=first[a+c]+first[a+c+4]+first[a+c+8]
   maxima[c]=Math.max(maxima[c],total)
   next[c]=Math.max(next[c],second[j+c])
   reflectance[c]=Math.max(reflectance[c],lamps[p+8+c])
 }
 const row=Math.floor(i/241)
 const label=i>=150721?'dune':i>=139057?'enamel':row<400?'exterior':row<=416?'lip':row<=476?'gum':'deep'
 const t=totals[label]??={n:0,sky:0,wall:0,sand:0,twice:0,sun:0,through:0,open:0}
 t.n++
 t.sky+=first[a];t.wall+=first[a+4];t.sand+=first[a+8];t.twice+=second[j]
 t.sun+=litPart;t.through+=through[j];t.open+=first[a+3]
}
for(const t of Object.values(totals))for(const k of Object.keys(t))if(k!=='n')t[k]=Number((t[k]/t.n).toFixed(6))
const report={active,lit,trans,maxTrans,ledgerError,maxCos,zeroth,reflectance,maxima,next,totals}
console.log(JSON.stringify(report,null,2))
assert(active>180000&&lit>30000&&trans>300&&zeroth>0)
assert(ledgerError<1e-6&&maxCos<.00001)
assert(totals.deep.open<totals.lip.open&&totals.enamel.through===0)
for(let c=0;c<3;c++)assert(next[c]<=maxima[c]*reflectance[c]+1e-6,'Unbounded reflected energy')
writeFileSync(resolve(root,'energy.json'),JSON.stringify(report,null,2))
