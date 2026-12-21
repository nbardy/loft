import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const home=resolve(process.env.OUT||'out/sandworm_atlas')
const dir=resolve(home,'restproof')
const jobs=JSON.parse(readFileSync(resolve(home,'restproof.json')))
let mesh
const raw=j=>{
 const data=readFileSync(resolve(dir,j.id+'.bin'))
 return new Float32Array(data.buffer.slice(data.byteOffset,data.byteOffset+data.byteLength))
}
const center=j=>{
 const file=resolve(dir,j.id+'.png')
 return [...execFileSync('magick',['-limit','thread','1',file,'-gravity','center','-crop','1x1+0+0','+repage','-depth','8','rgb:-'])]
}
const decode=q=>q<=10?q/3294.6:((q/255+.055)/1.055)**2.4
const add=(a,b,k=1)=>a.map((v,i)=>v+k*b[i])
const sub=(a,b)=>add(a,b,-1)
const mul=(a,k)=>a.map(x=>x*k)
const dot=(a,b)=>a.reduce((s,x,k)=>s+x*b[k],0)
const cross=([x,y,z],[i,j,k])=>[y*k-z*j,z*i-x*k,x*j-y*i]
const max=x=>Math.max(...x)
const v=(a,i)=>[a[i],a[i+1],a[i+2]]
const wrap=x=>Math.abs(x-Math.round(x))*49.152
const summary=[]
const originals=new Map()
for(let i=0;i<jobs.length;){
 const j=jobs[i]
 if(j.dump==='Shell'){mesh=raw(j);i++;continue}
 const f=raw(j)
 const {mount,mark_x:x,mark_y:y,mark_z:z}=j.live
 const plate=mount===2
 const step=plate?9:241
 const a=(plate?139057+z*81:0)+Math.floor(x)+step*Math.floor(y)
 const second=x%1+y%1>1
 const p=v(mesh,8*(a+(second?step+1:0)))
 const u=mul(sub(v(mesh,8*(a+(second?step:1))),p),second?-1:1)
 const w=mul(sub(v(mesh,8*(a+(second?1:step))),p),second?-1:1)
 const arc=.66*Math.PI/16
 const pitch=plate?[.99/8,.88/8]:[.2048,y<400?.16:y<416?arc:.16875]
 const chart=plate?[x*pitch[0],y*pitch[1]]:[x*pitch[0],-55+.16*Math.min(400,y)+arc*Math.max(0,Math.min(16,y-400))+.16875*Math.max(0,y-416)]
 const normal=cross(u,w)
 const dual=[cross(w,normal),cross(normal,u)].map(d=>mul(d,1/dot(normal,normal)))
 const back=v(f,12)
 const eye=add(v(f,0),back,f[7]*f[3])
 const onPlane=axis=>{
   const dir=sub(mul(axis,1/(281*f[7])),back)
   return add(eye,dir,dot(normal,sub(p,eye))/dot(normal,dir))
 }
 const steps=[v(f,4),v(f,8)].map(axis=>{
  const delta=mul(sub(onPlane(axis),onPlane(mul(axis,-1))),.5)
  return dual.map((d,k)=>dot(delta,d)*pitch[k])
 })
 const A=dot(steps[0],steps[0]),B=dot(steps[0],steps[1]),D=dot(steps[1],steps[1])
 const major=Math.sqrt((A+D+Math.hypot(A-D,2*B))/2)
 const m=center(j).slice(0,2).map(decode)
 const old=center(jobs[i+1]).slice(0,2).map(decode)
 const measure=center(jobs[i+2])
 const code=measure[0]+256*measure[1]+65536*measure[2]
 assert(code!==16777215&&code>0,'Saturated or absent footprint')
 const observed=code*1e-7
 const error=max(chart.map((s,k)=>wrap(s/.049152-m[k])))
 if(!originals.has(j.label))originals.set(j.label,old)
 const drift=max(sub(old,originals.get(j.label)).map(wrap))
 const relative=Math.abs(observed/major-1)
 summary.push({label:j.label,t:j.t,error,drift,major:major*1000,observed:observed*1000,relative})
 i+=3
}
const highest=key=>max(summary.map(x=>x[key]))
console.table(summary.filter(x=>x.error>.35||x.relative>.01||x.t===jobs[0].t))
console.log({error_mm:highest('error'),old_drift_modulo_mm:highest('drift'),footprint:highest('relative')})
writeFileSync(resolve(dir,'drift.json'),JSON.stringify(summary,null,2))
assert(highest('error')<.35)
assert(highest('relative')<.01)
assert(highest('drift')>5)
