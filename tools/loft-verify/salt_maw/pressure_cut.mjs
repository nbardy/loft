// Two recorded sections through the same 3D calculation. Pressure is
// signed, with one display function shared by all poses and dates.
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const field=new Map()
function read(name){
 if(field.has(name))return field.get(name)
 const base=resolve(root,'acoustics',name)
 const meta=JSON.parse(readFileSync(base+'.json'))
 const audit=JSON.parse(readFileSync(base+'-audit.json'))
 assert(audit.initialError<.00001&&audit.ratio<=1.00001)
 const raw=readFileSync(base+'.bin')
 const v=new Float32Array(raw.buffer,raw.byteOffset,raw.byteLength/4)
 const pose={...meta,v}
 field.set(name,pose)
 return pose
}
const {floor,round,min,max,abs,log1p,hypot}=Math
const swatch=(a,b,q)=>a.map((x,k)=>round(x+(b[k]-x)*q))
function plot(pose,side,step,file){
 const {n,depth,steps,v,origin,from}=pose
 assert(step>=1&&step<=16)
 const scale=6,W=n*scale,H=depth*scale
 const pixels=Buffer.alloc(W*H*3)
 const start=steps+(step-1)*n*depth
 function sample(i,j,channel){
    const xx=min(n-1,max(0,i)),z=min(depth-1,max(0,j))
    return v[4*(start+z*n+xx)+channel+side]
 }
 const peak=log1p(.00074/.000012)
 for(let y=0,k=0;y<H;y++)for(let x=0;x<W;x++){
   const u=(x+.5)/scale-.5,f=depth-(y+.5)/scale-.5
   const a=floor(u),b=floor(f),U=u-a,V=f-b
   const x0=round(u),y0=round(f)
   const solid=sample(x0,y0,2)<0
   let color
   if(solid){
       const rim=sample(x0+1,y0,2)>=0||sample(x0-1,y0,2)>=0||sample(x0,y0+1,2)>=0||sample(x0,y0-1,2)>=0
       const line=(x+y)%13<2
       color=rim?[207,152,102]:line?[89,65,50]:[75,55,43]
   }else{
       const m=sample(a,b,0)*(1-U)+sample(a+1,b,0)*U
       const t=sample(a,b+1,0)*(1-U)+sample(a+1,b+1,0)*U
       const p=m*(1-V)+t*V
       const q=min(1,log1p(abs(p)/.000012)/peak)
       const base=x%48===0||y%48===0?[39,38,38]:[25,24,25]
       const col=p<0?[68,153,183]:[216,90,42]
       const tip=p<0?[194,246,248]:[255,225,161]
       color=q<.56?swatch(base,col,q/.56):swatch(col,tip,(q-.56)/.44)
       const r=hypot(u-origin[side],f-origin[2])
       const r0=hypot(u-from[side],f-from[2])
       if(abs(r-1.31)<.16||r0<.672)color=[250,233,195]
   }
   pixels[k++]=color[0];pixels[k++]=color[1];pixels[k++]=color[2]
 }
 execFileSync('magick',['-limit','thread','1','-size',W+'x'+H,'-depth','8','rgb:-','-quality','95',file],{input:pixels})
}
function plate(group,jobs){
 const folder=resolve(root,group)
 mkdirSync(folder,{recursive:true})
 const info=jobs.map(([key,label,side,step],k)=>{
    const pose=read(key)
    const out=group+String(k).padStart(3,'0')+'.webp'
    plot(pose,side,step,resolve(folder,out))
    const date=24*step*pose.dt
    return {label:label+'   /   '+(1000*date).toFixed(1)+' ms',args:{out,t:pose.t,size:'576x768',live:{plane:side,tick:step*24}}}
 })
 writeFileSync(resolve(folder,'manifest.json'),JSON.stringify(info,null,2))
}
plate('bore',[['free','Open air'],['sky','Crest'],['bank','At the bank'],['shut','The grip'],['dive','Tucked']].flatMap(
 ([key,label])=>[2,3,4,5,7,9,12].map(step=>[key,label,1,step])))
plate('transverse',[['breach','Rising'],['sky','Saddle'],['sieve','Filling']].flatMap(
 ([key,label])=>[0,1].flatMap(side=>[2,4,5,6,7,10].map(step=>[key,label+(side?' Y':' X'),side,step]))))
