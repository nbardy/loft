// Rebuild the debit in integer units from the material vertices alone.
// Compare the chart against deployed geometry and every receiving tick
// against the change in total height, including exports at the edges.
import {tables} from './tables.mjs'
import {bed,smooth} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('surgeproof')
const {abs,exp,hypot,min,max,floor,round,ceil,sqrt,imul,fround}=Math
const cells=3072,count=49152,quanta=1360/100663296
const trials=['New','Flat','Steep']
for(const f of ['Pierce','Flights','SandPatch','LandingGrid'])same('New','Again',f)
for(const f of ['Pierce','Flights','Scour'])same('New','Lens',f)
for(const f of ['Scour','Pierce'])for(const tag of ['Old','Feed'])assert(read(tag,f).every(x=>x===0))
const old=read('Old','Flights')
function hash_u(x) {
 let a=imul(x^(x>>>16),0x7feb352d)
 a=imul(a^(a>>>15),0x846ca68b)
 return (a^(a>>>16))>>>0
}
const rnd=x=>(hash_u(x)>>>8)/16777216
// WGSL rounds cell coordinates in single precision, ties to even.
// At the low arch the second coordinate of packet 36136 is 21.5
// after conversion but 21.49999956 in a double-precision projection.
function cell(x){
 const a=fround(x),b=floor(a)
 return a-b===.5?b+(b&1):round(a)
}
function height(a,t,x,z){
 const n=min(floor(t*24),311),u=t*24-n
 return (1-u)*bed(a,n,x,z)+u*bed(a,n+1,x,z)
}
const loaded=read('New','SandPatch')
function survey(tag){
 const f=read(tag,'Flights'),p=read(tag,'Pierce'),bank=read(tag,'Scour')
 const u=new Uint32Array(bank.buffer,bank.byteOffset,bank.length)
 const {live:l}=shot(tag,'Flights')
 const debits=new Uint32Array(bank.length/2)
 const deep=tag==='New'
 assert.equal(p.length,23040*12)
 assert(p.every(Number.isFinite)&&f.every(Number.isFinite))
 if(deep)assert(f.subarray(0,98304*12).every((v,i)=>v===old[i]))
 let first=13,last=0,rim=0,cut=0,rel=0,missed=0,closing=0
 let launch=0,impact=0,delay=0,apex=0,locked=0,departure=0,arrival=0
 const drift=[]
 for(let i=0;i<23040;i++){
    const j=12*i,t=p[j+3],row=p[j+9],x=p[j],z=p[j+2]
    if(p[j+8]<0){missed++;continue}
    assert(row===408-floor(i/240)&&p[j+10]>0&&p[j+11]<=0)
    assert(t>=p[j+8]/24-.000001&&t<=(p[j+8]+1)/24+.000001)
    cut=max(cut,abs(p[j+1]-height(bank,t,x,z)))
    closing=max(closing,p[j+7])
    first=min(first,t);last=max(last,t)
    if(i<240)rim=max(rim,t)
    if(deep)drift.push(abs(p[j+1]-height(loaded,t,x,z)))
 }
 drift.sort((a,b)=>a-b)
 for(let i=0;i<count;i++){
    const j=(98304+i)*12,k=floor((15*i+7)/32)*12
    const time=f[j+3],age=f[j+7],x=f[j],y=f[j+1],z=f[j+2]
    if(!f[j+9]){locked++;continue}
    assert.equal(f[j+9],4);assert.equal(f[j+10],7)
    assert(time===p[k+3]&&time===f[j+8]&&age>0)
    const s=sqrt(.032+.968*rnd(hash_u(i+71435)+2))
    const a=-31.5+s*(p[k]+31.5),b=1.1+s*(p[k+2]-1.1)
    const m=cell((a+8)/1.5+31.5),n=cell(b/1.5+23.5)
    assert(m>=0&&m<64&&n>=0&&n<48)
    const tick=ceil(fround(time*24))
    debits[tick*cells+64*n+m]+=1024
    const w=age-1.6*(1-exp(-age/1.6))
    const ex=x+age*f[j+4]+w*l.wind_x
    const ey=y+age*(f[j+5]-4.905*age)
    const ez=z+age*f[j+6]+w*l.wind_z
    const t=time+age
    delay=max(delay,t)
    const h=height(bank,time,x,z)
    launch=max(launch,abs(y-h-.041))
    impact=max(impact,abs(ey-height(bank,t,ex,ez)),abs(f[j+11]))
    if(deep){
       departure=max(departure,abs(height(loaded,time,x,z)-h))
       arrival=max(arrival,abs(ey-height(loaded,t,ex,ez)))
    }
    apex=max(apex,y+f[j+5]**2/19.62)
    const rho=hypot(x+31.5,z-1.1)
    rel=max(rel,hypot(x-p[k],z-p[k+2]))
    assert(rho>0)
 }
 let units=0
 for(let i=0;i<debits.length;i++){
    assert.equal(u[i*2+1],debits[i],tag+' debit '+i)
    units+=debits[i]
 }
 return {tag,first,rim,last,cut,closing,locked,missed,launch,impact,delay,apex,rel,units,
   medianShift:drift[11520],p95Shift:drift[21888],departure,arrival}
}
const cases=trials.map(survey)
const p=read('New','Pierce')
const meshes=[160,171,187].map(tick=>{
 const a=read('Tick'+tick,'Shell'),b=read('Tick'+(tick+1),'Shell')
 let position=0,velocity=0,hits=0
 for(let i=0;i<23040;i++){
    const k=i*12
    if(p[k+8]!==tick)continue
    hits++
    const j=(i%240+241*p[k+9])*8
    const phase=p[k+3]*24-tick
    for(let m=0;m<3;m++){
       position=max(position,abs((1-phase)*a[j+m]+phase*b[j+m]-p[k+m]))
       velocity=max(velocity,abs(24*(b[j+m]-a[j+m])-p[k+4+m]))
    }
 }
 return {tick,hits,position,velocity}
})
const ledger=read('New','LandingGrid',Uint32Array),scour=read('New','Scour',Uint32Array)
let returned=0,lost=0,excavated=0,error=0
let rise=0,drop=0
const frames=[]
for(let j=0;j<=312;j++){
 let sum=0
 for(let i=j*cells;i<(j+1)*cells;i++){
    returned+=ledger[i]
    excavated+=scour[2*i+1]
    sum+=loaded[2*i]*2.25
    rise=max(rise,loaded[2*i]);drop=min(drop,loaded[2*i])
 }
 const t=j/24
 lost+=ledger[961536+j]
 const offset=960*(smooth((t-.05)/1.35)-smooth((t-8.02)/4.51))
 const expelled=1360*smooth((t-1)/1.28)+excavated*quanta
 const expected=offset-expelled+returned*quanta
 error=max(error,abs(expected-sum))
 frames.push({t,sum,offset,expelled,air:expelled-(lost+returned)*quanta,lost:lost*quanta})
}
const coarse=read('New','Pebbles',Uint32Array),wall=read('New','DustDensity',Uint32Array)
const grains=read('New','AirGrains')
let cloud=0,resolved=0,visible=0
for(let i=491520;i<983040;i++){
    assert(coarse[i]<=wall[i])
    cloud+=wall[i]/1048576
    resolved+=coarse[i]/1048576
}
for(let i=98304;i<147456;i++)if(grains[8*i+3]>0)visible++
report({cases,meshes,returned,lost,excavated,error,rise,drop,cloud,resolved,visible,frames})
for(const c of cases){
    assert.equal(c.units,50331648)
    assert(!c.locked&&!c.missed&&c.rim-c.first>.25&&c.last-c.first>1)
    assert(c.delay<13&&c.cut<.001&&c.impact<.001&&c.launch<.001)
}
assert.equal(returned+lost,150994944)
assert(error<.003&&meshes.every(m=>m.hits>0&&m.position<.001&&m.velocity<.001))
assert(visible>0&&resolved>0&&cloud>=resolved)
