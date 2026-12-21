// Follow the same numbered grains through the cut. Compare the rendered
// trajectories with a double precision flight and every receipt with a
// reconstructed 8 Hz grid. The drying film has its own continuous clock.
import {tables} from './tables.mjs'
import {bed} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('rainproof')
const {min,max,exp,expm1,abs,ceil,round}=Math
const Q=2**24,cells=3072,ticks=320
const {wind_x,wind_z}=shot('Main','Rain').live
const wind=[wind_x,0,wind_z]
for(const f of ['LateGrid','LateBed','Rain'])same('Main','Again',f)
for(const f of ['LateGrid','LateBed'])assert(read('Dive',f).every(x=>x===0))
assert(read('Dive','Rain').every((x,i)=>x===(i%4===2?-4:0)))
const grid=read('Main','LateGrid',Uint32Array)
const ground=read('Main','LateBed')
const frozen=read('Main','SandPatch')
const original=read('Main','Flakes'),rain=read('Main','Rain')
const plan=new Uint32Array(cells*ticks)
const initial=read('Main','Shell'),end=read('End','Shell')
assert.equal(grid.length,cells*ticks)
assert.equal(ground.length,2*cells*(ticks+1))
assert(ground.every(Number.isFinite))
assert(ground.subarray(0,2*cells).every(x=>x===0))
let body=0,geology=0
for(let j=0;j<150721*8;j++)body=max(body,abs(initial[j]-end[j]))
for(let j=150721*8+1;j<200322*8;j+=8)geology=max(geology,abs(initial[j]-end[j]))
let peak=0,loss=0
const wet=read('Main','FilmState'),dry=read('End','FilmState')
for(let j=0;j<wet.length;j+=4){
    peak=max(peak,wet[j])
    loss=max(loss,dry[j])
}
function path(a,i,t){
 const tau=a[i+10]
 const q=-tau*expm1(-t/tau)
 return wind.map((w,j)=>{
    const limit=w-(j===1?9.81*tau:0)
    return a[i+j]+limit*t+(a[i+4+j]-limit)*q
 })
}
function inspect(a,r,exact){
 const tally={lift:0,previous:0,air13:0,held13:0,bank:0,external:0,air53:0,held53:0,below:0}
 let impact=0,timing=0,last=13
 assert(a.every(Number.isFinite)&&r.every(Number.isFinite))
 for(let k=0;k<a.length;k+=12){
    const n=a[k+9],l=k/3,t=a[k+3],receipt=r[l+2],age=r[l+1],time=r[l]
    tally.lift+=n
    if(!n||a[k+11]>-2){
       assert.equal(receipt,-4)
       tally.previous+=n
       continue
    }
    if(a[k+11]===-3)tally.held13+=n
    else tally.air13+=n
    if(receipt===-3){assert(t>=53);tally.held53+=n;continue}
    if(receipt===-2){assert(t<53);tally.air53+=n;continue}
    assert(time>=13-1e-6&&time<=53&&age>=0)
    last=max(last,time)
    timing=max(timing,abs(t+age-time))
    const [x,y,z]=path(a,k,age)
    if(age<=max(0,13-t)+1.e-6)tally.below+=n
    else if(exact)impact=max(impact,abs(y-bed(frozen,312,x,z)),abs(r[l+3]))
    const i=round((x+8)/1.5+31.5),j=round(z/1.5+23.5)
    if(i<0||j<0||i>=64||j>=48){
       assert.equal(receipt,-1)
       tally.external+=n
    }else{
       const tick=max(1,ceil(8*(time-13)))
       assert.equal(receipt,(tick-1)*cells+i+64*j)
       if(exact)plan[receipt]+=n
       tally.bank+=n
    }
 }
 assert.equal(tally.previous+tally.air13+tally.held13,tally.lift)
 assert.equal(tally.bank+tally.external+tally.air53+tally.held53,tally.air13+tally.held13)
 for(const key in tally)tally[key]/=Q
 return {...tally,impact,timing,last}
}
const main=inspect(original,rain,true)
const slow=inspect(read('Slow','Flakes'),read('Slow','Rain'),false)
let addition=0,volumeError=0,transport=0,shift=0
for(let tick=1;tick<=ticks;tick++){
 let sum=0,slide=0
 for(let cell=0;cell<cells;cell++){
    const i=cells*(tick-1)+cell
    assert.equal(grid[i],plan[i])
    addition+=grid[i]
    const j=2*(i+cells)
    sum+=ground[j]*2.25
    shift=max(shift,abs(ground[j]))
    slide+=ground[j+1]
 }
 volumeError=max(volumeError,abs(sum-addition/Q))
 transport=max(transport,abs(slide))
}
assert.equal(addition/Q,main.bank)
let delta=0
function survey(label){
 const v=read(label,'CrumbMotes')
 const {t,live}=shot(label,'CrumbMotes')
 assert.equal(v.length,(live.skiffs===undefined?122880:141312)*8)
 assert(v.subarray(122880*8).every(x=>x===0),'Uncrewed exposure has a wake')
 let held=0,flying=0,bank=0,external=0,up=0
 for(let i=0;i<122880*8;i+=8){
    const j=3*i/2,k=i/2,age=t-original[j+3],units=original[j+9]
    const old=original[j+11]>-2
    const receipt=old?original[j+11]:rain[k+2]
    let expected=0
    if(age<0)held+=units
    else if(old||(rain[k+1]>=0&&age>=rain[k+1])){
        if(receipt===-1)external+=units
        else bank+=units
    }else if(units){
        expected=units/Q
        flying+=units
        if(v[i+5]>0)up+=units
        const p=path(original,j,age),q=path(original,j,max(0,age-live.shutter))
        for(let a=0;a<3;a++)delta=max(delta,abs(p[a]-v[i+a]),abs(q[a]-v[i+a]+v[i+4+a]))
    }
    assert.equal(v[i+3],expected)
 }
 assert.equal((held+flying+bank+external)/Q,main.lift)
 return {t,held:held/Q,air:flying/Q,up:up/Q,landed:bank/Q,outside:external/Q}
}
const frames=['Main','Later','Falling','Long','End'].map(survey)
const stats={main,slow,volumeError,transport,body,shift,geology,peak,loss,delta,frames}
report(stats)
assert.equal(main.air53+main.held53,0)
assert(slow.held53>0&&main.air13>main.held13&&main.bank>0)
assert(main.impact<.001&&main.timing<.000004&&delta<.0002)
assert(volumeError<.001&&transport<.0001&&shift>0&&geology>0)
assert(peak>0&&loss<.0001&&body===0)
