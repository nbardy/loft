import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {min,max,pow,sin,cos,atan2,abs,round}=Math
const root=resolve(process.env.OUT||'out/sandworm_atlas','poolproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const code=Array.from({length:256},(_,i)=>i<11?i/3294.6:pow((i/255+.055)/1.055,2.4))
const encode=x=>round(255*(x<.0031308?x*12.92:1.055*pow(x,1/2.4)-.055))
function read(label){
 const {args}=jobs.find(v=>v.label===label)
 const b=execFileSync('magick',['-limit','thread','1',resolve(root,args.out),'-depth','8','rgb:-'],{maxBuffer:12e6})
 return {b,l:args.live,w:+args.size.split('x')[0]}
}
const {b:base,w}=read('Base')
const {b:angles}=read('Coordinate')
const ramp=(a,b,x)=>{let t=min(1,max(0,(x-a)/(b-a)));return t*t*(3-2*t)}
function compare(j){
 const {b:filter,l}=read('Tissue '+j)
 const {b:result}=read('Field '+j)
 let left=w,right=0,pixels=0,tests=0,mass=0,u=0,v=0,peak=0,order=0,free=0
 const residual=[]
 for(let k=0;k<angles.length;k+=3){
    if(angles[k]+angles[k+1]+angles[k+2]===0)continue
    const x=k/3%w,y=Math.floor(k/3/w)
    const q=atan2(2*code[angles[k+1]]-1,2*code[angles[k]]-1)
    const depth=24*code[angles[k+2]]
    if(depth<2||depth>12||cos(q)<.65)continue
    const h=depth-l.pad_depth_m
    const dx=16*sin(.5*(q-(l.pad_shift_m+.28*h)/8))
    const stops=min(l.pad_stops,(dx/l.pad_width_m)**2+(h/3.2)**2)*ramp(.01,.44,cos(q))
    const expected=pow(2,-stops)
    residual.push(abs(expected-code[filter[k]]))
    if(filter[k]+1<filter[k+1]||filter[k+1]+1<filter[k+2])order++
    for(let c=0;c<3;c++){
       // The readback has already clipped any super-white source.
       if(base[k+c]>=254)continue
       const target=encode(code[base[k+c]]*code[filter[k+c]])
       const diff=abs(result[k+c]-target)
       tests++
       peak=max(peak,diff)
       free=max(free,result[k+c]-base[k+c])
    }
    const a=code[result[k]]
    mass+=a;u+=a*x;v+=a*y
    left=min(left,x);right=max(right,x);pixels++
 }
 residual.sort((a,b)=>a-b)
 return {offset:l.pad_shift_m,pixels,tests,peak,order,free,light:mass,centre:(u/mass-left)/(right-left),height:v/mass,
    expected95:residual[Math.floor(.95*pixels)],worst:residual.at(-1)}
}
const rows=Array.from({length:5},(_,i)=>compare(i))
writeFileSync(resolve(root,'report.json'),JSON.stringify(rows,null,2))
console.table(rows)
assert(rows.every(x=>x.pixels>3000&&x.peak<=3&&x.order===0&&x.free<=1))
assert(rows.every(x=>x.expected95<.04))
assert(abs(rows.at(-1).centre-rows[0].centre)>.06)
