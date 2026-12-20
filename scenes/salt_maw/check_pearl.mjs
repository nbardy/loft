import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas','pearlproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const w=914,h=639
const raw=i=>execFileSync('magick',['-limit','thread','1',resolve(root,jobs[i].args.out),'-depth','8','rgb:-'],{maxBuffer:3*w*h})
const srgb=Array.from({length:256},(_,x)=>x<=10?x/3294.6:((x/255+.055)/1.055)**2.4)
function plate(i){
 const [old,mask,again,light,ruler,refl,trans,escape,glow]=Array.from({length:9},(_,j)=>raw(i+j))
 assert(mask.equals(again),'Enamel footprint changed')
 let n=0,margin=0,negative=0,worst=0,power=0,diff=0,maxHeight=0
 let thickness=0,influx=0,spread=0,contrast=0,before=0,after=0,contacts=0
 const bins=Array.from({length:51},()=>({n:0,d:0,r:0,t:0}))
 const tooth=k=>mask[k]>250||mask[k+1]>250||mask[k+2]>250
 for(let k=0;k<mask.length;k+=3){
   if(!tooth(k))continue
   assert(ruler[k+2]===255)
   const d=.25*srgb[ruler[k]],calcium=srgb[ruler[k+1]]
   maxHeight=Math.max(maxHeight,d)
   if(d===0)negative++
   const group=bins[Math.min(50,Math.floor(d/.005))]
   group.n++;group.d+=d;group.r+=srgb[refl[k]];group.t+=srgb[trans[k]]
   for(let j=0;j<3;j++){
     const a=[.385,1.49,5.68][j],b=[5.7,5.1,3.9][j]*(.62+.81*calcium)
     const q=Math.sqrt(a*(a+2*b))
     const u=Math.sinh(q*d)/q,den=Math.cosh(q*d)+(a+b)*u
     const r=srgb[refl[k+j]],t=srgb[trans[k+j]],weight=srgb[escape[k+j]]
     const e=Math.max(Math.abs(b*u/den-r),Math.abs(1/den-t))
     worst=Math.max(worst,e)
     diff+=e
     power=Math.max(power,r+t,weight,t-weight+1)
   }
   thickness+=d;influx+=srgb[glow[k]]
   for(const m of [k-3,k+3,k-w*3,k+w*3]){
     if(m<0||m>=mask.length||tooth(m)||Math.abs((k/3)%w-(m/3)%w)>1)continue
     before+=Math.abs(old[k]-old[m]);after+=Math.abs(light[k]-light[m]);contacts++
   }
   if(d<.01)margin++
   spread+=Math.abs(light[k]-old[k])
   contrast+=light[k]-old[k]
   n++
 }
 assert(n>0&&contacts>0)
 return {label:jobs[i].label,n,margin,negative,worst,mean:diff/(3*n),power,maxHeight,thickness:thickness/n,
   red:influx/n,spread:spread/n,contrast:contrast/n,contacts,before:before/contacts,after:after/contacts,bins}
}
const rows=Array.from({length:6},(_,i)=>plate(9*i))
console.table(rows.map(({bins,...r})=>Object.fromEntries(Object.entries(r).map(([k,v])=>[k,typeof v==='number'?+v.toFixed(4):v]))))
writeFileSync(resolve(root,'slabs.json'),JSON.stringify(rows,null,2))
assert(rows.every(r=>r.worst<.02&&r.power<1.011&&r.maxHeight<.25),'Layer outside the flux budget')
assert(rows[1].after<rows[1].before,'Backlit plate is still separate from the bed')
