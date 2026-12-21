// Match the visible contour in the material pass to an independent
// projection of the deformed triangles. Horizontal edges do not span
// any scan lines. Interpolate rest distance with perspective correction.
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
const {min,max,sin,cos,abs,atan,floor,round,ceil,hypot,PI}=Math
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const dir=process.argv[2]||'bendlinemask'
const proof=process.argv[3]||dir.replace(/mask$/,'proof')
const jobs=JSON.parse(readFileSync(resolve(root,dir,'manifest.json')))
const scans=proof==='-'?[]:JSON.parse(readFileSync(resolve(root,proof+'.json'))).filter(j=>j.dump==='Shell').map(a=>a.label)
const data=scans.length?tables(proof):null
const interpolate=(a,b,t)=>a+t*(b-a)
function cast(v,a,w,h){
 const x=new Float64Array(h).fill(w),s=new Float64Array(h),az=new Float64Array(h),depth=new Float64Array(h)
 const projected=[]
 for(let j=0;j<241*401;j++){
    const k=8*j
    const px=a[k]-v[0],py=a[k+1]-v[1],pz=a[k+2]-v[2]
    const dot=b=>px*v[b]+py*v[b+1]+pz*v[b+2]
    const z=v[3]*v[7]-dot(12),scale=h*v[7]/z
    projected.push([w/2+scale*dot(4),h/2-scale*dot(8),1/z,a[k+5]/z,a[k+4]/z])
 }
 function span(p,q){
    if(p[1]>q[1])[p,q]=[q,p]
    for(let j=max(0,ceil(p[1]-.5));j<min(h,q[1]-.5);j++){
       const t=(j+.5-p[1])/(q[1]-p[1])
       const a=interpolate(p[0],q[0],t)
       if(a>=x[j])continue
       const z=1/interpolate(p[2],q[2],t)
       s[j]=interpolate(p[3],q[3],t)*z
       az[j]=interpolate(p[4],q[4],t)*z
       x[j]=a;depth[j]=z
    }
 }
 for(let j=0;j<241*400;j++){
    span(projected[j],projected[j+241])
    if(j%241<240){
      span(projected[j],projected[j+1]);span(projected[j+1],projected[j+241])
    }
 }
 return {x,s,az,depth}
}
function axis(b,q){
 const n=max(0,min(320,q*4)),k=min(319,floor(n))
 const h=[4,5,6].map(j=>interpolate(b[k*12+j],b[k*12+12+j],n-k))
 const r=hypot(...h)
 return h.map(v=>v/r)
}
const ramp=t=>min(1,max(0,t))**2*(3-2*min(1,max(0,t)))
function trace(b,l,t,s){
 const u=min(1,max(0,min((s+54)/12,(-18-s)/12)))
 const k=2*PI/l.wave_m,phase=k*(s+18+t*l.wave_mps)+l.wave_phase
 const j=1-l.shorten*(ramp(u)*cos(phase)+6*u*(1-u)*(s< -36?1:-1)*sin(phase)/(12*k))
 const q=s-l.shorten*ramp(u)*sin(phase)/k+b[100794*12]
 const a=axis(b,q-2.5),c=axis(b,q+2.5)
 const bend=.2*hypot(...c.map((x,k)=>x-a[k]))
 const x=max(0,-6-s),z=min(1,x/8)
 const m=s+(1-19/((l.nape_m??29)-10))*(8*z**3*(1-.5*z)+max(0,x-8))
 const outer=8*interpolate(l.shoulder,1,ramp((m+29)/28))+3.24+max(0,l.collar_m*Math.exp(-(((m+13)/8.35)**2)))
 const blend=(1-ramp((bend*outer/Math.sqrt(j)-.55)/.308))*(1-ramp((s+8.4)/8.4))
 return {m,q,j,bend,blend}
}
function fit(x,j,r){
 let n=0,sx=0,sy=0,syy=0,sxy=0
 for(let k=min(j,j+r);k<=max(j,j+r);k++){
   if(!isFinite(x[k]))return NaN
   n++;sx+=x[k];sy+=k;syy+=k*k;sxy+=x[k]*k
 }
 return atan((n*sxy-sx*sy)/(n*syy-sy*sy))
}
function peak(x,r,h,low=.55,high=.78){
 let turn=-1,row,upper,lower
 for(let j=ceil(low*h);j<=high*h;j++){
    const a=fit(x,j,-r),b=fit(x,j,r)
    if(abs(a-b)>turn){turn=abs(a-b);row=j;upper=a;lower=b}
 }
 return {turn,row,upper,lower}
}
const brief=x=>+x.toFixed(3)
function evaluate({label,args}){
 const [w,h]=args.size.split('x').map(Number)
 const bytes=execFileSync('magick',['-limit','thread','1',resolve(root,dir,args.out),'-depth','8','rgb:-'],{maxBuffer:3*w*h+64})
 assert.equal(bytes.length,3*w*h)
 const left=new Float64Array(h).fill(Infinity),right=new Float64Array(h).fill(-Infinity)
 for(let j=0;j<h;j++)for(let i=0;i<w;i++){
    const k=(j*w+i)*3
    if(bytes[k]+bytes[k+1]+bytes[k+2]!==255)continue
    left[j]=min(left[j],i);right[j]=max(right[j],i+1)
 }
 const r=round(3*h/args.live.height)
 const a=peak(left,r,h),b=peak(right,r,h)
 const e={label,left:a,right:b,wide:[peak(left,r,h,.50,.82),peak(right,r,h,.50,.82)]}
 assert(min(a.turn,b.turn)>=0,'Both contours must be visible at the bend')
 if(scans.includes(label)){
    const v=data.read(label,'ViewFrame'),shell=data.read(label,'Shell'),spine=data.read(label,'BurrowSpine')
    assert.equal(data.shot(label,'Shell').size,args.size)
    const {x,s,az,depth}=cast(v,shell,w,h)
    const p=peak(x,r,h)
    const j=p.row
    let error=0
    for(let k=j-r;k<=j+r;k++)error=max(error,abs(left[k]-x[k]))
    const stats=k=>({row:k,x:x[k],s:s[k],angle:az[k],depth:depth[k],...trace(spine,args.live,args.t,s[k])})
    e.projection={...p,error,centre:stats(j),sections:Array.from({length:17},(_,n)=>stats(j+round((n-8)*r/8)))}
    console.log(label,'error',brief(error),'material',brief(s[j]),'to',brief(s[j+r]),'angle',brief(az[j]),'blend',brief(e.projection.centre.blend))
    assert(error<1.01,'Incorrect contour correspondence')
 }
 return e
}
const scores=jobs.map(evaluate)
writeFileSync(resolve(root,dir,'bend.json'),JSON.stringify(scores,null,2))
for(const x of scores)console.log(x.label.padEnd(19),brief(x.left.turn),brief(x.right.turn),x.left.row)
