// A section measurement needs BOTH a red pixel in the print and
// an intersection with solid tissue at exactly this depth. The first
// may have an occasional stray sample at a silhouette. The second
// may include a far wall or the two sides of an overlapping crease.
import {tables} from './tables.mjs'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const {abs,floor,ceil,min,max,round,sqrt,hypot}=Math
const at=f=>resolve(root,f)
const receipts=set=>JSON.parse(readFileSync(at(set+'/manifest.json')))
const cuts=receipts('cutatlas')
const draws=['forecut','hindcut'].flatMap(set=>receipts(set).map(entry=>({...entry,set})))
const {read,same}=tables('cutatlas')
const camera=read(cuts[0].label,'ViewFrame')
same(cuts[0].label,cuts.at(-1).label,'ViewFrame')
const shell=read(cuts[24].label,'Shell')
const [w,h]=cuts[0].args.size.split('x').map(Number)
const H=camera[3],lens=camera[7]
assert(cuts.length===60&&draws.length===60)
assert.equal(w,1280)
assert.equal(h,1336)
for(const k of [16,17,19,20,21])assert.equal(camera[k],0)
assert(H>35&&H<36&&abs(lens-47.42/24)<1e-6)
const count=139057
const X=new Float64Array(count),Y=X.slice(),Z=X.slice()
for(let i=0;i<count;i++){
 const a=8*i
 const x=shell[a]-camera[0],y=shell[a+1]-camera[1],z=shell[a+2]-camera[2]
 const axis=j=>x*camera[j]+y*camera[j+1]+z*camera[j+2]
 X[i]=axis(4)
 Y[i]=axis(8)
 Z[i]=axis(12)
}
function mesh(visit){
 for(let y=0;y<576;y++)for(let x=0;x<240;x++){
    const a=y*241+x
    visit(a,a+1,a+241)
    visit(a+241,a+1,a+242)
 }
}
function solid(d,pitch){
 const events=Array.from({length:h},()=>[])
 // Intersect each triangle with the selected plane, then rasterise
 // the resulting contours at row centres. Both ends of the cylinder
 // fall outside the measured interval or below the crop.
 function segment(a,b,c){
   const u=(d-Z[a])/(Z[b]-Z[a]),v=(d-Z[a])/(Z[c]-Z[a])
   const x0=(X[a]+u*(X[b]-X[a]))/pitch+.5*w
   const x1=(X[a]+v*(X[c]-X[a]))/pitch+.5*w
   const y0=.5*h-(Y[a]+u*(Y[b]-Y[a]))/pitch
   const y1=.5*h-(Y[a]+v*(Y[c]-Y[a]))/pitch
   const lo=max(0,ceil(min(y0,y1)-.5)),hi=min(h,ceil(max(y0,y1)-.5))
   for(let y=lo;y<hi;y++)events[y].push(x0+((y+.5-y0)/(y1-y0))*(x1-x0))
 }
 mesh((a,b,c)=>{
   const p=Z[a]<d,q=Z[b]<d,r=Z[c]<d
   if(p===q&&q===r)return
   if(p===q)segment(c,a,b)
   else if(p===r)segment(b,c,a)
   else segment(a,b,c)
 })
 const mask=new Uint8Array(w*h)
 let odd=0
 for(let i=0;i<h;i++){
   const list=events[i].sort((a,b)=>a-b)
   if(list.length%2)odd++
   for(let k=0;k+1<list.length;k+=2){
      const from=max(0,ceil(list[k]-.5)),to=min(w,ceil(list[k+1]-.5))
      if(to>from)mask.fill(1,w*i+from,w*i+to)
   }
 }
 return {mask,odd}
}
// The small elevation looks across the optical axis, from the right.
// Project the same mesh parallel to the horizontal axis of the gate.
// Depth and both surface derivatives supply the light wash and hatching.
const side={front:17,up:17,width:44,height:34}
function profile(){
 const k=24,p=side.width*k,q=side.height*k
 const buffer=new Float32Array(p*q).fill(-100),chart=buffer.slice()
 const col=i=>(side.front-Z[i])*k,row=i=>(side.up-Y[i])*k
 mesh((a,b,c)=>{
    const x=col(a),y=row(a),s=col(b),t=row(b),l=col(c),m=row(c)
    const x0=max(0,ceil(min(x,s,l)-.5)),x1=min(p-1,floor(max(x,s,l)-.5))
    const y0=max(0,ceil(min(y,t,m)-.5)),y1=min(q-1,floor(max(y,t,m)-.5))
    if(x1<x0||y1<y0)return
    const den=(s-x)*(m-y)-(l-x)*(t-y)
    if(abs(den)<1e-9)return
    for(let j=y0;j<=y1;j++)for(let i=x0;i<=x1;i++){
       const U=i+.5-x,V=j+.5-y
       const u=(U*(m-y)-V*(l-x))/den,v=(V*(s-x)-U*(t-y))/den
       if(u<0||v<0||u+v>1)continue
       const z=X[a]+u*(X[b]-X[a])+v*(X[c]-X[a])
       const index=j*p+i
       if(z>buffer[index]){
          buffer[index]=z
          chart[index]=floor(a/241)+u*(floor(b/241)-floor(a/241))+v*(floor(c/241)-floor(a/241))
       }
    }
 })
 const raw=Buffer.alloc(3*p*q)
 const sat=y=>min(1,max(0,y))
 for(let j=0;j<q;j++)for(let i=0;i<p;i++){
    const n=j*p+i,x=buffer[n]
    let ink=0
    if(x>-99){
       const north=buffer[n-p]??x,south=buffer[n+p]??x
       const left=buffer[n-1]??x,right=buffer[n+1]??x
       const dx=.5*k*(right-left),dy=.5*k*(south-north)
       // Light enters the upper left. Tight hatching follows the
       // mantle parameter rather than a flat series of screen lines.
       const lit=sat(.49+.57*(.42+.56*dx+.67*dy)/hypot(1,dx,dy))
       const rule=sat(.5+1.06*Math.sin(1.33*chart[n]+.008*i))
       ink=.86-.69*lit+(.13+.19*(1-lit))*rule
       if(max(x-left,x-right,x-north,x-south)>.65)ink=.97
    }
    const fibre=1.2*(Math.sin(23*i+334*j)+Math.cos(.71*i+215.1*j))
    for(let c=0;c<3;c++)raw[3*n+c]=round([235,232,211][c]+fibre-[209,186,157][c]*sat(ink))
 }
 execFileSync('magick',['-limit','thread','1','-size',p+'x'+q,'-depth','8','rgb:-','-quality','95',at('anatomy/profile.webp')],{input:raw})
}
function section(q,i){
 const {args,label}=q
 const {section_m:d}=args.live
 const pitch=(H-d/lens)/h
 assert.equal(d,(1573-50*i)/100)
 const target=draws[i]
 assert.equal(label,target.label)
 assert.equal(args.size,target.args.size)
 assert.equal(args.t,target.args.t)
 assert.equal(args.live.channel,85)
 assert.equal(target.args.live.channel,83)
 assert.deepEqual({...target.args.live,channel:85},args.live)
 const rgb=execFileSync('magick',['-limit','thread','1',at('cutatlas/'+args.out),'-depth','8','rgb:-'],{maxBuffer:4*w*h})
 assert.equal(rgb.length,3*w*h)
 const {mask,odd}=solid(d,pitch)
 let red=0,blue=0,expected=0,plane=0,deep=0,incised=0
 let edge=false
 const runs=[]
 for(let j=0;j<h;j++){
   let prev=0
   for(let x=0;x<=w;x++){
      const k=w*j+x
      let now=0
      if(x<w){
         const r=rgb[3*k],g=rgb[3*k+1],b=rgb[3*k+2]
         assert(r+g+b===0||max(r,g,b)===255&&r+g+b===255)
         expected+=mask[k]
         if(b){
            blue++
            now=2
         }
         if(r)red++
         if(!!r!==!!mask[k]&&j>0&&j<h-1&&x>0&&x<w-1){
            if(mask[k]===mask[k-1]&&mask[k]===mask[k+1]&&mask[k]===mask[k-w]&&mask[k]===mask[k+w])deep++
         }
         if(mask[k]&&r){
            now=1
            plane++
            if(j===0||j===h-1||x===0||x===w-1)edge=true
         }
         if(r||g||b)incised++
      }
      if(now===prev)continue
      if(prev)runs.push(x)
      if(now)runs.push(j|(now===2?32768:0),x)
      prev=now
   }
 }
 // Each triple is a row, first column and end (exclusive). The top
 // bit of the row distinguishes the enamel lying behind the plane.
 const bytes=Buffer.alloc(runs.length*2)
 runs.forEach((n,k)=>bytes.writeUInt16LE(n,2*k))
 const mismatch=red+expected-2*plane
 return {z:d,pitch,source:target.set+'/'+target.args.out,proof:'cutatlas/'+args.out,
    area:plane*pitch*pitch,red,blue,plane,edge,expected,mismatch,odd,deep,incised,runs:bytes.toString('base64')}
}
mkdirSync(at('anatomy'),{recursive:true})
const series=cuts.map(section)
const summary=series.map(({runs,source,proof,...rest})=>rest)
writeFileSync(at('cutatlas/agreement.json'),JSON.stringify(summary,null,2))
const total=key=>series.reduce((a,s)=>a+s[key],0)
console.log(summary[24],{pixels:total('plane'),delta:total('mismatch'),deep:total('deep'),odd:total('odd'),max:Math.max(...series.map(s=>s.mismatch))})
assert(abs(series[24].pitch-.0248714)<.000001)
assert(abs(series[24].area-61.52)<.4)
assert(abs(series[24].red-99445)<995&&abs(series[24].blue-14373)<144)
assert(total('odd')===0)
assert(total('mismatch')<.005*total('plane'))
profile()
const data={w,h,H,lens,side,series}
writeFileSync(at('anatomy/sections.js'),'window.knife='+JSON.stringify(data)+';\n')
