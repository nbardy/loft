// Compute the loading and loss in physical time with an independent
// reconstruction of the sand. Compare to all 6,144 points on the mantle.
import {tables} from './tables.mjs'
import {bed,forecast,smooth} from './bank.mjs'
import assert from 'node:assert/strict'
const set=process.argv[2]||'fullcoat'
assert(['powderproof','fullcoat'].includes(set))
const {read,shot,same,report}=tables(set)
for(const label of ['Eye','Again'])for(const key of ['BedFilm','FilmState'])same('Portrait',label,key)
for(const key of ['BedFilm','FilmState'])assert(read('Off',key).every(x=>x===0))
const lower=set==='fullcoat'?1632:0
const n=6144+lower
const {exp,floor,abs,max,min}=Math
function profile(label,source,patch=true){
 const data=read(label,'BedFilm'),skin=read(source,'RunoffSurface')
 const ends=lower?read(source,'Ends'):null
 assert.equal(data.length,4*n)
 const field=read(source,patch?'SandPatch':'SandHistory')
 const {live,t}=shot(label,'BedFilm')
 const end=min(7,t),last=Math.ceil((end-1)*24)
 let crossings=0,multiple=0,gapError=0,coatError=0,riseError=0,exposed=0
 let high=0,dusted=0
 for(let i=0;i<n;i++){
    const below=i<lower
    const xyz=below?ends:skin,offset=below?i:i-lower,stride=below?1920:6144
    function gap(j){
       const k=4*(offset+stride*j)
       const x=xyz[k],y=xyz[k+1],z=xyz[k+2]
       const sand=patch?bed(field,24+j,x,z):forecast(field,1+j/24,x,z)
       return y-sand
    }
    let d=gap(0),load=d>0?0:1,up=0,clock=1,count=0
    for(let j=1;j<=last;j++){
       const stop=min(1+j/24,end)
       const next=d+(gap(j)-d)*((stop-clock)*24)
       let split=clock
       if((d<=0)!==(next<=0)){
          split=clock+(stop-clock)*d/(d-next)
          if(next>0){up=split;count++}
       }
       const evolve=(c,dt,z)=>z>0?c*exp(-dt/live.shed_s):1-(1-c)*exp(-dt/.036)
       load=evolve(evolve(load,split-clock,d),stop-split,next)
       d=next;clock=stop
    }
    load*=exp(-(t-end)/live.shed_s)
    const j=i*4
    assert(data[j]>=0&&data[j]<=1)
    if(d>0){
       exposed++
       if(load>.1)dusted++
       high=max(high,load)
    }
    assert.equal(data[j+3],count,label+' @ '+i)
    if(count>1)multiple++
    crossings+=count
    gapError=max(gapError,abs(data[j+2]-d))
    coatError=max(coatError,abs(data[j]-load))
    riseError=max(riseError,abs(data[j+1]-up))
 }
 return {label,t,crossings,multiple,exposed,dusted,high,gapError,coatError,riseError}
}
const cases=['Lifting','Portrait','Short','Late'].map(label=>profile(label,'Portrait'))
cases.push(profile('Ground','Ground',false),profile('Dive','Dive'))
const patch=read('Portrait','BedFilm'),full=read('Portrait','FilmState')
const factor=shot('Portrait','BedFilm').live.dust_coat
const bilerp=(x,y)=>{
 const load=(i,j)=>patch[4*(j*96+i%96)]
 const i=floor(x),j=floor(y)
 const row=k=>(i+1-x)*load(i,k)+(x-i)*load(i+1,k)
 return (j+1-y)*row(j)+(y-j)*row(j+1)
}
let peak=0,verts=0,extended=0
const floorRow=lower?0:85
for(let i=0;i<150721;i++){
 const x=i%241,y=floor(i/241)
 const grain=y>floorRow&&y<400?factor*smooth((y-floorRow)/20)*smooth((400-y)/20)*bilerp(x*.4,(y-floorRow)*.2):0
 if(y<=85&&full[4*i]>.1)extended++
 peak=max(peak,abs(grain-full[4*i]),abs(grain-full[4*i+2]))
 if(full[4*i]>.1)verts++
 if(i<139057&&x===240)assert.equal(full[4*i],full[4*(i-240)])
}
const a=read('Settle','BedFilm'),b=read('Later','BedFilm')
let residual=0
for(let k=0;k<a.length;k+=4)residual=max(residual,abs(b[k]-a[k]*exp(-.311/.45)))
report({cases,peak,verts,residual,extended})
if(lower){
   assert(extended>0)
   if(process.argv[3]){
      const older=tables(process.argv[3])
      for(const {label} of cases){
         const base=older.read(label,'BedFilm')
         assert.equal(base.length,4*6144)
         const now=read(label,'BedFilm').subarray(4*lower)
         assert(base.every((v,i)=>v===now[i]),'changed upper survey '+label)
      }
   }
}
for(const item of cases){
 assert(item.coatError<.0006)
 assert(item.gapError<.0002)
 assert(item.riseError<.0001)
}
assert(cases[1].exposed>1000&&cases[1].dusted>0)
assert(cases[1].dusted>cases[2].dusted)
assert(peak<.0001&&verts>1000&&residual<.00001)
assert(read('Dry','BedFilm').some((v,j)=>j%4===0&&v>0.))
