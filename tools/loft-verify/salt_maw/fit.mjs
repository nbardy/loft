// Fit one continuous print curve to seven aggregate colour measurements.
// All coefficients come from the first ungraded Loft negative only.
import {samples} from './check_colour.mjs'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const pixels=samples(resolve(root,'ungraded/ungraded000.png'))
const targets=JSON.parse(readFileSync(new URL('reference_tones.json',import.meta.url))).colors
const [[, ,...kiln]]=JSON.parse(readFileSync(resolve(root,'grades/swatches.json')))
const rgb=h=>[0,1,2].map(k=>Number.parseInt(h.replace('#','').slice(2*k,2*k+2),16)/255)
const hex=row=>row.map(x=>Math.round(255*x).toString(16).padStart(2,'0')).join('')
const clamp=x=>Math.max(0,Math.min(1,x))
const weights=[.25,.65,.1],k=.22
const dot=(x,y)=>x.reduce((s,a,j)=>s+a*y[j],0)
const knots=[0,.16,.29,.43,.61,.8,1]
const prior=Array.from({length:17},(_,i)=>{
 const y=i/16
 let j=0
 while(j<5&&y>knots[j+1])j++
 const t=(y-knots[j])/(knots[j+1]-knots[j])
 return rgb(kiln[j]).map((x,c)=>(1-t)*x+t*rgb(kiln[j+1])[c])
})
const masks=pixels.map((cells,g)=>{
 const a=Array(17).fill(0),b=rgb(targets[g])
 for(const rgb8 of cells){
   const c=rgb8.map(v=>v/255)
   const y=dot(c,weights),u=clamp((c[0]-c[1]-.19)/.39)
   for(let d=0;d<3;d++)b[d]-=(k*(c[d]-y)+[.16,-.052,-.022][d]*u*u*(3-2*u))/cells.length
   const base=c.map(x=>Math.min(31,Math.floor(32*x)))
   for(let corner=0;corner<8;corner++){
     let w=1/cells.length,z=0
     for(let axis=0;axis<3;axis++){
       const f=32*c[axis]-base[axis],hi=(corner>>axis)&1
       w*=hi?f:1-f
       z+=weights[axis]*(base[axis]+hi)/2
     }
     const j=Math.min(15,Math.floor(z))
     a[j]+=w*(1-(z-j))
     a[j+1]+=w*(z-j)
   }
 }
 return {a,b}
})
const p=prior.map(x=>x.slice())
// Project the neutral axis onto increasing luma with a minimum slope.
// Adjacent decreasing blocks are averaged before applying a correction
// along the luma gradient. Bound RGB again on the next step.
function monotone(){
 const blocks=[]
 for(let i=0;i<=16;i++){
   blocks.push([dot(p[i],weights)-.009*i,1])
   while(blocks.length>1){
     const [b,n]=blocks.at(-1),[a,m]=blocks.at(-2)
     if(a<=b)break
     blocks.splice(-2,2,[(a*m+b*n)/(m+n),m+n])
   }
 }
 let i=0
 for(const [level,count] of blocks)for(let j=0;j<count;j++,i++){
   const shift=(level+.009*i-dot(p[i],weights))/dot(weights,weights)
   p[i]=p[i].map((x,d)=>x+weights[d]*shift)
 }
}
for(let step=0;step<1600;step++){
 const grad=p.map((row,j)=>row.map((x,c)=>.004*(x-prior[j][c])))
 for(let c=0;c<3;c++){
   const col=p.map(row=>row[c])
   for(const {a,b} of masks){
     const error=dot(a,col)-b[c]
     for(let j=0;j<=16;j++)grad[j][c]+=a[j]*error
   }
   for(let i=1;i<16;i++){
     const at=j=>p[j][c]-prior[j][c]
     const curvature=.019*(at(i-1)-2*at(i)+at(i+1))
     grad[i-1][c]+=curvature
     grad[i][c]-=2*curvature
     grad[i+1][c]+=curvature
   }
 }
 for(let i=0;i<=16;i++)for(let c=0;c<3;c++)p[i][c]=clamp(p[i][c]-.31*grad[i][c])
 monotone()
}
if(p.some(row=>row.some(v=>!Number.isFinite(v)||v<0||v>1)))throw Error('Unprintable stop')
const stops=p.map(hex)
const axis=stops.map(x=>dot(rgb(x),weights))
if(axis.slice(1).some((v,i)=>v<=axis[i]))throw Error('Neutral ramp reversal')
const errors=masks.map(({a,b})=>b.map((y,c)=>255*(dot(a,stops.map(h=>rgb(h)[c]))-y)))
console.log(stops,Math.max(...errors.flat().map(Math.abs)))
writeFileSync(new URL('sienna.json',import.meta.url),JSON.stringify(['Sienna',k,...stops],null,2)+'\n')
