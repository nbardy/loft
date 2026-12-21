// Independent transfer-matrix solution of the two counter-propagating
// fluxes. This tests each face and the return from the gum, including
// whether the asymmetric reflection is used on the correct side.
import {tables} from './tables.mjs'
import {jobs} from './vellum.mjs'
import {smooth,limit} from './shell_faces.mjs'
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {abs,sqrt,sin,asin,sinh,cosh,floor,max,min}=Math
const base=resolve(process.env.OUT||'out/sandworm_atlas')
const home=resolve(base,'veneerproof')
const list=jobs('veneerproof')
const log=JSON.parse(readFileSync(resolve(home,'manifest.json')))
const data=new Map()
for(const [i,p] of list.entries()){
   const {label,args}=log[i]
   assert.equal(p.label,label)
   assert.equal(args.out,p.id+p.ext)
   for(const [key,v] of Object.entries(p.live))assert.equal(v,args.live[key],key)
   data.set(label,execFileSync('magick',['-limit','thread','1',resolve(home,args.out),'-depth','8','rgb:-']))
}
const get=(name,ch)=>data.get(name+' '+ch)
// Render tools/loft-verify/half_chart.loft on the same adapter. In
// particular the codes 2, 6 and 10 can span twice the usual interval.
const {bins}=JSON.parse(readFileSync(resolve(base,'checks/half-chart.json')))
const linear=bins.map(({lo,hi})=>(lo+hi)/2)
const outside=(c,lo,hi=lo)=>max(0,lo-bins[c].hi,bins[c].lo-hi)
function layer(k,g,d){
   const q=sqrt(k*(k+2*g)),u=sinh(q*d)/q,c=cosh(q*d)
   return [c+(k+g)*u,-g*u,g*u,c-(k+g)*u]
}
function solve(h,calcium,f,ground,i){
   const v=.62+.81*calcium
   const [a,b,c,d]=layer([.385,1.49,5.68][i],v*[5.7,5.1,3.9][i],h*(1-f))
   const [e,j,k,l]=layer([.974,5.7,16.8][i],v*[4.19,2.97,2.21][i],h*f)
   const A=a*e+b*k,B=a*j+b*l,C=c*e+d*k,D=c*j+d*l
   // Last entry is a negative control. It makes the mistake of using
   // front reflection for a ray which comes from the tooth socket.
   return [C/A,1/A,1/(A+B*ground),-B/A,(C+D*ground)/(A+B*ground),1/(A-C*ground)]
}
function point(y,age){
   const old=.5+smooth(.041,.35,age)*(1-smooth(.71,.987,age))*(smooth(.28,.86,age)-.5)
   const r=1-smooth(.235,.78,y)
   return .075+.52*r+.46*(1-.45*r)*old
}
// The inverse is only needed on the middle of the ramp. Both plate
// ends have constant fractions before the calcium value clips.
const height=(x,l)=>.04+.85*(.5-sin(asin(1-2*limit(x/l.enamel))/3))
const phase=(id,l)=>{
   const n=id%48,a=l.tooth_cycle+.618033989*n+.311*sin(n*.734)+floor(id/48)/3
   return a-floor(a)
}
function inspect(name){
   const l=list.find(j=>j.label===name+' 57').live
   const seat=get(name,57),marked=get(name,89),floorColor=get(name,91)
   const rows=[58,59,60,90,92].map(ch=>get(name,ch))
   const error=[0,0,0,0,0],total=error.slice(),over=error.slice()
   const seen=new Set(),ranks=new Set()
   let count=0,thick=0,falsified=0,energy=0,step=0,ageError=0,partError=0
   let green=0,peak=0
   const ids=Array.from({length:256},(_,q)=>Array.from({length:144},(_,id)=>id)
      .filter(id=>outside(q,id/143)<.00001))
   for(let j=0;j<seat.length;j+=3){
      if(seat[j+2]!==255)continue
      count++
      // The two oldest ranks can share a blue code. The phase
      // separates adjacent plates by much more than a quantisation bin.
      const match=ids[marked[j+2]].filter(id=>outside(marked[j],phase(id,l))<.00001)
      assert.equal(match.length,1,'ambiguous plate '+marked.slice(j,j+3).toString('hex'))
      const id=match[0]
      seen.add(id);ranks.add(floor(id/48))
      const age=phase(id,l)
      ageError=max(ageError,outside(marked[j],age))
      const h=linear[seat[j]],calcium=linear[seat[j+1]],f=linear[marked[j+1]]
      assert(seat[j]!==255)
      const fraction=x=>l.dentine*point(height(x,l),age)
      const span=bins[seat[j+1]]
      partError=max(partError,outside(marked[j+1],fraction(span.hi),fraction(span.lo)))
      const d=h*.25*l.mineral_depth
      thick=max(thick,d)
      for(let i=0;i<3;i++){
         const ground=linear[floorColor[j+i]]
         const mid=solve(d,calcium,f,ground,i)
         const values=rows.map(r=>linear[r[j+i]])
         const [front,transmission,transfer,back]=values
         energy=max(energy,front+transmission,back+transmission)
         if(i===1&&h>.08){
            green+=transfer;step++
            peak=max(peak,front-back)
         }
         const check=[]
         for(let k=0;k<5;k++){
            const diff=abs(values[k]-mid[k])
            total[k]+=diff;error[k]=max(error[k],diff)
            if(outside(rows[k][j+i],mid[k])>0)check.push(k)
         }
         if(outside(rows[2][j+i],mid[5])>0)check.push(5)
         if(!check.length)continue
         // Bound differences due to the rounding of the four inputs.
         // The depth direction dominates on strongly absorbing blue.
         const lo=mid.slice(),hi=mid.slice()
         for(let bits=0;bits<16;bits++){
            const p=(v,k)=>(bits&k)?bins[v].hi:bins[v].lo
            const u=solve(p(seat[j],1)*.25*l.mineral_depth,p(seat[j+1],2),p(marked[j+1],4),p(floorColor[j+i],8),i)
            for(const k of check){lo[k]=min(lo[k],u[k]);hi[k]=max(hi[k],u[k])}
         }
         for(const k of check){
            if(k===5){
               if(outside(rows[2][j+i],lo[k],hi[k])>.00001)falsified++
            }else over[k]=max(over[k],outside(rows[k][j+i],lo[k],hi[k]))
         }
      }
   }
   return {name,count,plates:seen.size,ranks:ranks.size,thick,green:green/step,peak,falsified,ageError,partError,energy,error,mean:total.map(x=>x/count/3),over}
}
const m=['Solid','Core','Thick','Shade'].map(inspect)
const turns=[0,57,89,92].map(ch=>{
   const a=get('Wrap',ch),b=get('Before',ch)
   assert(a.equals(get('Return',ch)),'Wrap '+ch)
   let changed=0,error=0
   for(let j=0;j<a.length;j++)if(a[j]!==b[j]){
      const d=abs(a[j]-b[j])
      // Age itself wraps at this point, pigment must not.
      error+=ch===89&&j%3===0?min(d,255-d):d;changed++
   }
   return {ch,changed,mean:error/a.length}
})
const cast=tables('corecast')
cast.same('Solid','Core','Shell')
cast.same('Wrap','Return','Shell')
assert(get('Absent',0).equals(get('Off',0)))
for(const ch of [89,92])assert(get('Absent',ch).every(v=>v===0))
assert(get('Solid',57).equals(get('Core',57)))
assert(get('Solid',58).equals(get('Solid',90)))
const probes=[[.32,.71],[.78,.30],[.78,.71]].map(([y,age])=>{
   const f=point(y,age)
   const values=part=>[.27,.057,.033].map((ground,i)=>solve(.076*.736,.493*smooth(.04,.89,y),part,ground,i))
   const core=values(f),solid=values(0)
   return {y,age,f,solid:solid.map(a=>a[4]),core:core.map(a=>a[4]),green:core[1][2],back:core[1][3]-core[1][0]}
})
const report={m,turns,probes}
writeFileSync(resolve(home,'report.json'),JSON.stringify(report,null,2))
console.log(JSON.stringify(report))
for(const p of m){
   assert(p.count>100&&p.plates>1&&p.thick>0&&p.energy<=1+2/255,p.name)
   assert(p.ageError<.00001&&p.partError<.00001,p.name+' age')
   assert(max(...p.over)<.00001,p.name+' bounds')
}
assert(m[0].falsified===0&&m.slice(1).some(p=>p.falsified>0))
assert(m[0].peak===0&&m[1].peak>.004&&m[1].green<m[0].green)
assert(turns.every(p=>p.mean<.2))
assert(abs(probes[0].green-.6745)<.0001&&abs(probes[0].back+.01291)<.00001)
assert(abs(probes[1].green-.7129)<.0001&&abs(probes[2].green-.6751)<.0001)
