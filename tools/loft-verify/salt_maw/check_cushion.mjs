import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,report,same,shot}=tables('cushionproof')
for(const f of ['Footing','BurrowPlan','BurrowSpine','JawPrint'])same('Main','Again',f)
same('Raw','Main','Footing')

const free=read('Free','BurrowPlan')
const {sin,cos,atan2,hypot,sqrt}=Math
function timing(label){
 const plan=read(label,'BurrowPlan')
 const aim=read(['Turn','Fast'].includes(label)?'Turn':'Main','Footing')
 const {t,live:{cushion_s:s}}=shot(label,'BurrowPlan')
 const r=s*24*sqrt(11)
 let speed=0,accel=0,third=0,at=0,error=0,peak=0,feet=0
 const samples=[]
 for(let i=0;i<=313;i++){
   const j=i*12
   const tick=i?i-1:24*t
   const w=plan[j+9]
   if(w>0){
     let B=0,P=0,H=0,total=0
     for(let a=0;a<313;a++){
       const k=4*(a+1)
       if(!aim[k+3])continue
       const g=s?Math.max(0,1-((a-tick)/r)**2)**4:+(a===tick)
       total+=g
       B+=g*aim[k];P+=g*aim[k+1];H+=g*aim[k+2]
     }
     B/=total;P/=total;H/=total
     const stroke=plan[j+10],V=H/cos(P),Z=V*sin(P)+stroke*cos(B)*sin(P)
     const X=-sqrt(31.5**2+1.1**2-Z**2)-stroke*sin(B)
     const mid=atan2(X,V)
     const length=hypot(X,V)*(mid-B)/sin(mid-B)
     const fixed=i?free[j]:free[(1+Math.floor(tick))*12]
     // The off-tick exposure in this proof lies in the fully held interval.
     error=Math.max(error,Math.abs(plan[j]-fixed*(1-w)-length*w))
   }
   if(!i||tick<6.5*24||tick>262)continue
   const v=plan[j]-plan[j-12]
   const a=v-plan[j-12]+plan[j-24]
   const jerk=a-plan[j-12]+2*plan[j-24]-plan[j-36]
   speed=Math.max(speed,24*Math.abs(v))
   if(576*Math.abs(a)>accel){accel=576*Math.abs(a);at=tick/24}
   third=Math.max(third,Math.abs(jerk))
   samples.push([tick/24,plan[j],24*v,576*a])
 }
 if(label!=='Half'){
   const jaw=read(label,'JawPrint')
   for(let i=0;i<109;i++){
     let depth=0
     for(let k=0;k<2880;k++)depth=Math.max(depth,jaw[4*(i*2880+k)+3])
     peak=Math.max(peak,depth);feet+=+(depth>.25)
   }
 }
 return {label,s,error,speed,accel,third,at,peak,feet,samples}
}
const turns=['Raw','Mild','Main','Long','Turn','Half','Fast'].map(timing)
const hold=['Main','Turn','Half'].map(label=>{
 const spine=read(label,'BurrowSpine')
 const plan=read(label,'BurrowPlan')
 let drift=0,n=0
 for(let i=0;i<314;i++){
   const j=i*12
   if(plan[j+9]<1)continue
   const end=(321*i+320)*12
   const target=k=>spine[end+k]+(plan[j]+plan[j+10]-80)*spine[end+k+4]
   drift=Math.max(drift,hypot(target(0)+31.5,target(2)-1.1))
   n++
 }
 return {label,n,drift}
})
const half=read('Half','BurrowPlan')
const full=read('Main','BurrowPlan')
assert.deepEqual(full.subarray(12),half.subarray(12))
const midway=Math.abs(half[0]-.5*(full[12*231]+full[12*232]))
report({turns,hold,midway})
for(const h of hold)assert(h.drift<.003&&h.n>50)
for(const d of turns)assert(d.error<.003)
assert(midway<.025)
const a=turns[2]
assert(Math.abs(a.speed-18.21)<.1&&Math.abs(a.accel-34.06)<.5&&a.third<.024)
assert(turns[0].accel>a.accel*18&&turns[4].accel<65&&turns[4].accel<turns[6].accel)
