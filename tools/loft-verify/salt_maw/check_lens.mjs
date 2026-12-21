import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','lensproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const raw=i=>readFileSync(resolve(dir,jobs[i].args.out.replace('.webp','.bin')))
function load(i){
 const b=raw(i)
 const f=new Float32Array(b.buffer.slice(b.byteOffset,b.byteOffset+b.byteLength))
 assert(f.every(Number.isFinite))
 return f
}
const dot=(a,b)=>a.reduce((v,x,i)=>v+x*b[i],0)
const sub=(a,b)=>a.map((v,i)=>v-b[i])
const add=(a,b,s=1)=>a.map((v,i)=>v+s*b[i])
const len=a=>Math.hypot(...a)
const take=(a,i)=>Array.from(a.slice(i,i+3))
const near=(a,b,e=1e-5)=>assert(Math.abs(a-b)<=e,'Expected '+b+', got '+a)
function mark(f,p){
 if(p.mount===0)return [6,18,6]
 if(p.mount===4)return [p.mark_x,p.mark_y,p.mark_z]
 const start=[0,0,139057+p.mark_z*81,150721][p.mount]
 const stride=[0,241,9,257][p.mount]
 const id=start+Math.floor(p.mark_y)*stride+Math.floor(p.mark_x)
 const a=take(f,8*id),b=take(f,8*(id+1)),c=take(f,8*(id+stride)),d=take(f,8*(id+stride+1))
 const u=p.mark_x%1,v=p.mark_y%1
 return u+v<=1?add(add(a,sub(b,a),u),sub(c,a),v):add(add(d,sub(c,d),1-u),sub(b,d),1-v)
}
const metrics=[]
const res=511*287
const center=(res-1)/2*16
for(let i=0;i<27;i+=3){
 const v=load(i),m=load(i+1),r=load(i+2),p=jobs[i].args.live
 const aim=take(v,0),x=take(v,4),y=take(v,8),back=take(v,12)
 const goal=mark(m,p)
 const err=len(sub(aim,goal))
 assert(err<.000025)
 for(const a of [x,y,back])near(len(a),1)
 near(dot(x,y),0);near(dot(y,back),0);near(dot(back,x),0)
 near(v[7],p.focal_mm/24);near(v[3],p.height)
 near(v[11],Math.min(.25,.1*v[3]*v[7]))
 near(v[18],p.height*p.focal_mm/24,.00005);near(v[19],0)
 const origin=add(add(add(aim,back,v[18]),x,p.pupil_x),y,p.pupil_y)
 near(len(sub(origin,take(r,center))),0,.00005)
 const point=add(take(r,center),take(r,center+4),r[center+8])
 const centreError=len(sub(goal,point))
 const plane=add(take(r,center),take(r,center+4),v[18]/-dot(back,take(r,center+4)))
 assert(len(sub(aim,plane))<.00005)
 let different=0,miss=0,paired=0
 for(let j=0;j<res*16;j+=16){
   if((r[j+11]>0)!==(r[j+7]>0))different++
   else if(r[j+11]>0){
    paired++
    if(Math.abs(r[j+7]-r[j+8])>Math.max(.0001,.0005*r[j+8]))miss++
   }
 }
 const line={name:jobs[i].label,err,centreError,paired,different,miss}
 metrics.push(line)
 console.log(line)
 assert(different<.001*res&&miss<.004*res)
 if(p.mount===1||p.mount===2)assert(centreError<.001,'Occluded focus')
}
assert(raw(0).equals(raw(27)),'Failed to reseek mark')
assert(raw(21).equals(raw(24))&&raw(23).equals(raw(26)),'World centre differs from orbit')
assert(!raw(5).equals(raw(8)),'Pupil shift had no effect')
writeFileSync(resolve(dir,'camera.json'),JSON.stringify(metrics,null,2))
