// Predict which of the moving supports the ballistic packet reaches
// last on entry. No GPU impact dates or impulses enter this calculation.
import {tables} from './tables.mjs'
import {split,offset,rand} from './ballistic.mjs'
import {strict as assert} from 'node:assert'
const {floor,hypot,sin,abs,min,max}=Math
const source=tables('wallproof')
const f=source.read('Ledger','Flights'),H=source.read('Ledger','Enclosure')
const p=source.shot('Ledger','Flights').live,v=[p.wind_x,0,p.wind_z]
const inspect=process.argv[2]==='--score',bounce=.816
// Later optics count an inward approach within half a position code
// as a contact at the endpoint. Retain the strict historical controls.
const guard=inspect&&process.argv[3]==='kinkproof'?1/65536:0
const scored=inspect?tables(process.argv[3]||'strikeproof'):null
const hits=scored?.read('Ledger','Knock')
const F=49152
function plane(x,y,z,id){
 const h=min(7,max(0,y/8)),j=min(floor(h),6),delta=h-j
 const k=id+512*j
 return x*H[k]+y*H[k+1]+z*H[k+2]-H[k+3]-delta*(H[k+515]-H[k+3])-.19
}
let times=0,strong=0,late=0,limit=0,total=0,mean=0,highest=0,sumE=0,nodata=0
let bad=0,nearest=0,miss=0,early=0,dates=0
const candidates=[]
const lead={peak:0,millimetres:0,at:0,id:-1,threeCm:0,tenCm:0}
const measuredStats={n:0,strong:0,late:0,limit:0,mean:0,after:0,e:0,exceptions:[]}
function predict(i){
 const k=i*12,t=f[k+3],first=floor(t*24)
 const [a,tau]=f[k+10]===5?split(i,f[k+5],p):[Infinity,0]
 const pos=(age,j)=>f[k+j]+offset(age,a,tau,f[k+4+j],v[j],j)
 let px=f[k],py=f[k+1],pz=f[k+2],previous=0
 for(let tick=first+1;tick<=168;tick++){
    const age=tick/24-t
    // The free receipt on the control branch is recomputed after
    // the first touch. A contact near landing still uses a full step.
    if(previous>=f[k+7])break
    const x=pos(age,0),y=pos(age,1),z=pos(age,2)
    const d=age-previous
    let best=-1,index=-1,penetration=0,speed=0,response=0,outside=false
    for(let r=0;r<128;r++){
       const id=4096*(tick-24)+4*r
       const closing=-plane(x,y,z,id)
       if(closing<=-guard){index=-1;outside=true;break}
       const prior=plane(px,py,pz,id-4096),last=plane(px,py,pz,id)
       const old=last+min(1,d*24)*(prior-last)
       if(old<=0||old+closing<=0)continue
       const w=min(1,old/(old+closing))
       if(w<best)continue
       const h=id+512*min(6,max(0,floor(y/8)))
       const slope=y>0&&y<56?(H[h+515]-H[h+3])/8:0
       const length=hypot(H[h],H[h+1]-slope,H[h+2])
       if(length*length<=.001)continue
       best=w;index=r
       penetration=closing/length
       speed=(old+closing)/(d*length)
    }
    if(!outside&&index<0)return null
    if(index>=0){
       const theta=2*Math.PI*(i%384+.5)/384
       const grain=.51+.458*sin(theta*13+2.1*sin(3*theta)-4.9*floor(i/384)/128)+.192*(rand(i+67271)-.5)
       const e=bounce*((1-min(1,p.tear))+min(1,p.tear)*min(1,max(.18,grain)))
       response=(1+e)*speed
       return {date:t+previous+best*d,speed,e,response,index,dt:age-previous,penetration,best}
    }
    px=x;py=y;pz=z;previous=age
 }
 return null
}
for(let i=0;i<F;i++){
 const q=predict(i)
 const measured=hits&&hits[4*i]>0
 if(inspect&&Boolean(q)!==measured){
    nodata++
    if(measuredStats.exceptions.length<4)measuredStats.exceptions.push({i,q,got:Array.from(hits.subarray(4*i,4*i+4))})
 }
 if(measured){
    const speed=hits[i*4+1],e=hits[i*4+2],extra=(1+e)*speed
    measuredStats.n++
    if(speed>12)measuredStats.strong++
    if(hits[i*4]>3)measuredStats.late++
    if(extra>27)measuredStats.limit++
    measuredStats.mean+=speed;measuredStats.after+=min(27,extra);measuredStats.e+=e
 }
 if(!q)continue
 times++
 const earlyMove=q.dt*q.response*q.best*(1-q.best)
 if(earlyMove>lead.peak){lead.peak=earlyMove;lead.at=q.date;lead.id=i}
 if(earlyMove>.03)lead.threeCm++
 if(earlyMove>.1)lead.tenCm++
 lead.millimetres+=1000*earlyMove
 if(q.response>27)limit++
 if(q.date>3)late++
 if(q.speed>12)strong++
 sumE+=q.e
 total+=q.speed
 mean+=min(27,q.response)
 highest=max(highest,q.speed)
 if(inspect&&measured){
    const k=4*i
    if(hits[k+3]!==q.index){nearest++;continue}
    const d=abs(hits[k]-q.date)
    const u=abs(hits[k+1]-q.speed)
    const e=abs(hits[k+2]-q.e)
    if(d>.0002||u>.032||e>.0001){
        bad++
        if(candidates.length<5)candidates.push({i,q,got:Array.from(hits.subarray(k,k+4))})
    }else{
       dates=max(dates,d);miss=max(miss,u);early=max(early,e)
    }
 }
}
lead.millimetres/=times
const result={times,strong,late,limit,mean:total/times,after:mean/times,averageE:sumE/times,highest,lead,
   nodata,nearest,bad,miss,early,dates,candidates}
if(inspect){
  for(const key of ['mean','after','e'])measuredStats[key]/=measuredStats.n
  result.measured=measuredStats
  scored.same('Ledger','Repeat','Knock')
  scored.same('Ledger','Repeat','Flights')
  scored.same('Ledger','Repeat','LandingGrid')
  scored.report(result)
  console.log(measuredStats.exceptions)
  assert(nodata+nearest+bad<=times*.001)
}else console.log(result)
