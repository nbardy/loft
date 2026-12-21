// Project the captured 3D surface at the hero angle and fit a direction
// in its deformed rest chart. The final measurements use lit Loft shots.
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {root} from './umber.mjs'
import {brush,n,cols} from './combing.mjs'
import {level} from './pleat_height.mjs'
const {ceil,floor,max,min,PI,cos,sin,sqrt,abs}=Math
const data=path=>JSON.parse(readFileSync(resolve(root,path)))
const {read}=tables('portproof')
const shell=read('Fold 3.924','Shell')
const {live:l,size}=data('terra/manifest.json')[8].args
const [width,height]=size.split('x').map(Number)
assert(width===967&&height===995&&l.mount===0&&l.closeup===0)
const focal=l.focal_mm/24
const range=l.height*focal
const add=(p,q,d=1)=>p.map((x,i)=>x+d*q[i])
const dot=(x,y)=>x.reduce((s,f,j)=>s+f*y[j],0)
const right=[cos(l.yaw),0,-sin(l.yaw)]
const sky=[-sin(l.yaw)*sin(l.elevation),cos(l.elevation),-cos(l.yaw)*sin(l.elevation)]
const aim=add(add([6,18,6],right,l.pan*l.height),sky,l.rise*l.height)
const v=(l.eye_m-aim[1])/range
const h=sqrt(1-v*v)
const back=[h*sin(l.yaw),v,h*cos(l.yaw)]
const up=[-v*sin(l.yaw),h,-v*cos(l.yaw)]
const eye=add(aim,back,range)
const screen=Array.from({length:139057},(_,i)=>{
 const d=add(shell.subarray(8*i,8*i+3),eye,-1)
 const depth=-dot(d,back)
 const x=width*.5+height*focal*dot(d,right)/depth-554+n/2-.5
 const y=height*.5-height*focal*dot(d,up)/depth-188+n/2-.5
 return [x,y,1/depth,i%241,floor(i/241)]
})
const inverse=new Float64Array(cols)
const U=new Float64Array(cols),V=new Float64Array(cols)
function triangle([x,y,z,i,j],[p,q,r,k,m],[a,b,c,o,s]){
 const left=max(0,ceil(min(x,p,a))),right=min(n-1,floor(max(x,p,a)))
 if(left>right)return
 const top=max(0,ceil(min(y,q,b))),end=min(n-1,floor(max(y,q,b)))
 const det=(p-x)*(b-y)-(a-x)*(q-y)
 if(abs(det)<1.e-8||end<top)return
 for(let Y=top;Y<=end;Y++)for(let X=left;X<=right;X++){
    const u=((X-x)*(b-y)-(a-x)*(Y-y))/det
    const v=((Y-y)*(p-x)-(X-x)*(q-y))/det
    if(u<0||v<0||u+v>1)continue
    const w=(1-u-v)*z,t=u*r,f=v*c,at=X+n*Y
    const inv=w+t+f
    if(inv<=inverse[at])continue
    inverse[at]=inv
    U[at]=(w*i+t*k+f*o)/inv
    V[at]=(w*j+t*m+f*s)/inv
 }
}
for(let j=0;j<576;j++)for(let i=0;i<240;i++){
 const k=j*241+i
 triangle(screen[k],screen[k+1],screen[k+241])
 triangle(screen[k+242],screen[k+241],screen[k+1])
}
const px=[],a=new Float64Array(cols)
let count=0,hidden=0
for(let k=0;k<cols;k++){
 const x=k%n-n/2,y=floor(k/n)-n/2
 if((x/40)**2+(y/45)**2<1){
    count++
    if(V[k]<416)hidden++
 }
 if(V[k]>=416)px.push([k,.2048*U[k],9+.66*PI+.16875*(V[k]-416)])
}
console.log({eye,count,hidden,u:U[n*n/2+n/2],v:V[n*n/2+n/2]})
assert.equal(hidden,0)
function score(p){
 const settings={...l,...p}
 for(const [k,x,y] of px)a[k]=level(x,y,settings)
 return {...p,...brush(a)}
}
const prior=data('velour/direction.json').map(({pleat_slope,slack_m,pleat_m,branches,wide,fine,out})=>{
 const estimate=score({pleat_slope,slack_m,pleat_m,branches})
 return {out,estimate,wide,fine}
})
const delta=(x,y)=>((x-y+270)%180)-90
const report=prior.filter(q=>q.wide.coherence>.45)
const dev=report.map(q=>delta(q.estimate.wide.angle,q.wide.angle))
const mae=dev.reduce((s,x)=>s+abs(x),0)/dev.length
console.log('Earlier strong strokes',dev.length,'mean absolute error',mae.toFixed(2))
console.log('Earlier print',prior[10].estimate.wide,prior[10].wide)
const grid=[]
for(const pleat_m of [.408,.488,.581])for(const branches of [.286,.833]){
  for(const slack_m of [-.41,.43,1.08,1.76,2.52])
  for(const pleat_slope of [-.678,-.514,-.347,-.179,0,.171,.36,.54,.677]){
    const v=score({pleat_m,branches,slack_m,pleat_slope})
    v.loss=abs(delta(v.wide.angle,-25))+.54*abs(delta(v.fine.angle,-26))+
       .25*abs(delta(v.upper.angle,v.foot.angle))+31*abs(v.wide.coherence-.65)+14*abs(v.fine.coherence-.6)
    grid.push(v)
  }
}
grid.sort((a,b)=>a.loss-b.loss)
for(const q of grid.slice(0,9)){
 console.log(q.pleat_m,q.branches,q.slack_m,q.pleat_slope,...[q.wide.angle,q.fine.angle,q.wide.coherence,q.loss].map(a=>a.toFixed(2)))
}
writeFileSync(resolve(root,'grades/pleat_direction.json'),JSON.stringify({eye,count,hidden,mae,prior,grid},null,2))
