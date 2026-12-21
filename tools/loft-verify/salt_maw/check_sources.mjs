import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
// Three failure modes can be invisible in a still. A displaced debit,
// a change of channel mid-flight and a stale bank after changing rake.
const root=resolve(process.env.OUT||'out/sandworm_atlas','sourceproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const get=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.webp','.bin')))
function array(i,Type=Float32Array){
 const b=get(i),a=new Type(b.buffer,b.byteOffset,b.length/4)
 assert(a.every(Number.isFinite))
 return a
}
assert(get(0).equals(get(1))&&get(0).equals(get(3)),'Camera, seek or rebuild changed the debit')
assert(!get(0).equals(get(2)),'Changing the opening did not change the debit')
const n=49152,volume=780/n
function weights(i,rake){
 const x=-8+1.5*(i%64-31.5)+31.5,z=1.5*(Math.floor(i/64)-23.5)-1.1
 const theta=Math.atan2(z,x+.000001)
 const extent=1+rake*(.225*Math.sin(3*theta+.45)+.094*Math.cos(7*theta))
 return Math.exp(-.5*(((x-.25*z)/5)**2+(z/3.61)**2)/(extent**2))
}
const distributions=[]
for(const k of [0,2]){
 const {rake}=jobs[k].args.live
 const source=array(k)
 assert.equal(source.length,n*4)
 const count=new Uint32Array(3072)
 const bins=new Uint32Array(n)
 let early=0,latest=0,arrival=0
 for(let i=0;i<n;i++){
  const x=source[i*4],z=source[i*4+1],t=source[i*4+2],duration=source[i*4+3]
  const col=Math.round((x+8)/1.5+31.5),row=Math.round(z/1.5+23.5)
  assert(col>=0&&col<64&&row>=0&&row<48)
  count[row*64+col]++
  const f=(t-7.03)/2.68
  assert(f>=0&&f<=1&&duration>=.589&&duration<1.135)
  bins[Math.floor(f*f*(3-2*f)*n)]++
  early+=Number(t<=8.37)
  latest=Math.max(t,latest)
  arrival=Math.max(t+duration,arrival)
 }
 const raw=Array.from(count,(_,i)=>weights(i,rake))
 const scale=n/raw.reduce((a,b)=>a+b)
 let prefix=0,worst=0,cell=0
 for(let i=0;i<raw.length;i++){
  const e=count[i]-scale*raw[i]
  prefix+=e
  worst=Math.max(worst,Math.abs(prefix))
  cell=Math.max(cell,Math.abs(e))
 }
 const report={rake,volume,early,latest,arrival,maxPrefix:worst,maxCell:cell}
 console.log(report);distributions.push(report)
 assert(bins.every(x=>x===1),'Skipped or duplicated release quantile')
 assert.equal(early,n/2)
 assert(worst<.6&&cell<1.05&&arrival<10.9,'Source distribution mismatch')
}
const src=array(0)
const vec=(f,i,j)=>[0,1,2].map(k=>f[(98304+i)*8+j+k])
const delta=(a,b)=>a.map((x,i)=>x-b[i])
const length=a=>Math.hypot(...a)
const stats=[]
const a=array(4),b=array(5),stationary=array(6)
let shutterError=0,comparisons=0
for(let i=0;i<n;i++){
 const index=(98304+i)*8
 if(a[index+3]===0)continue
 assert.equal(length(delta(vec(a,i,0),vec(stationary,i,0))),0)
 assert.equal(length(vec(stationary,i,4)),0)
 if(b[index+3]===0)continue
 const error=length(delta(delta(vec(a,i,0),vec(b,i,0)),vec(a,i,4)))
 shutterError=Math.max(shutterError,error);comparisons++
}
console.log({shutterError,comparisons})
assert(shutterError<.001&&comparisons>6000,'Shutter and trajectory disagree')
for(const k of [7,8,9,4,10,11,12,13]){
 const f=array(k),{t,live}=jobs[k].args
 let active=0,expected=0,high=-Infinity,up=0,fastest=0,speed=0
 for(let i=0;i<n;i++){
  const age=t-src[4*i+2]
  expected+=Number(age>=0&&age<=src[4*i+3])
  if(f[(98304+i)*8+3]===0)continue
  const point=vec(f,i,0),motion=vec(f,i,4)
  const v=length(motion)/live.shutter
  fastest=Math.max(fastest,v)
  high=Math.max(point[1],high)
  up+=Number(motion[1]>0);speed+=v;active++
 }
 assert(Math.abs(expected-active)<=1,'Unexpected packet birth or death')
 assert(fastest<140,'Impossible velocity, check channel changes')
 stats.push({t,active,m3:active*volume,high:active?high:null,rising:up/Math.max(active,1),speed:speed/Math.max(active,1),fastest})
}
console.table(stats)
assert(stats[3].rising>.55,'The intake did not lift most of the material')
const land=array(15,Uint32Array),bed=array(14)
const cost=[],weightsTotal=Array.from({length:3072},(_,i)=>weights(i,jobs[0].args.live.rake)).reduce((a,b)=>a+b)
for(let j=170;j<=232;j+=5){
 const a=(j/24-7.03)/2.68,b=((j-1)/24-7.03)/2.68
 const demand=780*(a*a*(3-2*a)-b*b*(3-2*b))
 let worst=0,total=0
 for(let i=0;i<3072;i++){
  const cell=j*3072+i
  const debit=2.25*(bed[2*(cell-3072)]-bed[2*cell])+bed[2*cell+1]+land[cell]*1360/100663296
  total+=debit
  worst=Math.max(worst,Math.abs(debit-demand*weights(i,jobs[0].args.live.rake)/weightsTotal))
 }
 cost.push({t:j/24,error:Math.abs(total-demand),worst})
}
console.log('Largest debit residuals',Math.max(...cost.map(c=>c.error)),Math.max(...cost.map(c=>c.worst)))
assert(cost.every(c=>c.error<.002&&c.worst<.0001),'Optical debit and finite volume field disagree')
writeFileSync(resolve(root,'debit.json'),JSON.stringify({distributions,shutterError,stats,cost},null,2))
