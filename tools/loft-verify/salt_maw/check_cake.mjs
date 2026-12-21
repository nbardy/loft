// Track mass from a material address back to its donor cell. Compare
// every projectile with continuous drag and both ends of the shutter.
import {tables} from './tables.mjs'
import {bed} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,same,report,shot}=tables('cakeproof')
const {abs,exp,expm1,ceil,floor,round,min,max}=Math
for(const f of ['Flakes','SandPatch','CrumbMotes','CrumbGrid'])same('Main','Again',f)
for(const f of ['Flakes','CrumbMotes'])same('Main','Lens',f)
for(const f of ['Flakes','DustDensity','Pebbles'])same('Main','Close',f)
same('None','Main','Touch')
for(const id of ['None','Dive','Disabled'])assert(read(id,'Flakes').every(x=>x===0))
for(const f of ['CrumbGrid','CrumbMotes'])assert(read('None',f).every(x=>x===0))
const data=read('Main','Flakes'),h=read('Main','Harvest')
const grid=read('Main','CrumbGrid',Int32Array)
const patch=read('None','SandPatch'),coated=read('Main','SandPatch')
const l=shot('Main','Flakes').live
const weather=[l.wind_x,0,l.wind_z],Q=2**24
const exact=new Int32Array(grid.length)
const slow=read('Slow','Flakes')
const deposits=read('Main','Pebbles',Uint32Array)
const wall=read('Main','DustDensity',Uint32Array)
let pending=0,external=0,land=0,cling=0,budget=0,skipped=0,late=0,clods=0
let impact=0,error=0,delta=0,high=0,shift=0,miss=0,rift=0,dirty=0
const flights=[]
function path(k,t){
 const tau=data[k+10]
 const q=-tau*expm1(-t/tau)
 return weather.map((w,j)=>{
    const terminal=w-(j===1?9.81*tau:0)
    return data[k+j]+terminal*t+(data[k+4+j]-terminal)*q
 })
}
function height(f,t,x,z){
 const j=min(311,floor(t*24)),u=t*24-j
 return (1-u)*bed(f,j,x,z)+u*bed(f,j+1,x,z)
}
assert(data.every(Number.isFinite)&&h.every(Number.isFinite))
assert.equal(data.length,122880*12)
for(let j=0;j<30720;j++){
 const source=h[j*4],volume=h[j*4+1],wet=h[j*4+2]
 budget+=volume
 exact[source]-=volume
 let remaining=volume
 for(let i=0;i<4;i++){
    const k=12*(4*j+i)
    const units=data[k+9],t=data[k+3],dt=data[k+7],row=data[k+11]
    assert.equal(units,floor((volume+3-i)/4))
    remaining-=units
    if(!units)continue
    clods++
    assert.equal(data[k+8],source)
    const elapsed=t-floor(source/3072)/24-.25
    const u=exp(-elapsed/(3*l.dry_s))
    const survival=u*(1+.5*wet*(1-u*u))
    miss=max(miss,i/4-survival,survival-(i+1)/4)
    if(row===-3){assert(t>=13);cling+=units;continue}
    flights.push(k)
    if(row===-2){assert(dt<0);pending+=units;continue}
    assert(dt>=0)
    const [x,y,z]=path(k,dt)
    const cellX=round((x+8)/1.5+31.5),cellZ=round(z/1.5+23.5)
    if(dt>0){
       impact=max(impact,abs(y-height(patch,t+dt,x,z)))
       rift=max(rift,abs(y-height(coated,t+dt,x,z)))
    }else skipped+=units
    const step=min(312,ceil(Math.fround(Math.fround(t+dt)*24)))
    if(row===-1){
        assert(cellX<0||cellZ<0||cellX>=64||cellZ>=48)
        external+=units
    }else{
        assert.equal(floor(row/3072),step)
        assert.equal(row%3072,cellX+64*cellZ)
        land+=units
        exact[row]+=units
    }
 }
 assert.equal(remaining,0)
}
for(let i=0;i<slow.length;i+=12)if(slow[i+11]===-3)late+=slow[i+9]
assert(late>cling&&budget>0)
assert.equal(pending+external+land+cling,budget)
let residue=0
for(let tick=0;tick<313;tick++){
 let difference=0
 for(let i=3072*tick;i<(tick+1)*3072;i++){
    assert.equal(grid[i],exact[i])
    residue+=grid[i]
    const value=coated[i*2]-patch[i*2]
    difference+=value*2.25
    shift=max(shift,abs(value))
 }
 error=max(error,abs(difference-residue/Q))
}
assert.equal(residue,land-budget)
function picture(label){
 const f=read(label,'CrumbMotes')
 const {t,live}=shot(label,'CrumbMotes')
 let up=0,down=0,total=0,expected=0
 for(let j=0;j<f.length;j+=8)if(f[j+3]>0)total++
 for(const k of flights){
    const age=t-data[k+3]
    if(age<0||data[k+7]>=0&&age>=data[k+7])continue
    expected++
    const j=k*2/3
    const p=path(k,age),q=path(k,max(0,age-live.shutter))
    high=max(high,p[1])
    assert.equal(f[j+3],data[k+9]/Q)
    for(let a=0;a<3;a++)delta=max(delta,abs(p[a]-f[j+a]),abs(q[a]-f[j+a]+f[j+4+a]))
    if(f[j+5]>0)up+=f[j+3];else down+=f[j+3]
 }
 assert.equal(total,expected)
 return {label,t,total,up,down}
}
const images=['Rise','Main','Dusk'].map(picture)
for(let j=491520;j<983040;j++){
 assert(deposits[j]<=wall[j])
 dirty+=deposits[j]/1048576
}
const volumes={lift:budget/Q,returned:land/Q,airborne:pending/Q,held:cling/Q,outside:external/Q,insideAtBirth:skipped/Q,slower:late/Q}
report({clods,miss,error,impact,rift,shift,high,delta,dirty,volumes,images})
assert(miss<.00005&&impact<.001&&delta<.0002&&error<.0004)
assert(images.some(x=>x.up>0&&x.down>0)&&dirty>0)
