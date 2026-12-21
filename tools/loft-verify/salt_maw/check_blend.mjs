// Detect a missing population in the combined material even when the
// separately evaluated flat-slope calibration is correct.
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas','blendproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const {floor,cos,sin,PI,abs,max,imul}=Math
function hash(x){
 let h=imul(x^(x>>>16),0x7feb352d)
 h=imul(h^(h>>>15),0x846ca68b)
 return (h^(h>>>16))>>>0
}
function crown(x,y,n,a,b,seed){
 const u=(x*a-y*b)*n/49.152,v=(x*b+y*a)*n/49.152
 let h=0
 for(let j=floor(v)-1;j<=floor(v)+1;j++)for(let i=floor(u)-1;i<=floor(u)+1;i++){
    const cell=((i%n+n)%n)+n*((j%n+n)%n)
    const base=hash(seed^hash(cell))
    for(let p=1;p<=3;p++){
       const bit=hash(base+p*0x3f0f17fd)
       if(bit>=0x55555555)continue
       const k=hash(bit+928451),key=hash(k+73973)
       const dx=u-i-(k&65535)/65535,dy=v-j-(k>>>16)/65535
       const theta=2*PI*(key>>>16)/65536
       const scale=(key&1)?1.30288142:.55
       const z=(dy*cos(theta)-dx*sin(theta))/(scale*.275)
       const w=(dx*cos(theta)+dy*sin(theta))/(scale*.382)+((key&2)?.61:-.61)*z*z
       h+=max(0,1-w*w-z*z)*(.19+1.62*((key>>>2)&16383)/16383)
    }
 }
 return h
}
const n=960
function report(job){
 const {out,live}=job.args,base=hash(live.seed+331)
 const a=execFileSync('magick',['-limit','thread','1',resolve(root,out),'-depth','8','rgb:-'],{maxBuffer:n*n*4})
 assert.equal(a.length,n*n*3)
 if(live.channel===2){
    let power=0
    const m=Array.from({length:256},(_,i)=>{
       const x=i/255
       return 2*(x>.04045?((x+.055)/1.055)**2.4:x/12.92)-1
    })
    for(let i=0;i<a.length;i+=3)power+=(m[a[i]]**2+m[a[i+1]]**2)/max(.01,m[a[i+2]]**2)
    return {out,power:power/(n*n)}
 }
 const e=[0,0,0],s=[0,0,0],w=[0,0,0],c=[0,0,0]
 let count=0
 for(let j=3;j<n;j+=8)for(let i=3;i<n;i+=8){
    const x=3.11+.012*((i+.5)/n-.5),y=2.64+.012*(.5-(j+.5)/n)
    const h=[crown(x,y,1536,3,4,base),crown(x,y,12288,4,3,base+341),crown(x,y,61440,-5,0,base+79)]
    for(let k=0;k<3;k++){
       const code=a[3*(j*n+i)+k],q=.5*code/(255-code)
       s[k]+=q;w[k]+=q*q;c[k]+=h[k];e[k]+=abs(q-h[k])
    }
    count++
 }
 const mean=m=>m.map(x=>x/count)
 return {out,expected:mean(c),actual:mean(s),error:mean(e),variance:mean(w).map((v,i)=>v-(s[i]/count)**2)}
}
const rows=jobs.map(report)
writeFileSync(resolve(root,'report.json'),JSON.stringify(rows,null,2))
console.log(rows)
for(const r of rows)assert(r.error?max(...r.error)<.015&&r.variance.every(x=>x>.002):r.power>.11)
