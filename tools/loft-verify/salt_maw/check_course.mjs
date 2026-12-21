import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,same,shot,report}=tables('courseproof')
for(const label of ['Previous','Main','Light','NoMist','Lens','Half','Late','Last','End','Dive','Again'])assert(read(label,'Passage').every(Number.isFinite))
for(const f of ['AirGrains','Passage'])for(const label of ['Light','Lens','Again'])same('Main',label,f)
for(const f of ['DustDensity','Passage'])same('Main','NoMist',f)
same('Main','Light','DustDensity')
same('Again','Main','Channels')
same('Main','Raw','Sources')
same('Main','Raw','SandPatch')
for(const label of ['Raw','Dive','End'])assert(read(label,'Passage').every(x=>x===0))
const N=49152
const channels=read('Main','Channels')
const source=read('Main','Sources')
assert(channels.length===12*145*41*3&&channels.every(Number.isFinite))
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const sub=(a,b)=>a.map((x,i)=>x-b[i])
const dist=(a,b)=>Math.hypot(...sub(a,b))
const point=(f,k)=>[f[k],f[k+1],f[k+2]]
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a]
const {abs,min,max,hypot}=Math
function sideSlice(t,j){
  const k=Math.round((t-7)*24)*123*12+j*36
  return {o:point(channels,k),u:point(channels,k+4),v:point(channels,k+8)}
}
let basis=0,narrow=20
for(let i=0;i<channels.length;i+=12){
  const u=point(channels,i+4),v=point(channels,i+8)
  basis=max(basis,abs(dot(u,v)),abs(dot(u,u)-1),abs(dot(v,v)-1))
  narrow=min(narrow,channels[i+7])
}
// A geometric check independent of the angular gauge. Section the rendered
// return surface with planes through the spine, then count ray crossings.
function polygon(f,{o,u,v}){
 const n=cross(v,u)
 const out=[]
 for(let col=0;col<240;col++){
    const at=row=>sub(point(f,8*(241*row+col)),o)
    let a=at(576),y=dot(n,a)
    for(let row=575;row>=416;row--){
       const b=at(row),z=dot(n,b)
       if(z>=0&&y<=0){
         const x=-y/(z-y)
         const p=a.map((c,i)=>c+x*(b[i]-c))
         out.push([dot(p,u),dot(p,v)])
         break
       }
       y=z;a=b
    }
 }
 assert.equal(out.length,240)
 return out
}
function contains(ring,x,y){
 let hit=false
 let a=ring.at(-1)
 for(const b of ring){
   if((b[1]>y)!==(a[1]>y)&&x<(a[0]-b[0])*(y-b[1])/(a[1]-b[1])+b[0])hit=!hit
   a=b
 }
 return hit
}
function hash(x){
  let h=x^(x>>>16);h=Math.imul(h,0x7feb352d);h^=h>>>15;h=Math.imul(h,0x846ca68b)
  return (h^(h>>>16))>>>8
}
const main=read('Main','Passage')
const previous=read('Previous','Passage')
const last=read('Previous','AirGrains')
function samples(label){
 const {t,live}=shot(label,'Passage')
 const a=read(label,'Passage'),b=read(label,'AirGrains')
 const sectors=[0,0,0]
 let total=0,crossed=0,inner=0,escaped=0,station=0,worst=0,speed=0,secants=0,clamp=0,sameLane=0
 const sections=new Map()
 if(label==='Main'||label==='Late'){
   const shell=read(label,'Shell')
   for(let j=14;j<=40;j++){
      const basis=sideSlice(t,j)
      sections.set(j,{...basis,section:polygon(shell,basis)})
   }
 }
 for(let j=0;j<N;j++){
    const k=j*4,i=8*(j+98304)
    const age=t-source[k+2],phase=age-source[k+3],path=-phase*live.throat_mps
    const guided=hash(j+98304+188479)/16777216<live.siphon
    const through=guided&&age>=0&&path>=-16
    const lane=a[k]
    assert.equal(lane>0,through,label+' route '+j)
    assert.equal(b[i+3]>0,age>=0&&path>=(guided?-16:0),label+' lifetime '+j)
    if(!through)continue
    assert(lane>=1&&lane<=3&&Number.isInteger(lane))
    const s=2+(phase<0?4*Math.tanh(path/4):path)
    sectors[lane-1]++;total++
    station=max(station,abs(s-a[k+1]))
    clamp=max(clamp,a[k+3])
    if(phase>=0)crossed++
    if(previous[k]>0&&label==='Main'){
      assert.equal(lane,previous[k])
      const p=point(b,i),q=point(last,i),d=point(b,i+4)
      worst=max(worst,dist(sub(p,d),q))
      secants++
      if(previous[k+2]>=1)speed=max(speed,abs(previous[k+1]-a[k+1]-live.shutter*live.throat_mps))
    }
    if(main[k]>0){assert.equal(lane,main[k]);sameLane++}
    if(sections.size&&s<=-1){
       const slice=sections.get(Math.round((6-s)*2))
       const p=sub(point(b,i),slice.o)
       const x=dot(p,slice.u),y=dot(p,slice.v)
       if(!contains(slice.section,x,y))escaped++
       inner++
    }
 }
 return {label,total,sectors,crossed,inner,escaped,station,worst,speed,secants,clamp,sameLane,m3:total*780/N}
}
const checks=['Main','Previous','Late','Last','End','Half'].map(samples)
const vol=(label,name)=>read(label,name,Uint32Array).subarray(491520,983040)
const sum=a=>a.reduce((s,x)=>s+x,0)/1048576
const illuminated=read('Main','HazeField',Uint32Array)
const powder=read('Light','HazeField',Uint32Array)
const clear=read('NoMist','HazeField',Uint32Array)
let beam=0,opaque=0
for(let k=2*491520;k<4*491520;k+=2){
  if(illuminated[k+1]!==powder[k+1]||clear[k+1]!==powder[k+1])beam++
  if(clear[k])opaque++
}
const volume=sum(vol('Main','DustDensity')),visible=sum(vol('Main','Pebbles')),dust=sum(vol('Light','Pebbles'))
same('Silent','NoMist','Passage')
same('Silent','NoMist','Pebbles')
const silent=vol('Silent','DustDensity')
const resolved=vol('NoMist','Pebbles')
let excess=0,mist=0
const held=read('Silent','HazeField',Uint32Array)
for(let i=0;i<silent.length;i++){
   if(resolved[i]!==silent[i])excess++
   if(held[2*(i+491520)])mist++
}
const stream=sum(silent)
const hops=volume-stream
report({checks,basis,narrow,volume,visible,dust,beam,opaque,excess,mist,stream,hops})
assert(basis<.0001&&narrow>0)
for(const c of checks)assert(c.station<.0001&&c.escaped===0&&c.clamp<.97)
assert(checks[0].inner>3000&&checks[0].secants>10000&&checks[0].speed<.00004&&checks[0].worst<.001)
assert(checks[3].crossed>0&&checks[4].total===0)
assert(beam===0&&opaque>0&&hops>0&&dust===0&&stream>100&&Math.abs(visible/stream-.56)<.0002)
assert(excess===0&&mist===0&&stream<=checks[0].m3+.03)
