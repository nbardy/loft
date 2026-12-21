// A second angular moment, taken inside the coloured part of the pad.
// Coordinates for an original 967 x 995 exposure on the portrait camera.
import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {root} from './umber.mjs'
import assert from 'node:assert/strict'
const {atan2,PI,hypot,exp,ceil,min,max,sqrt}=Math
export const n=160,cols=n*n
function blurred(a,sigma){
 const h=ceil(3*sigma)
 const g=Array.from({length:h*2+1},(_,i)=>exp(-.5*((i-h)/sigma)**2))
 const sum=g.reduce((s,x)=>s+x,0)
 function pass(a){
    const out=new Float64Array(cols)
    for(let y=0;y<n;y++)for(let x=0;x<n;x++){
       let v=0
       for(let k=-h;k<=h;k++)v+=g[h+k]*a[y*n+min(n-1,max(0,x+k))]
       out[x*n+y]=v/sum
    }
    return out
 }
 return pass(pass(a))
}
export function filtered(a,step){
 const left=blurred(a,1.2*step),right=blurred(a,4.8*step)
 return left.map((z,i)=>z-right[i])
}
export function gradient(b,x,y,rx,ry){
 let u=0,v=0,power=0,weight=0,contrast=0
 for(let i=1;i<n-1;i++)for(let j=1;j<n-1;j++){
    const radius=((j-x)/rx)**2+((i-y)/ry)**2
    if(radius>=1)continue
    const k=i*n+j,dx=.5*(b[k+1]-b[k-1]),dy=.5*(b[k+n]-b[k-n])
    const w=(1-radius)**2
    u+=w*(dy*dy-dx*dx)
    v-=w*2*dx*dy
    power+=w*(dx*dx+dy*dy)
    contrast+=w*b[k]*b[k]
    weight+=w
 }
 assert(power>0)
 return {angle:atan2(v,u)*90/PI,coherence:hypot(u,v)/power,contrast:sqrt(contrast/weight)}
}
function measure(file,reference){
 const [x,y,rx,ry]=reference?[618,210,52,56]:[554,188,40,45]
 const pixels=execFileSync('magick',['-limit','thread','1',file,'-crop',n+'x'+n+'+'+(x-n/2)+'+'+(y-n/2),'+repage','-depth','8','rgb:-'])
 assert.equal(pixels.length,cols*3)
 const a=Float64Array.from({length:cols},(_,i)=>pixels[3*i]-.27*pixels[3*i+1])
 return brush(a,rx,ry)
}
export function brush(a,rx=40,ry=45){
 const wide=filtered(a,1),fine=filtered(a,.5)
 const read=(b,dx=0,dy=0)=>gradient(b,n/2+dx*rx,n/2+dy*ry,rx,ry)
 return {wide:read(wide),fine:read(fine),upper:read(wide,0,-.41),foot:read(wide,.11,.45)}
}
function print(label,q){
 const line=[q.wide.angle,q.wide.coherence,q.wide.contrast,q.fine.angle,q.fine.coherence,q.fine.contrast,q.upper.angle,q.foot.angle]
 console.log(label,line.map(x=>x.toFixed(2)).join(' '))
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
if(process.env.REFERENCE){
 const ref=measure(process.env.REFERENCE,true)
 print('First',ref)
 writeFileSync(resolve(root,'grades/brush.json'),JSON.stringify(ref,null,2))
}
for(const dir of process.argv.slice(2)){
 const home=resolve(root,dir)
 const jobs=JSON.parse(readFileSync(resolve(home,'manifest.json')))
 const measured=jobs.map(({label,args:{out,size,live}})=>{
    assert.equal(size,'967x995')
    const k=measure(resolve(home,out),false)
    const {pleat_slope,slack_m,pleat_m,branches}=live
    print(out,k)
    return {out,label,pleat_slope,slack_m,pleat_m,branches,...k}
 })
 writeFileSync(resolve(home,'direction.json'),JSON.stringify(measured,null,2))
}
}
