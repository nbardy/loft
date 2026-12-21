// Reconstruct the height alone. Take numerical differences in the rest
// chart to test the analytic slopes output by the rendered material.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas',process.argv[2]||'pleatproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const png=k=>execFileSync('magick',['-limit','thread','1',resolve(dir,jobs[k].args.out),'-depth','8','rgb:-'],{maxBuffer:5e6})
const {imul,floor,round,max,min,cos,sin,abs,PI}=Math
const code=v=>round(255*(v<=.0031308?12.92*max(0,v):1.055*min(1,v)**(1/2.4)-.055))
const hash=h=>{h=imul(h^(h>>>16),0x7feb352d);h=imul(h^(h>>>15),0x846ca68b);return(h^(h>>>16))>>>0}
const C=49.152,w=2*PI/C
const wave=(x,y,l)=>{
 const a=w*x-l.roll
 const v=y*2*PI/5+.36*sin(6*a+.74)+.125*sin(17*a+.56)
 const u=a+.026*sin(2*v+1.36),t=l.forks*(.5+.47*sin(11*u-v)),q=19*u+2*v
 const left=1-t+t*cos(q),right=t*sin(q)
 return {q,shift:Math.atan2(right,left),r:left*left+right*right}
}
function level(x,y,l){
 const key=hash(l.seed+8137)
 function noise(nx,ny,i){
    const a=x*nx/C,b=y*ny/C,u=floor(a),v=floor(b)
    const fetch=(px,py)=>(hash((key+i)^hash((px%nx+nx)%nx+nx*((py%ny+ny)%ny)))>>>8)/2**24-.5
    const s=t=>t*t*(3-2*t),p=s(a-u),q=s(b-v)
    return (1-q)*((1-p)*fetch(u,v)+p*fetch(u+1,v))+q*((1-p)*fetch(u,v+1)+p*fetch(u+1,v+1))
 }
 const a=w*x-l.roll,b=noise(24,31,3),t=noise(85,66,7),e=noise(49,94,13)
 const {q,shift,r}=wave(x,y,l)
 const traverse=y+l.pleat_slope*sin(a)/w+.22*sin(3*a+.21*y)+.23*b+.047*t+l.slack_m*(1-cos(3*(a-.176)))
 const branch=128*w*x-2.18*y+2.97*b+1.67*e
 const twig=1-l.forks+l.forks*(.13+1.1*(.5+.5*cos(q+.81))**2)
 return r*(.78+.52*e+.19*t)*cos(PI*traverse/l.pleat_m+.5*shift)**6+
    twig*l.branches*(.39+.52*t-.24*e)*cos(branch/2)**6
}
function tips(settings){
 const l={...settings,branches:0},sites=new Set()
 let positive=0,negative=0,residual=0,limit=0
 const mod=x=>x-floor(x)
 for(const p of [0,PI])for(let i=0;i<41;i++){
   const q=(i+.5)*2*PI,u=(2*p+q)/41,v=(11*q-19*p)/41
   const a=u-.026*sin(2*v+1.36)
   const x=C*mod((a+l.roll)/(2*PI)),y=5*mod((v-.36*sin(6*a+.74)-.125*sin(17*a+.56))/(2*PI))
   sites.add(round(1e6*x)+'_'+round(1e6*y))
   residual=max(residual,wave(x,y,l).r)
   const h=.000001
   limit=max(limit,abs(level(x+h,y,l)-level(x-h,y,l))*.001*l.pleat_mm/(2*h),
      abs(level(x,y+h,l)-level(x,y-h,l))*.001*l.pleat_mm/(2*h))
   let turn=0,last=wave(x+.023,y,l).shift
   for(let j=1;j<=120;j++){
     const angle=j*2*PI/120
     const step=wave(x+.023*cos(angle),y+.023*sin(angle),l).shift
     const d=step-last
     turn+=Math.atan2(sin(d),cos(d))
     last=step
   }
   if(abs(turn-2*PI)<1e-7)positive++
   if(abs(turn+2*PI)<1e-7)negative++
 }
 assert(sites.size===82&&positive===41&&negative===41&&residual<1e-22&&limit<.000002)
 return {sites:sites.size,positive,negative,residual,limit}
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
if(jobs[0].args.live.forks===1)summary.dislocations=tips(jobs[0].args.live)
writeFileSync(resolve(dir,'measured.json'),JSON.stringify(summary,null,2))
console.log(summary)
assert(common>=180&&drift===0,'Folds slide in the moving mouth')
for(const v of results){
 assert(v.error<=2&&v.changed===0&&v.period<1e-10,v.label+' gradient')
 assert(v.spread>.99*v.cells&&v.streak>.028*v.cells,v.label+' contrast')
}
assert(results.at(-1).lo===0&&results.at(-1).hi===239,'Seam not covered')
