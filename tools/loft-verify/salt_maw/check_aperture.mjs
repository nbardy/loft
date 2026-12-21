import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','apertureproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const film=i=>execFileSync('magick',['-limit','thread','1',resolve(dir,jobs[i].args.out),'-depth','8','rgb:-'])
function camera(i){
 const f=readFileSync(resolve(dir,jobs[i].args.out.replace('.png','.bin')))
 const {samples:n,aperture_mm:d,pupil_x:x,pupil_y:y,subpixel:jitter}=jobs[i].args.live
 assert.equal(f.length,n*96)
 let u=0,v=0,jx=0,jy=0,r=0
 for(let k=0;k<n;k++){
   const tap=j=>f.readFloatLE(k*96+4*j)
   const a=tap(16)-x,b=tap(17)-y,s=tap(20),t=tap(21)
   assert(Math.hypot(a,b)<=.0005*d+1e-8)
   assert(Math.max(Math.abs(s),Math.abs(t))<=(.5*jitter+.0001)/324)
   assert.equal(tap(22),k+1)
   assert.equal(tap(23),n)
   u+=a;v+=b;r+=a*a+b*b;jx+=s;jy+=t
 }
 const expected=d*d*1e-6/8*(1-n%2/(n*n))
 const e=Math.abs(r/n-expected)
 assert(Math.hypot(u,v,jx,jy)/n<1e-7&&e<1e-9)
 return {name:jobs[i].label,n,u,v,jx,jy,meanR2:r/n,expected}
}
const pupil=jobs.map((_,i)=>camera(i))
const raw=Array.from({length:256},(_,i)=>{const m=(i/255)**2.2;return m/Math.max(1e-8,1-m)})
function compare(x,y,z){
 const a=film(x),b=film(y),sum=film(z)
 let maximum=0,mean=0,sensitivity=0,n=0,bad=0
 for(let i=0;i<a.length;i++){
  if(Math.max(a[i],b[i])===255)continue
  const e=.5*(raw[a[i]]+raw[b[i]])
  const prediction=255*(e/(1+e))**(1/2.2)
  const error=Math.abs(prediction-sum[i])
  sensitivity+=Math.abs(a[i]-b[i])
  mean+=error;maximum=Math.max(error,maximum);n++
  if(error>2)bad++
 }
 return {a:x,b:y,sum:z,n,mean:mean/n,max:maximum,bad,sensitivity:sensitivity/n}
}
const tests=[[1,2,3],[0,0,4],[6,7,8],[3,3,9],[11,11,12]].map(s=>compare(...s))
console.table(tests)
writeFileSync(resolve(dir,'integration.json'),JSON.stringify({tests,pupil},null,2))
assert(tests[0].sensitivity>.5&&tests[2].sensitivity>.5)
assert(tests.every(r=>r.max<2))
assert(film(0).equals(film(4))&&film(3).equals(film(9))&&film(11).equals(film(12)))
