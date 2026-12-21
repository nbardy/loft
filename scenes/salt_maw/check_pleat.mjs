// Reconstruct the height alone. Take numerical differences in the rest
// chart to test the analytic slopes output by the rendered material.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','pleatproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const png=k=>execFileSync('magick',['-limit','thread','1',resolve(dir,jobs[k].args.out),'-depth','8','rgb:-'],{maxBuffer:5e6})
const {imul,floor,round,max,min,cos,sin,abs,PI}=Math
const code=v=>round(255*(v<=.0031308?12.92*max(0,v):1.055*min(1,v)**(1/2.4)-.055))
const hash=h=>{h=imul(h^(h>>>16),0x7feb352d);h=imul(h^(h>>>15),0x846ca68b);return(h^(h>>>16))>>>0}
const C=49.152,w=2*PI/C
function level(x,y,l){
 const key=hash(l.seed+8137)
 function noise(nx,ny,i){
    const a=x*nx/C,b=y*ny/C,u=floor(a),v=floor(b)
    const fetch=(px,py)=>(hash((key+i)^hash((px%nx+nx)%nx+nx*((py%ny+ny)%ny)))>>>8)/2**24-.5
    const s=t=>t*t*(3-2*t),p=s(a-u),q=s(b-v)
    return (1-q)*((1-p)*fetch(u,v)+p*fetch(u+1,v))+q*((1-p)*fetch(u,v+1)+p*fetch(u+1,v+1))
 }
 const a=w*x-l.roll,b=noise(24,31,3),t=noise(85,66,7),e=noise(49,94,13)
 const traverse=y+l.pleat_slope*sin(a)/w+.22*sin(3*a+.21*y)+.23*b+.047*t
 const branch=128*w*x-2.18*y+2.97*b+1.67*e
 return (.78+.52*e+.19*t)*cos(PI*traverse/l.pleat_m)**6+
    l.branches*(.39+.52*t-.24*e)*cos(branch/2)**6
}
function test(i){
 const {label,args:{live:l}}=jobs[i],a=png(i),b=png(i+1),seen=new Map()
 let streak=0,error=0,spread=0,period=0,changed=0,samples=0,lo=239,hi=0
 for(let k=0;k<a.length;k+=3){
   if(!a[k]&&!a[k+1])continue
   const u=a[k]-1,v=a[k+1]-1
   assert(u>=0&&u<240&&v>=0&&v<160,'Cell outside the tissue')
   const cell=u+240*v
   const rgb=[a[k+2],b[k],b[k+1],b[k+2]]
   samples++
   if(seen.has(cell)){
     if(seen.get(cell).some((z,j)=>z!==rgb[j]))changed++
     continue
   }
   seen.set(cell,rgb)
   lo=min(lo,u);hi=max(hi,u)
   const x=(u+.5)*.2048,y=9+.66*PI+(v+.5)*.16875,h=.00001
   const g=level(x,y,l),gain=-.001*l.pleat_mm/(2*h)
   const dx=gain*(level(x+h,y,l)-level(x-h,y,l))
   const dy=gain*(level(x,y+h,l)-level(x,y-h,l))
   period=max(period,abs(g-level(x+C,y,l)),abs(g-level(x-C,y,l)))
   error=max(error,abs(rgb[0]-code(.5*g)),abs(rgb[1]-code(.5+.42*dx)),abs(rgb[2]-code(.5+.42*dy)))
   if(g>.66)streak++
   if(rgb[3]>0)spread++
 }
 return {label,cells:seen.size,samples,lo,hi,error,period,changed,streak,spread,seen}
}
const results=[0,2,4,6].map(test)
let common=0,drift=0
for(const [k,r] of results[0].seen)if(results[1].seen.has(k)&&results[2].seen.has(k)){
   common++
   for(const {seen} of results.slice(1,3))if(seen.get(k).some((v,i)=>v!==r[i]))drift++
}
const summary={common,drift,tests:results.map(({seen,...r})=>r)}
writeFileSync(resolve(dir,'measured.json'),JSON.stringify(summary,null,2))
console.log(summary)
assert(common>=180&&drift===0,'Folds slide in the moving mouth')
for(const v of results){
 assert(v.error<=2&&v.changed===0&&v.period<1e-10,v.label+' gradient')
 assert(v.spread>.99*v.cells&&v.streak>.028*v.cells,v.label+' contrast')
}
assert(results.at(-1).lo===0&&results.at(-1).hi===239,'Seam not covered')
