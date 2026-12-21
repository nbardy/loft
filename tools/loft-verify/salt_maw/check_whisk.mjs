// Independently integrate each skiff's local wake in double precision.
// Start on the actual terrain triangle and retain both shutter endpoints.
import {tables} from './tables.mjs'
import {ground} from './framing.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('whiskproof')
const {min,max,floor,fround,abs,hypot,exp,imul,acos,sqrt}=Math
const d=46/65,area=.119*.065*(acos(d)-d*sqrt(1-d*d))
function rand(v){
 let n=v^(v>>>16)
 n=imul(n,0x7feb352d);n=imul(n^(n>>>15),0x846ca68b)
 return ((n^(n>>>16))>>>8)/16777216
}
const grains=label=>read(label,'CrumbMotes').subarray(8*122880)
for(const l of ['Rest','Absent'])assert(grains(l).every(v=>v===0))
same('Main','Across','CrumbMotes')
const closed=grains('Close')
const rows=[]
let worst=0,charge=0,still=0,low=100,starts=0,threshold=0
for(const label of ['Main','Slower','Faster']){
 const v=grains(label),r=read(label,'Rigs'),mesh=read(label,'Shell')
 const {live:p,t}=shot(label,'CrumbMotes'),clock=fround(t)*1024
 const count=p.skiffs*3*2048
 let total=0,up=0,down=0
 assert(v.subarray(count*8).every(x=>x===0))
 for(let i=0;i<count;i++){
    const k=8*i
    const slot=floor(i/2048),s=floor(slot/3)*32
    const emitted=floor(clock)-((floor(clock)-i)&2047)
    const age=(clock-emitted)/1024
    const seed=emitted+imul(slot,0x7f4a7c15)
    const a=r[s+7],b=r[s+11],speed=p.skiff_mps
    const side=rand(seed)>.5?1:-1
    const ax=.036+.292*rand(seed+633)-speed*age
    const x=r[s+16+4*(slot%3)]+a*ax-b*.114*side
    const z=r[s+18+4*(slot%3)]+b*ax+a*.114*side
    starts++
    if(label==='Main'){
       for(let j=0;j<4;j++)still=max(still,abs(closed[k+j]-v[k+j]))
       for(let j=4;j<7;j++)still=max(still,abs(closed[k+j]))
    }
    if(!v[k+3])continue
    const y=ground(mesh,x,z)
    const u=.028+.191*rand(seed+61),w=(.114+.316*rand(seed+28749))*side
    const vx=speed*(a*u-b*w),vz=speed*(b*u+a*w)
    const vy=speed*(.14+.499*rand(seed+21372)**2)+(ground(mesh,x+.061*vx,z+.061*vz)-y)/.061
    const scale=min(1,speed/max(.001,hypot(vx,vy,vz)))
    const tau=.212+.514*rand(seed+23)
    const start=[x,y+.047,z],vel=[vx,vy,vz],end=[p.wind_x,-9.81*tau,p.wind_z]
    const at=t=>start.map((r,j)=>r+t*end[j]+(scale*vel[j]-end[j])*tau*(1-exp(-t/tau)))
    const last=at(age),first=at(max(0,age-p.shutter))
    for(let j=0;j<3;j++)worst=max(worst,abs(last[j]-v[k+j]),abs(first[j]-v[k+j]+v[k+4+j]))
    const height=v[k+1]-ground(mesh,v[k],v[k+2])
    low=min(low,height)
    threshold=max(threshold,height)
    charge=max(charge,abs(v[k+3]-area*speed*.1/1024))
    if(v[k+5]>0)up++;else down++
    total+=v[k+3]
 }
 assert(up>0&&down>0)
 rows.push({label,up,down,volume_litres:total*1000,flux_litres_per_second:area*p.skiff_mps*.1*p.skiffs*3000})
}
report({starts,area,charge,still,low,threshold,worst,rows})
assert(charge<1e-12&&low>-.0001&&worst<.001&&still===0&&starts===36864)
